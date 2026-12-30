//
//  ChatViewModelTests+MCPAuthorization.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
extension ChatViewModelTests {
    func test_send_stopStreamingTapped_withPendingMCPAuthorization_cancelsAuthorization() async {
        // Given
        sut.state = .loaded(ChatViewModel.LoadedState(isStreaming: true))
        let request = MCPToolAuthorizationRequest(
            id: UUID(),
            toolCallId: "call-1",
            toolName: "GitHub-create_issue",
            arguments: "{}",
            metadata: MCPToolAuthorizationMetadata(
                toolId: "github-create_issue",
                displayName: "create_issue",
                serverName: "GitHub",
                toolDescription: nil,
                permissionKey: "permission-key",
                permission: .ask
            )
        )
        let task = Task { try await sut.mcpAuthorizationCoordinator.authorize([request]) }
        for _ in 0..<100 {
            if sut.mcpAuthorizationCoordinator.pendingBatch != nil { break }
            await Task.yield()
        }
        guard sut.mcpAuthorizationCoordinator.pendingBatch != nil else {
            task.cancel()
            sut.mcpAuthorizationCoordinator.cancelPending()
            _ = try? await task.value
            XCTFail("Expected a pending MCP authorization batch")
            return
        }

        // When
        sut.send(.stopStreamingTapped)

        // Then
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertNil(sut.mcpAuthorizationCoordinator.pendingBatch)
    }

    func test_applyAgentEvent_mcpToolStarted_tracksToolWithoutShowingWebSearch() {
        // Given
        var loadedState = ChatViewModel.LoadedState()
        let toolCall = ToolCall(
            id: "mcp-call",
            type: "function",
            function: ToolCallFunction(name: "GitHub-create_issue", arguments: "{}")
        )

        // When
        sut.applyAgentEvent(.toolCallStarted(toolCall), to: &loadedState, assistantMessageId: UUID())

        // Then
        XCTAssertFalse(loadedState.isSearchingWeb)
        XCTAssertEqual(loadedState.activeToolNamesById[toolCall.id], toolCall.function.name)
    }

    func test_send_credentialsChangedBeforeCatalogRefresh_rejectsBulkMCPEdits() async throws {
        let tools = ["first", "second"].map {
            MCPToolInfo(name: $0, description: nil, serverId: "test", serverName: "Test", inputSchema: nil)
        }
        let before = try await loadMCPTools(tools)
        chatSettings.setAPIKey("replacement")

        let catalog = before.mcpEditCatalog
        sut.send(.mcpToolsPermissionChanged(toolIds: tools.map(\.id), permission: .alwaysAllow, catalog: catalog))
        sut.send(.mcpToolsToggled(toolIds: tools.map(\.id), enabled: true, catalog: catalog))

        XCTAssertEqual(chatSettings.mcpPermissionBatchWriteCount, 0)
        XCTAssertEqual(chatSettings.enabledMCPToolWriteCount, 0)
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded chat") }
        XCTAssertEqual(state.mcpToolPermissions, before.mcpToolPermissions)
        XCTAssertEqual(state.enabledMCPToolIds, before.enabledMCPToolIds)
    }

    func test_send_oldChatSheetAfterRediscovery_cannotEditReusedToolID() async throws {
        let tool = MCPToolInfo(name: "read", description: nil, serverId: "test", serverName: "Test", inputSchema: nil)
        let previous = try await loadMCPTools([tool]).mcpEditCatalog
        chatSettings.setAPIKey("replacement")
        _ = try await loadMCPTools([tool])

        sut.send(.mcpToolsPermissionChanged(toolIds: [tool.id], permission: .alwaysAllow, catalog: previous))
        sut.send(.mcpToolsToggled(toolIds: [tool.id], enabled: true, catalog: previous))
        XCTAssertEqual(chatSettings.mcpPermissionBatchWriteCount, 0)
        XCTAssertEqual(chatSettings.enabledMCPToolWriteCount, 0)
    }

