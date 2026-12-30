//
//  MemoryViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 16/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation
import XCTest
@testable import openclient_llm

@MainActor
final class MemoryViewModelTests: XCTestCase {
    // MARK: - Properties

    private var sut: MemoryViewModel!
    private var mockMemoryManager: MockMemoryManager!
    private let notificationCenter = NotificationCenter()

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        mockMemoryManager = MockMemoryManager()
        sut = MemoryViewModel(manageMemoryUseCase: ManageMemoryUseCase(
            manager: mockMemoryManager, notificationCenter: notificationCenter
        ))
    }

    override func tearDown() async throws {
        sut = nil
        mockMemoryManager = nil
        try await super.tearDown()
    }

    // MARK: - Tests — Init

    func test_init_defaultState_isLoading() {
        XCTAssertEqual(sut.state, .loading)
    }

    // MARK: - Tests — viewAppeared

    func test_send_viewAppeared_withNoItems_loadsEmptyList() {
        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.items.isEmpty)
    }

    func test_send_viewAppeared_withItems_loadsItems() {
        // Given
        let item = MemoryItem(content: "User likes Swift", source: .user)
        mockMemoryManager.items = [item]

        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.items.count, 1)
        XCTAssertEqual(loadedState.items.first?.content, "User likes Swift")
    }

    func test_send_viewAppeared_synchronizationFails_retainsVisibleError() async {
        // Given
        mockMemoryManager.synchronizeError = CloudSyncError.requiredDownloadPending

        // When
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let loadedState) = self.sut.state else { return false }
            return loadedState.synchronizationError != nil
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertNotNil(loadedState.synchronizationError)
    }

    func test_send_viewAppeared_immediateExternalUpdate_refreshesWithoutStartingAnotherSync() async {
        // Given
        let gate = TestAsyncGate()
        mockMemoryManager.synchronizeGate = gate
        let older = MemoryItem(content: "Older", createdAt: .distantPast)
        let newer = MemoryItem(content: "Newer", isEnabled: false, source: .model)
        mockMemoryManager.items = [older]
        sut.send(.viewAppeared)
        let changed = expectation(description: "External change received during sync")
        withObservationTracking { _ = sut.state } onChange: { changed.fulfill() }

        // When
        mockMemoryManager.items = [older, newer]
        notificationCenter.post(name: MemoryManager.memoryDidChangeExternallyNotification, object: nil)
        await fulfillment(of: [changed], timeout: 2)

        // Then
        XCTAssertEqual(sut.state, .loaded(.init(items: [newer, older], isSynchronizing: true)))
        sut.send(.retrySynchronization)
        sut.send(.viewAppeared)
        let finished = expectation(description: "Initial sync completed")
        withObservationTracking { _ = sut.state } onChange: { finished.fulfill() }
        await gate.open()
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(mockMemoryManager.synchronizeCallCount, 1)
        XCTAssertEqual(sut.state, .loaded(.init(items: [newer, older])))
        weak let editor = sut
        sut = nil
        XCTAssertNil(editor)
    }

    func test_send_viewAppeared_cancelledSync_retainsLocalItemsWithoutFailure() async {
        let item = MemoryItem(content: "Local")
        mockMemoryManager.items = [item]
        mockMemoryManager.synchronizeError = CancellationError()

        await sendAndWaitForReload(.viewAppeared)

        XCTAssertEqual(sut.state, .loaded(.init(items: [item])))
    }

    func test_send_retrySynchronization_afterFailure_refreshesLocalItemsAndClearsError() async {
        let item = MemoryItem(content: "Local")
        mockMemoryManager.items = [item]
        mockMemoryManager.synchronizeError = CloudSyncError.requiredDownloadPending
        await sendAndWaitForReload(.viewAppeared)
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected local items") }
        XCTAssertEqual(state.items, [item])
        XCTAssertNotNil(state.synchronizationError)
        XCTAssertFalse(state.isSynchronizing)

        mockMemoryManager.synchronizeError = nil
        await sendAndWaitForReload(.retrySynchronization)

        XCTAssertEqual(mockMemoryManager.synchronizeCallCount, 2)
        XCTAssertEqual(sut.state, .loaded(.init(items: [item])))
    }

    func test_externalChanges_memoryTools_refreshOpenEditorAfterSaveAndDeletion() async throws {
        let tools = ManageMemoryUseCase(manager: mockMemoryManager, notificationCenter: notificationCenter)
        let arguments = #"{"content":"Shared item"}"#
        await sendAndWaitForReload(.viewAppeared)

        let added = expectation(description: "Tool save observed")
        withObservationTracking { _ = sut.state } onChange: { added.fulfill() }
        _ = try await SaveMemoryTool(manageMemoryUseCase: tools).execute(arguments: arguments)
        await fulfillment(of: [added], timeout: 2)
        let item = try XCTUnwrap(mockMemoryManager.addedItem)
        XCTAssertEqual(sut.state, .loaded(.init(items: [item])))

        let removed = expectation(description: "Tool deletion observed")
        withObservationTracking { _ = sut.state } onChange: { removed.fulfill() }
        _ = try await DeleteMemoryTool(manageMemoryUseCase: tools).execute(arguments: arguments)
        await fulfillment(of: [removed], timeout: 2)
        XCTAssertEqual(sut.state, .loaded(.init()))
        XCTAssertEqual(mockMemoryManager.synchronizeCallCount, 1)
    }
}

