//
//  SettingsViewModelTests+Integrations.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 02/01/2027.
//  Copyright © 2027 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension SettingsViewModelTests {
    func test_send_unsavedServerDraft_keepsSetupGuidanceForIntegrations() async throws {
        sut.send(.viewAppeared)
        await sut.mcpDiscoveryTask?.value
        sut.send(.serverURLChanged("https://example.invalid"))

        let state = try integrationState()
        XCTAssertEqual(state.integrationServer, .unconfigured)
        XCTAssertEqual(state.webSearchStatus, .information(String(localized: "Configure a server to use web search.")))
        XCTAssertEqual(state.mcpStatus, .information(String(localized: "Configure a server to load MCP servers.")))
        XCTAssertEqual(
            state.skillsStatus(sut.skills), .information(String(localized: "Configure a server to load skills."))
        )
    }

    func test_send_storageUnavailable_allowsRetryWithoutShowingSetupGuidance() async throws {
        mockSettingsManager.mcpAuthorizationScope = ""
        sut.send(.viewAppeared)
        let unavailable = try integrationState()
        XCTAssertEqual(unavailable.integrationServer, .storageUnavailable)
        for status in [unavailable.mcpStatus, unavailable.webSearchStatus, unavailable.skillsStatus(sut.skills)] {
            guard case .error = status else { return XCTFail("Expected secure storage error") }
        }

        mockSettingsManager.serverBaseURL = "https://example.invalid"
        mockSettingsManager.mcpAuthorizationScope = "restored"
        sut.send(.fetchMCPToolsTapped)
        await sut.mcpDiscoveryTask?.value
        let recovered = try integrationState()
        XCTAssertEqual(recovered.integrationServer, .configured)
        XCTAssertEqual(recovered.mcpStatus, .information(String(localized: "No MCP servers are configured.")))
    }

    func test_send_sharedMCPDiscoveryAfterStorageRecovery_clearsStorageErrorsWithoutRefetching() async throws {
        // Given
        let scope = UUID().uuidString
        mockSettingsManager.serverBaseURL = "https://example.invalid"
        mockSettingsManager.mcpAuthorizationScope = scope
        sut = makeSettingsViewModel(isTipJarAvailable: true)
        mockSettingsManager.mcpAuthorizationScope = ""
        sut.send(.viewAppeared)
        XCTAssertEqual(try integrationState().integrationServer, .storageUnavailable)

        // When
        mockSettingsManager.mcpAuthorizationScope = scope
        let discovery = ManageMCPDiscoveryUseCase(settings: mockSettingsManager)
        let revision = discovery.begin()
        let result = MCPDiscoveryResult(servers: [], tools: [])
        _ = try XCTUnwrap(discovery.publish(result, previous: [], revision: revision))
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.mcpDiscoveryRevision == revision
        }

        // Then
        let state = try integrationState()
        XCTAssertEqual(state.integrationServer, .configured)
        XCTAssertEqual(state.mcpStatus, .information(String(localized: "No MCP servers are configured.")))
        XCTAssertNil(state.searchToolsError)
        XCTAssertEqual(mockFetchMCPTools.executeCallCount, 0)
    }

    func test_send_searchCompletesAfterStorageRecovery_showsCurrentCatalogStatus() async throws {
        mockSettingsManager.serverBaseURL = "https://example.invalid"
        sut.send(.viewAppeared)
        await sut.mcpDiscoveryTask?.value
        let scope = mockSettingsManager.mcpAuthorizationScope
        mockFetchSearchTools.beforeReturning = { [weak self] in
            guard let self else { return }
            mockSettingsManager.mcpAuthorizationScope = ""
            sut.send(.fetchMCPToolsTapped)
            mockSettingsManager.mcpAuthorizationScope = scope
        }

        sut.send(.fetchSearchToolsTapped)
        await sut.searchToolsTask?.value

        let state = try integrationState()
        XCTAssertEqual(state.integrationServer, .configured)
        XCTAssertEqual(state.webSearchStatus, .information(String(localized: "No search tools are configured.")))
    }

    func test_send_skillsSheetDismissedAfterStorageRecovery_clearsStorageErrorsWithoutDiscovery() throws {
        mockSettingsManager.mcpAuthorizationScope = ""
        sut.send(.viewAppeared)
        mockSettingsManager.serverBaseURL = "https://example.invalid"
        mockSettingsManager.mcpAuthorizationScope = "restored"

        sut.send(.skillsSheetDismissed)

        let state = try integrationState()
        XCTAssertEqual(state.integrationServer, .configured)
        XCTAssertNil(state.mcpToolsError)
        XCTAssertNil(state.searchToolsError)
        XCTAssertEqual(mockFetchMCPTools.executeCallCount, 0)
    }

    func test_send_emptySearchCatalog_distinguishesPendingLoadingAndEmpty() async throws {
        mockSettingsManager.serverBaseURL = "https://example.invalid"
        mockFetchSearchTools.result = .success([])
        sut.send(.viewAppeared)
        let pending = try integrationState()
        XCTAssertEqual(pending.webSearchStatus, .information(String(localized: "No search tools loaded.")))

        sut.send(.fetchSearchToolsTapped)
        let loading = try integrationState()
        XCTAssertEqual(loading.webSearchStatus, .loading(String(localized: "Loading web search tools...")))
        await sut.searchToolsTask?.value

        let state = try integrationState()
        XCTAssertEqual(state.webSearchStatus, .information(String(localized: "No search tools are configured.")))
    }

    func test_send_searchRetry_showsOnlyCurrentStatusAndNeverDisplaysRawErrors() async throws {
        mockSettingsManager.serverBaseURL = "https://example.invalid"
        sut.send(.viewAppeared)
        let failures: [(APIError, IntegrationStatus)] = [
            (.httpError(statusCode: 404), .information(String(localized: "Web search is unavailable on this server."))),
            (.unauthorized, .error(String(localized: "Check the server’s API key."))),
            (.httpError(statusCode: 403), .error(String(localized: "You don’t have permission to use this feature."))),
            (.networkError("private detail"), .error(String(localized: "Could not connect to the server."))),
            (.invalidRequest("private detail"), .error(String(localized: "Web search tools could not be loaded.")))
        ]
        for (error, expected) in failures {
            mockFetchSearchTools.result = .failure(error)
            sut.send(.fetchSearchToolsTapped)
            await sut.searchToolsTask?.value
            XCTAssertEqual(try integrationState().webSearchStatus, expected)
        }

        mockFetchSearchTools.result = .success([.init(searchToolName: "web", searchProvider: "test", description: nil)])
        sut.send(.fetchSearchToolsTapped)
        await sut.searchToolsTask?.value
        let recovered = try integrationState()
        XCTAssertEqual(recovered.webSearchStatus, .available(String(localized: "Available search tools: \(1)")))
    }

    func test_send_mcpRouteUnavailable_retainsDisabledServersUntilSuccessfulRefresh() async throws {
        mockSettingsManager.serverBaseURL = "https://example.invalid"
        let server = MCPServerInfo(serverId: "test", serverName: "Test", description: nil, allowedTools: nil)
        mockFetchMCPTools.result = MCPDiscoveryResult(servers: [server], tools: [])
        sut.send(.viewAppeared)
        await sut.mcpDiscoveryTask?.value

        mockFetchMCPTools.result = MCPDiscoveryResult(
            servers: [], tools: [], errorMessage: "Discovery failed", discoveryFailure: .unavailable
        )
        sut.send(.fetchMCPToolsTapped)
        await sut.mcpDiscoveryTask?.value
        let failed = try integrationState()
        XCTAssertEqual(failed.mcpStatus, .information(String(localized: "MCP is unavailable on this server.")))
        XCTAssertEqual(failed.failedMCPServerIds, [server.serverId])
        XCTAssertTrue(failed.isMCPCatalogUnavailable)

        mockFetchMCPTools.result = MCPDiscoveryResult(servers: [], tools: [])
        sut.send(.fetchMCPToolsTapped)
        await sut.mcpDiscoveryTask?.value
        let empty = try integrationState()
        XCTAssertEqual(empty.mcpStatus, .information(String(localized: "No MCP servers are configured.")))
        XCTAssertTrue(empty.availableMCPServers.isEmpty)
    }

    private func integrationState() throws -> SettingsViewModel.LoadedState {
        let loaded: SettingsViewModel.LoadedState? = if case .loaded(let state) = sut.state { state } else { nil }
        return try XCTUnwrap(loaded)
    }
}
