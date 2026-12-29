//
//  ConversationListViewModelTests+Loading.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 09/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation
import XCTest
@testable import openclient_llm

// MARK: - Tests - Loading

@MainActor
extension ConversationListViewModelTests {
    func test_resetEvents_immediateReset_reloadsOnlyOpenHistoryOnce() async {
        // Given
        let unopened = sut
        let deleted = Conversation(modelId: "deleted")
        sut = makeViewModel(state: .loaded(.init(conversations: [deleted], selectedConversation: deleted)))
        sut.setFolderScope(.folder(UUID()))
        sut.moveSelection = [deleted.id]

        // When
        resetEvents.publish()
        XCTAssertEqual(sut.state, .loading)
        sut.send(.viewAppeared)
        for task in sut.pendingOperations.values { await task.value }

        // Then
        XCTAssertEqual(unopened?.state, .loading)
        XCTAssertEqual(mockLoadConversations.executeLocallyCallCount, 1)
        XCTAssertEqual(mockSyncConversations.executeCallCount, 0)
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected reset history") }
        XCTAssertTrue(state.conversations.isEmpty)
        XCTAssertNil(state.selectedConversation)
        XCTAssertEqual(state.folderScope, .all)
        XCTAssertNil(sut.moveSelection)
    }

    func test_send_resetDuringModelFetch_ignoresOldServerWhenCreatingChat() async throws {
        // Given
        let fetch = SuspendedCatalog(started: expectation(description: "Fetching old catalog"))
        sut = makeViewModel(fetch: fetch)
        sut.send(.viewAppeared)
        let initialLoad = try XCTUnwrap(sut.pendingOperations.values.first)
        await fulfillment(of: [fetch.started], timeout: 2)

        // When
        await resetAndWaitForHistory(modelID: "current")
        await fetch.gate.open()
        await initialLoad.value

        // Then
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected reset history") }
        XCTAssertEqual(state.availableModels.map(\.id), ["current"])
        var created: Conversation?
        sut.onNewConversation = { created = $0 }
        sut.send(.newConversationTapped)
        XCTAssertEqual(created?.modelId, "current")
    }

    func test_reloadConversations_olderReadFinishesAfterDeletion_keepsLatestHistory() async {
        let load = SuspendedHistory(started: expectation(description: "Old snapshot being read"))
        let selected = Conversation(modelId: "deleted")
        let state = ConversationListViewModel.LoadedState(conversations: [selected], selectedConversation: selected)
        sut = makeViewModel(state: .loaded(state), load: load)
        let stale = Task { await sut.reloadConversations() }
        await fulfillment(of: [load.started], timeout: 2)

        await sut.reloadConversations()
        await load.gate.open()
        await stale.value

        guard case .loaded(let current) = sut.state else { return XCTFail("Missing history") }
        XCTAssertTrue(current.conversations.isEmpty)
        XCTAssertNil(current.selectedConversation)
    }

    func test_reloadConversations_snapshotBeforeRename_preservesNewTitleAndSelection() async {
        // Given
        let chat = Conversation(title: "Old", modelId: "chat")
        let load = SuspendedHistory(started: expectation(description: "Old title read"), snapshot: [chat])
        sut = makeViewModel(state: .loaded(.init(conversations: [chat], selectedConversation: chat)), load: load)
        let stale = Task { await sut.reloadConversations() }
        await fulfillment(of: [load.started], timeout: 2)

        // When
        sut.send(.titleEdited(chat.id, "Updated"))
        for task in sut.pendingOperations.values { await task.value }
        await load.gate.open()
        await stale.value

        // Then
        guard case .loaded(let current) = sut.state else { return XCTFail("Missing history") }
        XCTAssertEqual(current.conversations.first?.title, "Updated")
        XCTAssertEqual(current.selectedConversation?.title, "Updated")
    }

    func test_send_deleteReloadBeforeCompletion_notifiesSelectionClearedOnce() async {
        // Given
        let chat = Conversation(modelId: "chat")
        let delete = SuspendedDeletion(started: expectation(description: "Deleted from disk"))
        sut = makeViewModel(state: .loaded(.init(conversations: [chat], selectedConversation: chat)), delete: delete)
        var deselections = 0
        sut.onConversationSelected = { if $0 == nil { deselections += 1 } }

        // When
        sut.send(.deleteConversation(chat.id))
        await fulfillment(of: [delete.started], timeout: 2)
        await sut.reloadConversations()
        await delete.gate.open()
        for task in sut.pendingOperations.values { await task.value }

        // Then
        XCTAssertEqual(deselections, 1)
    }

    func test_reloadConversations_resetBeforeLocalReadReturns_discardsDeletedHistory() async {
        // Given
        let load = SuspendedHistory(started: expectation(description: "Reading deleted history"))
        sut = makeViewModel(state: .loaded(.init()), load: load)
        let reload = Task { await sut.reloadConversations() }
        await fulfillment(of: [load.started], timeout: 2)

        // When
        await resetAndWaitForHistory()
        await load.gate.open()
        await reload.value

        // Then
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected reset history") }
        XCTAssertTrue(state.conversations.isEmpty)
        XCTAssertTrue(state.filteredConversations.isEmpty)
        XCTAssertNil(state.errorMessage)
    }

