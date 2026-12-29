//
//  SettingsViewModelTests+SearchTools.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

// MARK: - fetchSearchToolsTapped

extension SettingsViewModelTests {
    func test_send_resetFromAnotherWindow_discardsPendingSearchResults() async throws {
        // Given
        let sender = makeSettingsViewModel(isTipJarAvailable: true)
        sender.send(.viewAppeared)
        let gate = TestAsyncGate()
        let search = try await startPendingSearch(gate: gate)

        // When
        mockSettingsManager.webSearchToolName = ""
        sender.send(.resetConfirmed)
        await waitUntil { search.isCancelled }
        await gate.open()
        await search.value

        // Then
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected reloaded settings") }
        XCTAssertFalse(state.isLoadingSearchTools)
        XCTAssertTrue(state.availableSearchTools.isEmpty)
        XCTAssertTrue(mockSettingsManager.availableSearchTools.isEmpty)
        XCTAssertTrue(mockSettingsManager.webSearchToolName.isEmpty)
    }

    func test_send_resetDuringSearchDiscovery_doesNotRestoreClearedPreferences() async throws {
        let gate = TestAsyncGate()
        let task = try await startPendingSearch(gate: gate)
        mockSettingsManager.webSearchToolName = ""
        mockSettingsManager.availableSearchTools = []
        sut.send(.resetConfirmed)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.webSearchToolName.isEmpty && !state.isLoadingSearchTools
        }

