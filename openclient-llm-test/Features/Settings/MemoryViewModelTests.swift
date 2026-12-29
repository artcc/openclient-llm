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
            return loadedState.errorMessage != nil
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertNotNil(loadedState.errorMessage)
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

        sut.send(.viewAppeared)
        let finished = expectation(description: "Cancelled sync ended")
        withObservationTracking { _ = sut.state } onChange: { finished.fulfill() }
        await fulfillment(of: [finished], timeout: 2)

        XCTAssertEqual(sut.state, .loaded(.init(items: [item])))
    }

    func test_send_retrySynchronization_afterFailure_refreshesLocalItemsAndClearsError() async {
        let item = MemoryItem(content: "Local")
        mockMemoryManager.items = [item]
        mockMemoryManager.synchronizeError = CloudSyncError.requiredDownloadPending
        sut.send(.viewAppeared)
        let failed = expectation(description: "Initial sync failed")
        withObservationTracking { _ = sut.state } onChange: { failed.fulfill() }
        await fulfillment(of: [failed], timeout: 2)
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected local items") }
        XCTAssertEqual(state.items, [item])
        XCTAssertNotNil(state.errorMessage)
        XCTAssertFalse(state.isSynchronizing)

        mockMemoryManager.synchronizeError = nil
        sut.send(.retrySynchronization)
        let retried = expectation(description: "Retry completed")
        withObservationTracking { _ = sut.state } onChange: { retried.fulfill() }
        await fulfillment(of: [retried], timeout: 2)

        XCTAssertEqual(mockMemoryManager.synchronizeCallCount, 2)
        XCTAssertEqual(sut.state, .loaded(.init(items: [item])))
    }

    func test_externalChanges_memoryTools_refreshOpenEditorAfterSaveAndDeletion() async throws {
        let tools = ManageMemoryUseCase(manager: mockMemoryManager, notificationCenter: notificationCenter)
        let arguments = #"{"content":"Shared item"}"#
        sut.send(.viewAppeared)
        let ready = expectation(description: "Initial sync completed")
        withObservationTracking { _ = sut.state } onChange: { ready.fulfill() }
        await fulfillment(of: [ready], timeout: 2)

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

    // MARK: - Tests — addItem

    func test_send_addItem_savesItemWithUserSource() async {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.addItem(content: "Prefers dark mode"))
        await waitUntil { self.mockMemoryManager.addedItem != nil }

        // Then
        XCTAssertEqual(mockMemoryManager.addedItem?.content, "Prefers dark mode")
        XCTAssertEqual(mockMemoryManager.addedItem?.source, .user)
        XCTAssertTrue(mockMemoryManager.addedItem?.isEnabled ?? false)
    }

    func test_send_addItem_withEmptyContent_doesNotSave() {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.addItem(content: "   "))

        // Then
        XCTAssertNil(mockMemoryManager.addedItem)
    }

    func test_send_addItem_trimsWhitespace() async {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.addItem(content: "  Swift developer  "))
        await waitUntil { self.mockMemoryManager.addedItem != nil }

        // Then
        XCTAssertEqual(mockMemoryManager.addedItem?.content, "Swift developer")
    }

    func test_send_addItem_updatesLoadedState() async {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.addItem(content: "New item"))
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.items.count == 1
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.items.count, 1)
    }

    func test_send_addItem_persistenceFails_retainsVisibleError() async {
        // Given
        mockMemoryManager.mutationError = NSError(domain: "MemoryViewModelTests", code: 1)
        sut.send(.viewAppeared)

        // When
        sut.send(.addItem(content: "New item"))
        await waitUntil {
            guard case .loaded(let loadedState) = self.sut.state else { return false }
            return loadedState.errorMessage != nil
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertNotNil(loadedState.errorMessage)
    }

    // MARK: - Tests — editItem

    func test_send_editItem_updatesExistingItem() async {
        // Given
        let item = MemoryItem(content: "Original", source: .user)
        mockMemoryManager.items = [item]
        sut.send(.viewAppeared)

        // When
        sut.send(.editItem(id: item.id, content: "Updated"))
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
        sut.send(.editItem(id: item.id, content: "  "))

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

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<100 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("Condition was not satisfied")
    }
}