    func resetAndWaitForHistory(modelID: String? = nil) async {
        let reloaded = expectation(description: "History reloaded after reset")
        resetEvents.publish()
        XCTAssertEqual(sut.state, .loading)
        Self.observeLoadedState(sut, expectation: reloaded) {
            $0.hasLoadedFolders && $0.availableModels.first?.id == modelID
        }
        await fulfillment(of: [reloaded], timeout: 2)
    }

    func test_send_viewAppeared_loadsConversations() async throws {
        // Given
        let conversations = [
            Conversation(modelId: "gpt-4", messages: [ChatMessage(role: .user, content: "Hi")]),
            Conversation(modelId: "llama3")
        ]
        mockLoadConversations.result = .success(conversations)
        mockFetchModels.result = .success([LLMModel(id: "gpt-4")])
        let modelsLoaded = expectation(description: "Available models loaded")

        // When
        sut.send(.viewAppeared)
        Self.observeLoadedState(sut, expectation: modelsLoaded) { !$0.availableModels.isEmpty }
        await fulfillment(of: [modelsLoaded], timeout: 2)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.conversations.count, 2)
        XCTAssertEqual(loadedState.availableModels.count, 1)
        XCTAssertNil(loadedState.errorMessage)
    }

    func test_send_viewAppeared_loadsLocallyBeforeSyncing() async throws {
        // Given
        let conversations = [Conversation(modelId: "gpt-4")]
        mockLoadConversations.result = .success(conversations)
        mockFetchModels.result = .success([])
        mockSyncConversations.result = .synchronized

        // When
        sut.send(.viewAppeared)
        for _ in 0..<10 { await Task.yield() }

        // Then
        XCTAssertEqual(mockLoadConversations.executeLocallyCallCount, 2)
        XCTAssertEqual(mockSyncConversations.executeCallCount, 1)
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.conversations, conversations)
    }

    func test_send_viewAppeared_whenHistoryReadFails_preservesErrorAndLoadsSelectedFolder() async throws {
        // Given
        let folder = ConversationFolder(id: UUID(), name: "Work", updatedAt: .now)
        mockFolders.snapshot = .init(folders: [folder], memberships: [])
        mockLoadConversations.result = .failure(NSError(domain: "test", code: 1))
        sut.setFolderScope(.folder(folder.id))
        let foldersLoaded = expectation(description: "Folder metadata available")

        // When
        sut.send(.viewAppeared)
        Self.observeLoadedState(sut, expectation: foldersLoaded) { $0.hasLoadedFolders }
        await fulfillment(of: [foldersLoaded], timeout: 2)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.conversations.isEmpty)
        XCTAssertNotNil(loadedState.errorMessage)
        XCTAssertEqual(loadedState.folders, [folder])
        XCTAssertEqual(loadedState.folderScope, .folder(folder.id))
    }

    func test_send_viewAppeared_withModelsError_stillLoadsConversations() async throws {
        // Given
        let conversations = [Conversation(modelId: "gpt-4")]
        mockLoadConversations.result = .success(conversations)
        mockFetchModels.result = .failure(NSError(domain: "test", code: 1))

        // When
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.conversations.count, 1)
        XCTAssertTrue(loadedState.availableModels.isEmpty)
    }
}

// MARK: - Private

@MainActor
private final class SuspendedCatalog: FetchModelsUseCaseProtocol {
    let started: XCTestExpectation
    let gate = TestAsyncGate()
    private var isFirstFetch = true

    init(started: XCTestExpectation) { self.started = started }

    func execute() async throws -> [LLMModel] {
        guard isFirstFetch else { return [LLMModel(id: "current")] }
        isFirstFetch = false
        started.fulfill()
        await gate.wait()
        return [LLMModel(id: "old")]
    }
}

private struct SuspendedDeletion: DeleteConversationUseCaseProtocol {
    let started: XCTestExpectation
    let gate = TestAsyncGate()

    func execute(_ conversationId: UUID) async throws {
        started.fulfill()
        await gate.wait()
    }
}

@MainActor
private final class SuspendedHistory: LoadConversationsUseCaseProtocol {
    let started: XCTestExpectation
    let gate = TestAsyncGate()
    private var isFirstRead = true

    let snapshot: [Conversation]

    init(started: XCTestExpectation, snapshot: [Conversation] = [Conversation(modelId: "deleted")]) {
        self.started = started
        self.snapshot = snapshot
    }

    func executeLocally() async throws -> [Conversation] {
        guard isFirstRead else { return [] }
        isFirstRead = false
        started.fulfill()
        await gate.wait()
        return snapshot
    }

    func execute() async throws -> [Conversation] { throw CocoaError(.featureUnsupported) }
    func executeForBackup() async throws -> ConversationBackupSnapshot { throw CocoaError(.featureUnsupported) }
}

private extension ConversationListViewModelTests {
    static func observeLoadedState(
        _ sut: ConversationListViewModel,
        expectation: XCTestExpectation,
        matching: @escaping @MainActor @Sendable (ConversationListViewModel.LoadedState) -> Bool
    ) {
        if case .loaded(let loadedState) = sut.state, matching(loadedState) {
            expectation.fulfill()
            return
        }
        withObservationTracking {
            _ = sut.state
        } onChange: { [weak sut] in
            Task { @MainActor in
                guard let sut else { return }
                observeLoadedState(sut, expectation: expectation, matching: matching)
            }
        }
    }
}