    func test_send_sameScopeNewDefinition_rejectsOldChatSheet() async throws {
        let original = MCPToolInfo(
            name: "run", description: "Read", serverId: "test", serverName: "Test", inputSchema: nil
        )
        let changed = MCPToolInfo(
            name: "run", description: "Write", serverId: "test", serverName: "Test", inputSchema: nil
        )
        let previous = try await loadMCPTools([original]).mcpEditCatalog
        let current = try await loadMCPTools([changed])
        XCTAssertEqual(previous.scope, current.mcpDiscoveryScope)
        XCTAssertNotEqual(previous.revision, current.mcpDiscoveryRevision)

        sut.send(.mcpToolsPermissionChanged(toolIds: [original.id], permission: .alwaysAllow, catalog: previous))
        sut.send(.mcpToolsToggled(toolIds: [original.id], enabled: true, catalog: previous))

        XCTAssertEqual(chatSettings.mcpPermissionBatchWriteCount, 0)
        XCTAssertEqual(chatSettings.enabledMCPToolWriteCount, 0)
        XCTAssertEqual(sut.state, .loaded(current))
    }

    func test_send_mcpToolsPermissionChanged_updatesChatStateAndSettings() async throws {
        // Given
        chatSettings.serverBaseURL = "https://example.com"
        let tool = MCPToolInfo(
            name: "create_issue",
            description: "Create an issue",
            serverId: "github",
            serverName: "GitHub",
            inputSchema: nil
        )
        chatSettings.enabledMCPToolIds = [tool.id]
        let catalog = try await loadMCPTools([tool]).mcpEditCatalog

        // When
        sut.send(.mcpToolsPermissionChanged(toolIds: [tool.id], permission: .alwaysAllow, catalog: catalog))

        // Then
        let permissionKey = tool.permissionKey(
            serverBaseURL: chatSettings.serverBaseURL,
            authorizationScope: chatSettings.mcpAuthorizationScope
        )
        XCTAssertEqual(chatSettings.mcpToolPermissions[permissionKey], .alwaysAllow)
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.mcpToolPermissions[tool.id], .alwaysAllow)
    }

    func test_send_mcpToolsToggled_enablesAllToolsInSingleWrite() async throws {
        // Given
        let first = MCPToolInfo(
            name: "first", description: nil, serverId: "github", serverName: "GitHub", inputSchema: nil
        )
        let second = MCPToolInfo(
            name: "second", description: nil, serverId: "github", serverName: "GitHub", inputSchema: nil
        )
        let catalog = try await loadMCPTools([first, second]).mcpEditCatalog

        // When
        sut.send(.mcpToolsToggled(toolIds: [first.id, second.id], enabled: true, catalog: catalog))

        // Then
        XCTAssertEqual(chatSettings.enabledMCPToolWriteCount, 1)
        XCTAssertEqual(Set(chatSettings.enabledMCPToolIds), [first.id, second.id])
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.enabledMCPToolIds, [first.id, second.id])
    }

    func test_send_mcpToolsToggledBeforeNotification_preservesOtherWindowEdits() async throws {
        let tools = ["revoked", "added", "selected"].map {
            MCPToolInfo(name: $0, description: nil, serverId: "test", serverName: "Test", inputSchema: nil)
        }
        chatSettings.enabledMCPToolIds = [tools[0].id]
        let before = try await loadMCPTools(tools)
        XCTAssertEqual(before.enabledMCPToolIds, [tools[0].id])
        chatSettings.enabledMCPToolIds = [tools[1].id]

        sut.send(.mcpToolsToggled(toolIds: [tools[2].id], enabled: true, catalog: before.mcpEditCatalog))

        XCTAssertEqual(chatSettings.enabledMCPToolWriteCount, 1)
        XCTAssertEqual(Set(chatSettings.enabledMCPToolIds), [tools[1].id, tools[2].id])
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded chat") }
        XCTAssertEqual(state.enabledMCPToolIds, [tools[1].id, tools[2].id])
    }

    private func loadMCPTools(_ tools: [MCPToolInfo]) async throws -> ChatViewModel.LoadedState {
        let first = try XCTUnwrap(tools.first)
        let server = MCPServerInfo(
            serverId: first.serverId, serverName: first.serverName, description: nil, allowedTools: nil
        )
        mockFetchMCPTools.result = MCPDiscoveryResult(servers: [server], tools: tools)
        if case .loading = sut.state { sut.state = .loaded(.init()) }
        sut.send(.mcpToolsRefreshed)
        let task = try XCTUnwrap(sut.mcpDiscoveryTask)
        await task.value
        guard case .loaded(let state) = sut.state else { throw APIError.invalidResponse }
        XCTAssertEqual(state.availableMCPTools, tools)
        return state
    }

    func test_prepareMCPTools_afterRegistration_revalidatesAccessWithoutRebuilding() throws {
        let settings = MockSettingsManager()
        let tool = MCPToolInfo(name: "read", description: nil, serverId: "test", serverName: "Test", inputSchema: nil)
        let key = tool.permissionKey(
            serverBaseURL: settings.serverBaseURL, authorizationScope: settings.mcpAuthorizationScope
        )
        settings.mcpToolConfigurationKeys[tool.id] = key
        settings.enabledMCPToolIds = [tool.id]
        let selection = MCPToolSelection(
            chatID: UUID(), scope: settings.mcpAuthorizationScope, tools: [tool],
            enabled: [tool.id], failedServers: [], permissions: [:]
        )
        let prepared = PrepareMCPToolsUseCase(settings: settings).execute(selection) { _ in true }
        let captured = try XCTUnwrap(prepared.first)
        XCTAssertTrue(captured.isAvailableForAdvertisement)
        settings.enabledMCPToolIds = []
        XCTAssertFalse(captured.isAvailableForAdvertisement)
        settings.enabledMCPToolIds = [tool.id]
        settings.setMCPToolPermission(.deny, for: key)
        XCTAssertFalse(captured.isAvailableForAdvertisement)
        settings.setMCPToolPermission(.ask, for: key)
        XCTAssertTrue(captured.isAvailableForAdvertisement)
        settings.mcpAuthorizationScope = "changed"
        XCTAssertFalse(captured.isAvailableForAdvertisement)
    }

    func test_agentToolDefinitions_mixedAvailability_searchIncludesOnlyCurrentServices() throws {
        // Given
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.com"
        let staleTool = MCPToolInfo(
            name: "stale", description: nil, serverId: "failed", serverName: "Failed", inputSchema: nil
        )
        let unsupportedTool = MCPToolInfo(
            name: "unsupported",
            description: nil,
            serverId: "available",
            serverName: "Available",
            inputSchema: nil,
            rawInputSchemaData: Data("\"placeholder\"".utf8),
            isInputSchemaSupported: false
        )
        let currentTool = MCPToolInfo(
            name: "current", description: nil, serverId: "available", serverName: "Catalog", inputSchema: nil
        )
        for tool in [staleTool, unsupportedTool, currentTool] {
            settings.mcpToolConfigurationKeys[tool.id] = tool.permissionKey(
                serverBaseURL: settings.serverBaseURL,
                authorizationScope: settings.mcpAuthorizationScope
            )
        }
        settings.enabledMCPToolIds = [staleTool.id, unsupportedTool.id, currentTool.id]
        let model = LLMModel(id: "gpt-4", capabilities: [.functionCalling])
        let loadedState = ChatViewModel.LoadedState(
            selectedModel: model,
            availableMCPTools: [staleTool, unsupportedTool, currentTool],
            failedMCPServerIds: ["failed"],
            enabledMCPToolIds: [staleTool.id, unsupportedTool.id, currentTool.id],
            mcpDiscoveryScope: settings.mcpAuthorizationScope
        )
        let viewModel = ChatViewModel(state: .loaded(loadedState),
            preferences: .make(settings: settings))

        // When
        let definitions = viewModel.agentToolDefinitions(for: loadedState)

        // Then
        XCTAssertFalse(definitions.contains { $0.function.name == staleTool.prefixedName })
        XCTAssertFalse(definitions.contains { $0.function.name == unsupportedTool.prefixedName })
        XCTAssertFalse(definitions.contains { $0.function.name == currentTool.prefixedName })
        let search = try XCTUnwrap(definitions.first { $0.function.name == "search_mcp_tools" })
        XCTAssertTrue(search.function.description.contains("Catalog"))
        XCTAssertFalse(search.function.description.contains("Failed"))

        // When
        settings.mcpDiscoveryFailed = true
        let definitionsAfterSharedFailure = viewModel.agentToolDefinitions(for: loadedState)

        // Then
        XCTAssertFalse(definitionsAfterSharedFailure.contains { $0.function.name == "search_mcp_tools" })
    }

    func test_agentToolDefinitions_enabledGitHubToolWithStandardConstraints_defersRawSchema() throws {
        // Given
        let data = Data(#"""
        {
        "name":"search_repositories",
        "inputSchema":{
            "type":"object",
            "properties":{"page":{"type":"number","minimum":1,"maximum":100}}
        }
        }
        """#.utf8)
        let server = MCPServerInfo(
            serverId: "github",
            serverName: "GitHub",
            description: nil,
            allowedTools: nil
        )
        let tool = try JSONDecoder().decode(MCPToolInfo.self, from: data).withServer(server)
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.com"
        settings.enabledMCPToolIds = [tool.id]
        settings.mcpToolConfigurationKeys[tool.id] = tool.permissionKey(
            serverBaseURL: settings.serverBaseURL,
            authorizationScope: settings.mcpAuthorizationScope
        )
        let model = LLMModel(id: "gpt-4", capabilities: [.functionCalling])
        let loadedState = ChatViewModel.LoadedState(
            selectedModel: model,
            availableMCPTools: [tool],
            availableMCPServers: [server],
            enabledMCPToolIds: [tool.id],
            mcpDiscoveryScope: settings.mcpAuthorizationScope
        )
        let viewModel = ChatViewModel(state: .loaded(loadedState),
            preferences: .make(settings: settings))

        // When
        let definitions = viewModel.agentToolDefinitions(for: loadedState)

        // Then
        XCTAssertTrue(definitions.contains { $0.function.name == "search_mcp_tools" })
        XCTAssertFalse(definitions.contains { $0.function.name == tool.prefixedName })
        let encoded = try JSONEncoder().encode(definitions)
        XCTAssertFalse(try XCTUnwrap(String(data: encoded, encoding: .utf8)).contains("maximum"))
    }

    func test_agentToolDefinitions_deviceCatalog_requiresLiveConsentForSearch() throws {
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.test"
        let tool = MCPToolInfo(name: "fetch", description: nil, serverId: "s", serverName: "Data", inputSchema: nil)
        settings.enabledMCPToolIds = [tool.id]
        settings.mcpToolConfigurationKeys[tool.id] = tool.permissionKey(
            serverBaseURL: settings.serverBaseURL, authorizationScope: settings.mcpAuthorizationScope
        )
        var state = ChatViewModel.LoadedState(
            selectedModel: .appleDeviceModel(contextSize: 4_096), modelCatalogScope: settings.mcpAuthorizationScope,
            availableMCPTools: [tool], enabledMCPToolIds: [tool.id], mcpDiscoveryScope: settings.mcpAuthorizationScope
        )
        let viewModel = ChatViewModel(state: .loaded(state),
            preferences: .make(settings: settings))
        XCTAssertFalse(viewModel.agentToolDefinitions(for: state).contains { $0.function.name == "search_mcp_tools" })
        state.deviceToolConsent = try XCTUnwrap(viewModel.serverToolOffer(for: state))
        viewModel.state = .loaded(state)
        let tools = viewModel.agentToolDefinitions(for: state)
        XCTAssertTrue(tools.contains { $0.function.name == "search_mcp_tools" })
        XCTAssertFalse(tools.contains { $0.function.name == tool.prefixedName })
        settings.mcpAuthorizationScope = "changed"
        XCTAssertFalse(viewModel.agentToolDefinitions(for: state).contains { $0.function.name == "search_mcp_tools" })
    }

    func test_send_deviceScopeChangesBeforeDiscovery_skipsFetchAndStopsLoading() async throws {
        let discovery = try startDeviceMCPDiscovery()

        // Change scope before yielding the main actor to the queued discovery.
        chatSettings.setServerBaseURL("https://second.test")
        await discovery.value

        XCTAssertEqual(mockFetchMCPTools.executeCallCount, 0)
        XCTAssertNil(sut.mcpDiscoveryTask)
        guard case .loaded(let result) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertFalse(result.isLoadingMCPTools)
    }

    func test_send_deviceScopeChangesDuringDiscovery_discardsResultAndStopsLoading() async throws {
        let settings = chatSettings
        mockFetchMCPTools.executeHandler = {
            await MainActor.run { settings.setServerBaseURL("https://second.test") }
            return MCPDiscoveryResult(servers: [], tools: [])
        }

        let discovery = try startDeviceMCPDiscovery()
        await discovery.value

        XCTAssertEqual(mockFetchMCPTools.executeCallCount, 1)
        XCTAssertEqual(settings.getPublishedMCPToolDiscoveryRevision(), 0)
        XCTAssertNil(sut.mcpDiscoveryTask)
        guard case .loaded(let result) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertFalse(result.isLoadingMCPTools)
    }

    func test_observeMCPToolSettingsChanges_serverScopeChanges_cancelsActiveStream() async {
        // Given
        let settings = MockSettingsManager()
        settings.mcpAuthorizationScope = "original-scope"
        let agentStream = MockAgentStreamUseCase()
        agentStream.waitsForCancellation = true
        let model = LLMModel(id: "gpt-4", capabilities: [.functionCalling])
        let viewModel = ChatViewModel(
            state: .loaded(ChatViewModel.LoadedState(
                inputText: "Use a tool",
                selectedModel: model,
                availableModels: [model]
            )),
            agentStreamUseCase: agentStream,
            saveConversationUseCase: mockSaveConversation,
            fetchMCPToolsUseCase: MockFetchMCPToolsUseCase(),
            preferences: .make(settings: settings),
            streamingBackgroundUseCase: MockStreamingBackgroundUseCase(),
            notifyStreamingCompletedUseCase: MockNotifyStreamingCompletedUseCase()
        )
        viewModel.send(.sendTapped)
        await waitUntil { agentStream.executeCallCount == 1 }
        settings.mcpAuthorizationScope = "replacement-scope"

        // When
        for _ in 0..<100 where !agentStream.didTerminate {
            NotificationCenter.default.post(name: .mcpToolSettingsDidChange, object: nil)
            await Task.yield()
        }

        // Then
        guard case .loaded(let loadedState) = viewModel.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.isStreaming)
        XCTAssertTrue(agentStream.didTerminate)
    }

    private func startDeviceMCPDiscovery() throws -> Task<Void, Never> {
        chatSettings.setServerBaseURL("https://first.test")
        let current = ChatViewModel.LoadedState(
            selectedModel: .appleDeviceModel(contextSize: 4_096),
            modelCatalogScope: chatSettings.getMCPAuthorizationScope()
        )
        sut.state = .loaded(current)
        let consent = try XCTUnwrap(sut.serverToolOffer(for: current))
        sut.send(.serverToolsChanged(consent))
        return try XCTUnwrap(sut.mcpDiscoveryTask)
    }
}