// MARK: - Tests — addItem

extension MemoryViewModelTests {
    func test_send_saveItem_newDraft_datesUserItemAtSave() async throws {
        // Given
        await sendAndWaitForReload(.viewAppeared)
        sut.send(.openEditor(nil))
        let editor = try XCTUnwrap(sut.editor)
        editor.content = "Prefers dark mode"

        // When
        let saveStarted = Date()
        sut.send(.saveItem)
        await waitForSave(editor)

        // Then
        let item = try XCTUnwrap(mockMemoryManager.addedItem)
        XCTAssertEqual(item.id, editor.itemID)
        XCTAssertGreaterThanOrEqual(item.createdAt, saveStarted)
        XCTAssertEqual(item.updatedAt, item.createdAt)
        XCTAssertEqual(item.content, "Prefers dark mode")
        XCTAssertEqual(item.source, .user)
        XCTAssertTrue(item.isEnabled)
        XCTAssertEqual(sut.state, .loaded(.init(items: [item])))
    }

    func test_send_addItem_withEmptyContent_doesNotSave() {
        // Given
        sut.send(.viewAppeared)

        // When
        submitDraft("   ")

        // Then
        XCTAssertNil(mockMemoryManager.addedItem)
    }

    func test_send_addItem_trimsWhitespace() async {
        // Given
        sut.send(.viewAppeared)

        // When
        submitDraft("  Swift developer  ")
        await waitUntil { self.mockMemoryManager.addedItem != nil }

        // Then
        XCTAssertEqual(mockMemoryManager.addedItem?.content, "Swift developer")
    }

    func test_send_saveItem_locallyCommittedAddWithCloudFailure_offersSyncRetry() async throws {
        // Given
        await sendAndWaitForReload(.viewAppeared)
        sut.send(.openEditor(nil))
        let editor = try XCTUnwrap(sut.editor)
        editor.content = "New item"
        mockMemoryManager.mutationError = CloudSyncError.requiredDownloadPending

        // When
        sut.send(.saveItem)
        let local = MemoryItem(id: editor.itemID, content: editor.content)
        mockMemoryManager.items = [local]
        await waitForSave(editor)

        // Then
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertEqual(state.items, [local])
        XCTAssertNotNil(state.synchronizationError)
        XCTAssertNil(sut.editor)
    }