        await gate.open()
        await task.value

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected reloaded settings") }
        XCTAssertTrue(state.availableSearchTools.isEmpty)
        XCTAssertTrue(state.webSearchToolName.isEmpty)
        XCTAssertTrue(mockSettingsManager.availableSearchTools.isEmpty)
        XCTAssertTrue(mockSettingsManager.webSearchToolName.isEmpty)
    }

    func test_send_serverChangedDuringSearchDiscovery_discardsOldCatalog() async throws {
        let gate = TestAsyncGate()
        let task = try await startPendingSearch(gate: gate)
        mockSettingsManager.setServerBaseURL("https://replacement.example")
        await gate.open()
        await task.value

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertFalse(state.isLoadingSearchTools)
        XCTAssertTrue(state.availableSearchTools.isEmpty)
        XCTAssertNil(state.searchToolsError)
        XCTAssertTrue(mockSettingsManager.availableSearchTools.isEmpty)
        XCTAssertEqual(mockSettingsManager.webSearchToolName, "brave-search")
    }

    func test_send_serverChanged_discardsPublishedSearchCatalogAndRejectsLatePickerEdit() {
        mockSettingsManager.availableSearchTools = [
            SearchToolItem(searchToolName: "old", searchProvider: "test", description: nil)
        ]
        sut = makeSettingsViewModel(
            isTipJarAvailable: true,
            saveConfiguration: SaveServerConfigurationUseCase(settingsManager: mockSettingsManager)
        )
        sut.send(.viewAppeared)
        sut.send(.serverURLChanged("https://replacement.example"))
        sut.send(.saveTapped)
        sut.send(.webSearchToolNameChanged("old"))

        guard case .loaded(let current) = sut.state else { return XCTFail("Missing settings") }
        XCTAssertTrue(current.availableSearchTools.isEmpty)
        XCTAssertTrue(mockSettingsManager.availableSearchTools.isEmpty)
        XCTAssertEqual(mockSettingsManager.webSearchToolName, "brave-search")
    }

    func test_send_saveTappedDuringSearchDiscovery_cancelsRequestAndAllowsRetry() async throws {
        sut = makeSettingsViewModel(
            isTipJarAvailable: true,
            saveConfiguration: SaveServerConfigurationUseCase(settingsManager: mockSettingsManager)
        )
        let gate = TestAsyncGate()
        let first = try await startPendingSearch(gate: gate)
        sut.send(.serverURLChanged("https://replacement.example"))
        sut.send(.saveTapped)
        XCTAssertTrue(first.isCancelled)
        XCTAssertNil(sut.searchToolsTask)

        mockFetchSearchTools.beforeReturning = nil
        let tools = [SearchToolItem(searchToolName: "new", searchProvider: "test", description: nil)]
        mockFetchSearchTools.result = .success(tools)
        sut.send(.fetchSearchToolsTapped)
        await sut.searchToolsTask?.value
        await gate.open()
        await first.value

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertEqual(state.availableSearchTools, tools)
        XCTAssertEqual(mockSettingsManager.availableSearchTools, tools)
        XCTAssertEqual(mockSettingsManager.webSearchToolName, "new")
        XCTAssertFalse(state.isLoadingSearchTools)
    }

    func test_send_searchFailureAfterCredentialChange_doesNotShowStaleError() async throws {
        let gate = TestAsyncGate()
        let task = try await startPendingSearch(gate: gate, failure: .unauthorized)
        mockSettingsManager.setAPIKey("replacement")
        await gate.open()
        await task.value

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertFalse(state.isLoadingSearchTools)
        XCTAssertNil(state.searchToolsError)
    }

    func test_send_replacedSearchFinishesFirst_keepsNewRequestLoading() async throws {
        let firstGate = TestAsyncGate()
        let first = try await startPendingSearch(gate: firstGate)
        let secondGate = TestAsyncGate()
        mockFetchSearchTools.beforeReturning = { await secondGate.wait() }
        mockFetchSearchTools.result = .success([])
        sut.send(.fetchSearchToolsTapped)
        let second = sut.searchToolsTask
        await waitUntil { self.mockFetchSearchTools.executeCallCount == 2 }

        await firstGate.open()
        await first.value
        if case .loaded(let current) = sut.state {
            XCTAssertTrue(current.isLoadingSearchTools)
            XCTAssertTrue(current.availableSearchTools.isEmpty)
        } else {
            XCTFail("Expected loaded settings")
        }
        XCTAssertTrue(mockSettingsManager.availableSearchTools.isEmpty)
        await secondGate.open()
        await second?.value
        guard case .loaded(let final) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertFalse(final.isLoadingSearchTools)
        XCTAssertEqual(mockSettingsManager.webSearchToolName, "brave-search")
    }

    func test_send_searchDiscoveryWithoutSecureScope_doesNotFetch() {
        mockSettingsManager.mcpAuthorizationScope = ""
        sut.send(.viewAppeared)
        sut.send(.fetchSearchToolsTapped)
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertNotNil(state.searchToolsError)
        XCTAssertFalse(state.isLoadingSearchTools)
        XCTAssertNil(sut.searchToolsTask)
        XCTAssertEqual(mockFetchSearchTools.executeCallCount, 0)
    }

    private func startPendingSearch(gate: TestAsyncGate, failure: APIError? = nil) async throws -> Task<Void, Never> {
        if let failure {
            mockFetchSearchTools.result = .failure(failure)
        } else {
            mockFetchSearchTools.result = .success([
                SearchToolItem(searchToolName: "old", searchProvider: "test", description: nil)
            ])
        }
        mockFetchSearchTools.beforeReturning = { await gate.wait() }
        sut.send(.viewAppeared)
        sut.send(.fetchSearchToolsTapped)
        let task = try XCTUnwrap(sut.searchToolsTask)
        await waitUntil { self.mockFetchSearchTools.executeCallCount == 1 }
        return task
    }

    func test_send_fetchSearchToolsTapped_success_populatesAvailableSearchTools() async throws {
        // Given
        let tools = [
            SearchToolItem(searchToolName: "brave-search", searchProvider: "brave", description: "Brave search"),
            SearchToolItem(
                searchToolName: "perplexity-search",
                searchProvider: "perplexity",
                description: "Perplexity search"
            )
        ]
        mockFetchSearchTools.result = .success(tools)
        sut.send(.viewAppeared)

        // When
        sut.send(.fetchSearchToolsTapped)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.availableSearchTools.count, 2)
        XCTAssertEqual(loadedState.availableSearchTools[0].searchToolName, "brave-search")
        XCTAssertFalse(loadedState.isLoadingSearchTools)
        XCTAssertNil(loadedState.searchToolsError)
        XCTAssertEqual(mockFetchSearchTools.executeCallCount, 1)
    }

    func test_send_fetchSearchToolsTapped_failure_setsErrorMessage() async throws {
        // Given
        mockFetchSearchTools.result = .failure(APIError.networkError("Timeout"))
        sut.send(.viewAppeared)

        // When
        sut.send(.fetchSearchToolsTapped)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertNotNil(loadedState.searchToolsError)
        XCTAssertFalse(loadedState.isLoadingSearchTools)
        XCTAssertTrue(loadedState.availableSearchTools.isEmpty)
    }

    func test_send_fetchSearchToolsTapped_autoSelectsFirstToolWhenCurrentNameNotInList() async throws {
        // Given — current saved name does not match any returned tool
        mockSettingsManager.webSearchToolName = "old-tool"
        let tools = [
            SearchToolItem(searchToolName: "new-brave", searchProvider: "brave", description: "Brave")
        ]
        mockFetchSearchTools.result = .success(tools)
        sut.send(.viewAppeared)

        // When
        sut.send(.fetchSearchToolsTapped)
        try await Task.sleep(for: .milliseconds(100))

        // Then — first tool is auto-selected and saved
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.webSearchToolName, "new-brave")
        XCTAssertEqual(mockSettingsManager.webSearchToolName, "new-brave")
    }

    func test_send_fetchSearchToolsTapped_doesNotAutoSelectWhenCurrentNameAlreadyValid() async throws {
        // Given — current saved name matches a returned tool
        mockSettingsManager.webSearchToolName = "brave-search"
        let tools = [
            SearchToolItem(searchToolName: "brave-search", searchProvider: "brave", description: "Brave"),
            SearchToolItem(searchToolName: "tavily", searchProvider: "tavily", description: "Tavily")
        ]
        mockFetchSearchTools.result = .success(tools)
        sut.send(.viewAppeared)

        // When
        sut.send(.fetchSearchToolsTapped)
        try await Task.sleep(for: .milliseconds(100))

        // Then — name unchanged
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.webSearchToolName, "brave-search")
    }

    func test_send_fetchSearchToolsTapped_success_persistsToolsToSettingsManager() async throws {
        // Given
        let tools = [
            SearchToolItem(searchToolName: "brave-search", searchProvider: "brave", description: "Brave")
        ]
        mockFetchSearchTools.result = .success(tools)
        sut.send(.viewAppeared)

        // When
        sut.send(.fetchSearchToolsTapped)
        try await Task.sleep(for: .milliseconds(100))

        // Then — tools are persisted in settings manager
        XCTAssertEqual(mockSettingsManager.availableSearchTools, tools)
    }

    func test_send_viewAppeared_restoresPersistedSearchTools() async throws {
        // Given — tools already persisted (simulating previous session)
        let tools = [
            SearchToolItem(searchToolName: "brave-search", searchProvider: "brave", description: "Brave"),
            SearchToolItem(searchToolName: "tavily", searchProvider: "tavily", description: "Tavily")
        ]
        mockSettingsManager.availableSearchTools = tools

        // When
        sut.send(.viewAppeared)

        // Then — tools are restored from settings manager without network call
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.availableSearchTools, tools)
        XCTAssertEqual(mockFetchSearchTools.executeCallCount, 0)
    }
}