    func test_send_saveItem_failedAdd_keepsDraftAndRetriesWithSameIdentity() async throws {
        // Given
        let gate = TestAsyncGate()
        mockMemoryManager.synchronizeGate = gate
        mockMemoryManager.mutationError = NSError(domain: "MemoryViewModelTests", code: 1)
        sut.send(.viewAppeared)
        submitDraft("  New item  ")
        let editor = try XCTUnwrap(sut.editor)
        XCTAssertTrue(editor.isSaving)
        sut.send(.cancelEditing)
        await waitForSave(editor)
        XCTAssertTrue(sut.editor === editor)
        XCTAssertEqual(editor.content, "  New item  ")
        XCTAssertNotNil(editor.errorMessage)
        XCTAssertTrue(editor.canSave)

        // When
        let finished = expectation(description: "Initial sync completed")
        withObservationTracking { _ = sut.state } onChange: { finished.fulfill() }
        await gate.open()
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertNotNil(editor.errorMessage)
        XCTAssertEqual(sut.state, .loaded(.init()))
        sut.send(.retrySynchronization)
        XCTAssertEqual(sut.state, .loaded(.init()))
        mockMemoryManager.mutationError = nil
        sut.send(.saveItem)
        sut.send(.saveItem)
        await waitForSave(editor)

        // Then
        XCTAssertNil(sut.editor)
        XCTAssertEqual(mockMemoryManager.items.map(\.id), [editor.itemID])
        XCTAssertEqual(mockMemoryManager.addedItem?.content, "New item")
        XCTAssertEqual(mockMemoryManager.synchronizeCallCount, 1)
    }

    // MARK: - Tests — editItem

    func test_send_editItem_updatesExistingItem() async {
        // Given
        let item = MemoryItem(content: "Original", source: .user)
        mockMemoryManager.items = [item]
        sut.send(.viewAppeared)

        // When
        submitDraft("Updated", editing: item)
        await waitUntil { self.mockMemoryManager.updatedItem != nil }

        // Then
        XCTAssertEqual(mockMemoryManager.updatedItem?.content, "Updated")
        XCTAssertEqual(mockMemoryManager.updatedItem?.id, item.id)
    }

    func test_send_editItem_withEmptyContent_doesNotUpdate() {
        // Given
        let item = MemoryItem(content: "Original", source: .user)
        mockMemoryManager.items = [item]
        sut.send(.viewAppeared)

        // When
        submitDraft("  ", editing: item)

        // Then
        XCTAssertNil(mockMemoryManager.updatedItem)
    }

    // MARK: - Tests — toggleItem

    func test_send_toggleItem_flipsIsEnabled() async {
        // Given
        let item = MemoryItem(content: "Test", isEnabled: true, source: .user)
        mockMemoryManager.items = [item]
        sut.send(.viewAppeared)

        // When
        sut.send(.toggleItem(id: item.id))
        await waitUntil { self.mockMemoryManager.updatedItem != nil }

        // Then
        XCTAssertEqual(mockMemoryManager.updatedItem?.id, item.id)
        XCTAssertFalse(mockMemoryManager.updatedItem?.isEnabled ?? true)
    }

    // MARK: - Tests — deleteItem

    func test_send_deleteItem_removesItem() async {
        // Given
        let item = MemoryItem(content: "To delete", source: .user)
        mockMemoryManager.items = [item]
        sut.send(.viewAppeared)

        // When
        sut.send(.deleteItem(id: item.id))
        await waitUntil { self.mockMemoryManager.deletedId != nil }

        // Then
        XCTAssertEqual(mockMemoryManager.deletedId, item.id)
    }

    func test_send_deleteItem_updatesLoadedState() async {
        // Given
        let item = MemoryItem(content: "To delete", source: .user)
        mockMemoryManager.items = [item]
        sut.send(.viewAppeared)

        // When
        sut.send(.deleteItem(id: item.id))
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.items.isEmpty
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.items.isEmpty)
    }

    // MARK: - Helpers

    private func sendAndWaitForReload(_ event: MemoryViewModel.Event) async {
        sut.send(event)
        let ready = expectation(description: "Memory items reloaded")
        withObservationTracking { _ = sut.state } onChange: { ready.fulfill() }
        await fulfillment(of: [ready], timeout: 2)
    }

    private func submitDraft(_ content: String, editing original: MemoryItem? = nil) {
        sut.send(.openEditor(original))
        sut.editor?.content = content
        sut.send(.saveItem)
    }

    private func waitForSave(_ editor: MemoryViewModel.Editor) async {
        guard editor.isSaving else { return }
        let finished = expectation(description: "Save attempt completed")
        withObservationTracking { _ = editor.isSaving } onChange: { finished.fulfill() }
        await fulfillment(of: [finished], timeout: 2)
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<100 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("Condition was not satisfied")
    }
}

// MARK: - Tests — mutation failures

extension MemoryViewModelTests {
    func test_send_saveItem_externalEditDuringRetry_preservesBothVersions() async throws {
        // Given
        let original = MemoryItem(content: "Original")
        mockMemoryManager.items = [original]
        mockMemoryManager.mutationError = CloudSyncError.requiredDownloadPending
        await sendAndWaitForReload(.viewAppeared)
        submitDraft("Draft", editing: original)
        let editor = try XCTUnwrap(sut.editor)
        await waitForSave(editor)
        XCTAssertNotNil(editor.errorMessage)
        XCTAssertTrue(editor.canSave)

        // When
        var changed = original
        changed.content = "External"
        mockMemoryManager.beforeUpdate = { $0.items = [changed] }
        mockMemoryManager.mutationError = nil
        sut.send(.saveItem)
        await waitForSave(editor)

        // Then
        XCTAssertEqual(mockMemoryManager.items, [changed])
        XCTAssertNil(mockMemoryManager.updatedItem)
        XCTAssertEqual(sut.editor?.content, "Draft")
        XCTAssertFalse(editor.canSave)
        XCTAssertEqual(sut.state, .loaded(.init(items: [changed])))
    }

    func test_send_saveItem_failedAddObservedThenDeleted_cannotRecreateItem() async throws {
        // Given
        mockMemoryManager.mutationError = CloudSyncError.requiredDownloadPending
        await sendAndWaitForReload(.viewAppeared)
        submitDraft("Draft")
        let editor = try XCTUnwrap(sut.editor)
        await waitForSave(editor)
        let committed = MemoryItem(id: editor.itemID, content: editor.content)

        // When
        let observed = expectation(description: "Local write observed")
        withObservationTracking { _ = editor.canSave } onChange: { observed.fulfill() }
        mockMemoryManager.items = [committed]
        notificationCenter.post(name: MemoryManager.memoryDidChangeExternallyNotification, object: nil)
        await fulfillment(of: [observed], timeout: 2)
        let deleted = expectation(description: "External deletion observed")
        withObservationTracking { _ = sut.state } onChange: { deleted.fulfill() }
        mockMemoryManager.items = []
        notificationCenter.post(name: MemoryManager.memoryDidChangeExternallyNotification, object: nil)
        await fulfillment(of: [deleted], timeout: 2)
        mockMemoryManager.mutationError = nil
        sut.send(.saveItem)

        // Then
        XCTAssertFalse(editor.canSave)
        XCTAssertFalse(editor.isSaving)
        XCTAssertEqual(sut.editor?.content, "Draft")
        XCTAssertEqual(sut.state, .loaded(.init()))
        XCTAssertNil(mockMemoryManager.addedItem)
    }

    func test_send_failedToggle_doesNotOfferSynchronizationRetry() async {
        // Given
        let item = MemoryItem(content: "Original")
        mockMemoryManager.items = [item]
        mockMemoryManager.mutationError = CloudSyncError.requiredDownloadPending
        await sendAndWaitForReload(.viewAppeared)

        // When
        await sendAndWaitForReload(.toggleItem(id: item.id))
        sut.send(.retrySynchronization)

        // Then
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertNotNil(state.mutationError)
        XCTAssertNil(state.synchronizationError)
        XCTAssertFalse(state.isSynchronizing)
        XCTAssertEqual(state.items, [item])
    }

    func test_send_deleteAppliedBeforeCloudFailure_retriesOnlySynchronization() async {
        // Given
        let item = MemoryItem(content: "Local")
        mockMemoryManager.items = [item]
        mockMemoryManager.mutationError = CloudSyncError.requiredDownloadPending
        await sendAndWaitForReload(.viewAppeared)

        // When
        // The local tombstone hides the row even though the cloud operation throws.
        mockMemoryManager.items = []
        await sendAndWaitForReload(.deleteItem(id: item.id))

        // Then
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertNotNil(state.synchronizationError)
        XCTAssertNil(state.mutationError)
        mockMemoryManager.mutationError = nil
        await sendAndWaitForReload(.retrySynchronization)
        XCTAssertEqual(mockMemoryManager.synchronizeCallCount, 2)
        XCTAssertNil(mockMemoryManager.deletedId)
        XCTAssertEqual(sut.state, .loaded(.init()))
    }
}
