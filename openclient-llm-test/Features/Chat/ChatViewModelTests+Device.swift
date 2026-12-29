//
//  ChatViewModelTests+Device.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension ChatViewModelTests {
    func test_makeChatRepository_capturedPrincipalRoutesSummariesAndTurnsWithoutServerFallback() throws {
        let inventory = DeviceInventory()
        let devices = ManageDeviceModelsUseCase(manager: inventory, runtime: MockDeviceModelRuntime())
        let turns = PrepareChatTurnUseCase(settings: chatSettings, attachments: mockAttachmentRepository)
        let server = LLMModel(id: "server")
        let local = LLMModel.mlxDeviceModel(offer: .init(
            name: "server", repoID: "Qwen/Qwen3-1.7B-MLX-4bit", revision: String(repeating: "a", count: 40)
        ), contextSize: 4_096)
        let id = UUID()
        func repository(_ model: LLMModel, summary: Bool) throws -> any ChatRepositoryProtocol {
            let route = ChatTurnRoute(chatID: id, modelId: model.id, selectedModel: model, contextWindowTokens: nil)
            return try turns.repository(for: route, devices: devices, summary: summary)
        }

        for summary in [false, true] {
            XCTAssertThrowsError(try repository(local, summary: summary))
            XCTAssertThrowsError(try repository(LLMModel(id: local.id), summary: summary))
            inventory.directoryURL = URL.temporaryDirectory
            XCTAssertTrue(try repository(local, summary: summary) is MLXChatRepository)
            XCTAssertTrue(try repository(server, summary: summary) is ChatRepository)
            inventory.directoryURL = nil
        }
    }

    func test_viewAppeared_missingDeviceDefault_neverSelectsServerOrDiscoversTools() async {
        let server = LLMModel(id: "server")
        mockGetChatPreferences.selectedModelId = LLMModel.appleDeviceID
        mockFetchModels.result = .success([server, LLMModel(id: LLMModel.appleDeviceID)])

        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let current) = self.sut.state else { return false }
            return current.availableModels.contains(server)
        }
        sut.send(.inputChanged("preserve"))
        sut.send(.sendTapped)
        sut.send(.mcpToolsRefreshed)

        guard case .loaded(let current) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertNil(current.selectedModel)
        XCTAssertEqual(current.availableModels, [server])
        XCTAssertEqual(current.unavailableDeviceID, LLMModel.appleDeviceID)
        XCTAssertEqual(current.inputText, "preserve")
        XCTAssertNil(sut.mcpDiscoveryTask)
        XCTAssertEqual(mockFetchMCPTools.executeCallCount, 0)
        XCTAssertTrue(mockStreamMessage.receivedMessages.isEmpty)
    }

    func test_loadConversation_missingLocalModel_preservesHistoryUntilReinstalled() throws {
        let local = LLMModel.appleDeviceModel(contextSize: 4_096)
        let device = DeviceInventory()
        let server = LLMModel(id: "server")
        let sut = try makeDeviceChat(device)
        sut.state = .loaded(.init(selectedModel: server, availableModels: [server]))
        var chat = Conversation(modelId: local.id)
        let question = ChatMessage(role: .user, content: "question")
        chat.messages = [question, ChatMessage(role: .assistant, content: "previous answer")]

        sut.send(.conversationLoaded(chat))
        sut.send(.inputChanged("draft"))
        sut.send(.regenerateLastResponse)
        sut.send(.editMessage(id: question.id, newContent: "replacement"))
        guard case .loaded(let missing) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertNil(missing.selectedModel)
        XCTAssertEqual(missing.messages, chat.messages)
        device.readyModels = [local]
        sut.updateDeviceModels()

        guard case .loaded(let ready) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(ready.selectedModel, local)
        XCTAssertEqual(ready.inputText, "draft")
        XCTAssertEqual(ready.messages, chat.messages)
        XCTAssertNil(ready.deviceToolConsent)
    }

    func test_send_busyOrUnsupportedImage_retainsDraftAndTranscript() throws {
        let device = DeviceInventory()
        let local = LLMModel.appleDeviceModel(contextSize: 4_096)
        device.readyModels = [local]
        device.busy = true
        let sut = try makeDeviceChat(device)
        let question = ChatMessage(role: .user, content: "first")
        let history = [question, ChatMessage(role: .assistant, content: "answer")]
        sut.state = .loaded(.init(messages: history, inputText: "draft", selectedModel: local))

        sut.send(.regenerateLastResponse)
        sut.send(.editMessage(id: question.id, newContent: "edited"))
        sut.send(.sendTapped)
        guard case .loaded(var current) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(current.messages, history)
        XCTAssertEqual(current.inputText, "draft")
        device.busy = false
        current.pendingAttachments = [
            .init(type: .image, fileName: "photo", mimeType: "image/png", fileRelativePath: "")
        ]
        sut.state = .loaded(current)
        sut.send(.sendTapped)

        guard case .loaded(let rejected) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(rejected.inputText, "draft")
        XCTAssertEqual(rejected.pendingAttachments.count, 1)
        XCTAssertEqual(rejected.messages, history)
        XCTAssertNotNil(rejected.errorMessage)
        XCTAssertNil(sut.streamTask)
    }

    func test_send_missingServerScope_keepsLocalAgentAvailableWithoutRemoteTools() async throws {
        let device = DeviceInventory()
        let local = LLMModel.appleDeviceModel(contextSize: 4_096)
        device.readyModels = [local]
        let settings = MockSettingsManager()
        settings.mcpAuthorizationScope = ""
        let agent = MockAgentStreamUseCase()
        agent.events = [.token("local"), .completed]
        let sut = try makeDeviceChat(device, settings: settings, agent: agent)
        sut.state = .loaded(.init(inputText: "hello", selectedModel: local, modelCatalogScope: ""))

        sut.send(.sendTapped)
        await sut.streamTask?.value

        guard case .loaded(let state) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(state.messages.last?.content, "local")
        XCTAssertNil(state.errorMessage)
        XCTAssertEqual(agent.receivedToolNames, ["get_current_datetime"])
    }

    func test_send_privateDeviceChat_capsContextAndReleasesModelAfterGeneration() async throws {
        let device = DeviceInventory()
        let local = LLMModel.appleDeviceModel(contextSize: 4_096)
        device.readyModels = [local]
        let agent = MockAgentStreamUseCase()
        agent.events = [.token("local"), .token(" answer"), .completed]
        let sut = try makeDeviceChat(device, agent: agent)
        let current = ChatViewModel.LoadedState(inputText: "hello", selectedModel: local, contextWindowTokens: 99_000)
        sut.state = .loaded(current)

        sut.send(.sendTapped)
        XCTAssertTrue(device.busy)
        await sut.streamTask?.value

        guard case .loaded(let final) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertFalse(device.busy)
        XCTAssertEqual(final.messages.last?.content, "local answer")
        XCTAssertEqual(agent.receivedToolNames, ["get_current_datetime"])
        XCTAssertFalse(try XCTUnwrap(agent.receivedMessages.first?.first).content.contains("save_memory"))
        XCTAssertTrue(mockStreamMessage.receivedMessages.isEmpty)
        XCTAssertEqual(final.messages.last?.generatedOnDevice, true)
        XCTAssertEqual(final.contextWindowTokens, 99_000)
        XCTAssertEqual(sut.effectiveModelConfiguration(for: final).contextWindowTokens, 4_096)
        XCTAssertNil(final.conversation)
        XCTAssertTrue(mockSaveConversation.savedConversations.isEmpty)
    }

    func test_rejectedLocalPrompt_preservesDraftAndPriorTurnsForSendEditAndRegeneration() async throws {
        let device = DeviceInventory()
        let local = LLMModel.appleDeviceModel(contextSize: 4_096)
        device.readyModels = [local]
        let agent = MockAgentStreamUseCase()
        agent.error = AppleChatError.contextExceeded
        let sut = try makeDeviceChat(device, agent: agent)
        let question = ChatMessage(role: .user, content: "first")
        let history = [question, ChatMessage(role: .assistant, content: "old answer")]
        let oversized = String(repeating: "abc ", count: 8_000)
        sut.state = .loaded(.init(messages: history, inputText: oversized, selectedModel: local))

        for event in [ChatViewModel.Event.sendTapped, .editMessage(id: question.id, newContent: oversized),
                      .regenerateLastResponse] {
            sut.send(event)
            await sut.streamTask?.value
            guard case .loaded(let result) = sut.state else { return XCTFail("Missing chat") }
            XCTAssertEqual(result.messages, history)
            XCTAssertEqual(result.inputText, oversized)
            XCTAssertNotNil(result.errorMessage)
            XCTAssertFalse(result.isStreaming)
            XCTAssertFalse(device.busy)
        }
        XCTAssertEqual(agent.executeCallCount, 1)
    }

    func test_generatedOnDevice_roundTripsAndExcludesUsageFromServerCost() throws {
        let usage = TokenUsage(promptTokens: 10, completionTokens: 20, totalTokens: 30)
        let message = ChatMessage(role: .assistant, content: "local", tokenUsage: usage, generatedOnDevice: true)
        let data = try JSONEncoder().encode(message)
        let decoded = try JSONDecoder().decode(ChatMessage.self, from: data)
        XCTAssertEqual(decoded.generatedOnDevice, true)
        let server = LLMModel(id: "paid", inputCostPerToken: 1, outputCostPerToken: 2)
        sut.state = .loaded(.init(messages: [decoded], selectedModel: server))
        XCTAssertNil(sut.estimatedConversationCost)
        let remote = ChatMessage(role: .assistant, content: "server", tokenUsage: usage)
        sut.state = .loaded(.init(messages: [decoded, remote], selectedModel: server))
        XCTAssertEqual(sut.estimatedConversationCost, 50)
    }

    func test_stopDuringDevicePreparation_keepsConcurrentDraftAndFavouriteAndReleasesModel() async throws {
        let device = DeviceInventory()
        let local = LLMModel.appleDeviceModel(contextSize: 4_096)
        let remote = LLMModel(id: "server")
        device.readyModels = [local]
        let sut = try makeDeviceChat(device, isPrivateChat: false)
        let question = ChatMessage(role: .user, content: "first")
        let answer = ChatMessage(role: .assistant, content: "previous answer")
        let chat = Conversation(modelId: local.id, messages: [question, answer])
        sut.state = .loaded(.init(
            conversation: chat, messages: chat.messages, selectedModel: local, availableModels: [local, remote]
        ))

        sut.send(.editMessage(id: question.id, newContent: "replacement"))
        let task = try XCTUnwrap(sut.streamTask)
        sut.send(.modelSelected(remote))
        sut.send(.toggleFavourite(question.id))
        sut.send(.inputChanged("new draft"))
        sut.send(.stopStreamingTapped)
        await task.value
        _ = await sut.persistenceTask?.value

        guard case .loaded(let result) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(result.selectedModel, local)
        XCTAssertEqual(result.messages.map(\.content), [question.content, answer.content])
        XCTAssertEqual(result.messages.first?.isFavourite, true)
        XCTAssertEqual(result.rejectedEdit?.text, "replacement")
        XCTAssertEqual(mockSaveConversation.savedConversations.map { $0.messages.map(\.content) }, [
            [question.content, answer.content]
        ])
        XCTAssertEqual(result.inputText, "new draft")
        XCTAssertFalse(result.isStreaming)
        XCTAssertFalse(device.busy)
        XCTAssertTrue(mockStreamMessage.receivedMessages.isEmpty)
    }

    func test_send_localUsage_survivesLateServerCatalogAndDeviceRefresh() async throws {
        let device = DeviceInventory()
        let local = textOnlyModel(contextSize: 4_096)
        device.readyModels = [local]
        let settings = MockSettingsManager()
        settings.globalChatModelConfiguration = .init(
            parameters: .init(temperature: 0.9, maxTokens: 3_000), contextWindowTokens: 8_192
        )
        let sut = try makeDeviceChat(device, settings: settings)
        sut.state = .loaded(.init(inputText: "question", selectedModel: local, availableModels: [local]))
        mockStreamMessage.chunks = [
            .token("Hello"), .usage(.init(promptTokens: 700, completionTokens: 2, totalTokens: 702))
        ]

        sut.send(.sendTapped)
        await sut.streamTask?.value
        sut.finishServerCatalog([LLMModel(id: "server")], scope: "scope", error: nil)
        sut.updateDeviceModels()

        guard case .loaded(let result) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(result.selectedModel, local)
        XCTAssertEqual(result.contextUsage?.estimatedInputTokens, 710)
        XCTAssertEqual(result.contextUsage?.maxInputTokens, 4_096)
        XCTAssertEqual(mockStreamMessage.receivedParameters, [settings.globalChatModelConfiguration.parameters])
        XCTAssertEqual(result.modelConfiguration, .default)
        XCTAssertEqual(result.availableModels.map(\.id), ["server", local.id])
        XCTAssertEqual(mockFetchMCPTools.executeCallCount, 0)
    }

    func test_send_localRejectionAfterCompaction_restoresHistoryWithoutSavingProvisionalSummary() async throws {
        let local = textOnlyModel(contextSize: 1_024)
        let device = DeviceInventory()
        device.readyModels = [local]
        let history = [
            ChatMessage(role: .user, content: String(repeating: "abc ", count: 1_200)),
            ChatMessage(role: .assistant, content: "Previous answer")
        ]
        let chat = Conversation(modelId: local.id, messages: history)
        let compaction = MockCompactConversationUseCase()
        compaction.result = CompactedConversation(summary: "Provisional summary", cursorMessageId: history[1].id)
        let sut = try makeDeviceChat(device, isPrivateChat: false, compaction: compaction)
        sut.state = .loaded(.init(
            conversation: chat, messages: history, inputText: "Next question", selectedModel: local
        ))
        mockStreamMessage.error = MLXChatError.contextExceeded

        sut.send(.sendTapped)
        await sut.streamTask?.value

        guard case .loaded(let result) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(compaction.callCount, 1)
        XCTAssertTrue(mockStreamMessage.receivedMessages.first?.first?.content.contains("Provisional summary") == true)
        XCTAssertNil(result.conversation?.contextSummary)
        XCTAssertNil(result.conversation?.contextSummaryCursorMessageId)
        XCTAssertEqual(result.inputText, "Next question")
        XCTAssertEqual(result.messages, history)
        XCTAssertEqual(mockSaveConversation.savedConversations.map(\.messages), [history])
        XCTAssertNil(mockSaveConversation.savedConversations.first?.contextSummary)
        sut.flushDraft()
    }

    func test_persistence_concurrentServerSelection_keepsOpenDeviceChatLocal() async {
        let local = LLMModel.appleDeviceModel(contextSize: 4_096)
        let server = LLMModel(id: "server")
        let chat = Conversation(modelId: local.id)
        sut.state = .loaded(.init(conversation: chat, selectedModel: local, availableModels: [local, server]))
        mockSaveConversation.executeHandler = { candidate, _ in
            var concurrent = candidate
            concurrent.modelId = server.id
            return concurrent
        }

        sut.send(.systemPromptChanged("Updated"))
        _ = await sut.persistenceTask?.value

        guard case .loaded(let result) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(result.selectedModel, local)
        XCTAssertEqual(result.conversation?.modelId, local.id)
        XCTAssertEqual(result.conversation?.systemPrompt, "Updated")
        XCTAssertNil(result.deviceToolConsent)
    }

    func test_loadConversation_sameDeviceChatUpdatedElsewhere_keepsLocalDraftAndRoute() throws {
        let local = LLMModel.appleDeviceModel(contextSize: 4_096)
        let server = LLMModel(id: "server")
        let device = DeviceInventory()
        device.readyModels = [local]
        let sut = try makeDeviceChat(device)
        var chat = Conversation(modelId: local.id)
        sut.state = .loaded(.init(
            conversation: chat, selectedModel: local, availableModels: [local, server]
        ))
        sut.editComposerText("private draft")
        sut.send(.attachmentAdded(data: Data([1]), fileName: "report.pdf", type: .pdf))
        chat.modelId = server.id
        chat.messages = [ChatMessage(role: .user, content: "concurrent message")]
        sut.send(.conversationLoaded(chat))

        guard case .loaded(let result) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(result.messages, chat.messages)
        XCTAssertEqual(result.selectedModel, local)
        XCTAssertEqual(result.conversation?.modelId, local.id)
        XCTAssertEqual(result.inputText, "private draft")
        XCTAssertEqual(result.pendingAttachments.map(\.fileName), ["report.pdf"])
        XCTAssertNil(sut.mcpDiscoveryTask)
    }

    func test_serverTools_consentRequiredAndBoundToChatAndScope() throws {
        let device = DeviceInventory()
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.test/v1"
        let sut = try makeDeviceChat(device, settings: settings)
        let model = LLMModel.mlxDeviceModel(offer: .init(
            name: "Synthetic", repoID: "Qwen/Synthetic-MLX-4bit", revision: String(repeating: "a", count: 40),
            capabilities: ["text", "functionCalling"]
        ), contextSize: 4_096, supportsTools: true)
        let current = ChatViewModel.LoadedState(
            selectedModel: model, availableModels: [model], modelCatalogScope: settings.getMCPAuthorizationScope(),
            isWebSearchEnabled: true, isWebSearchToolConfigured: true
        )
        sut.state = .loaded(current)
        let consent = try XCTUnwrap(sut.serverToolOffer(for: current))
        let localTools = Set(sut.agentToolDefinitions(for: current).map(\.function.name))
        XCTAssertEqual(localTools, ["get_current_datetime"])
        sut.send(.mcpButtonTapped)
        XCTAssertNil(sut.mcpDiscoveryTask)

        sut.send(.serverToolsChanged(consent))
        guard case .loaded(let enabled) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertTrue(sut.agentToolDefinitions(for: enabled).map(\.function.name).contains("web_search"))
        XCTAssertNotNil(sut.mcpDiscoveryTask)
        settings.setServerBaseURL("https://changed.test")
        XCTAssertFalse(sut.allowsServerTools(in: enabled))
        sut.send(.serverToolsChanged(nil))
        sut.send(.serverToolsChanged(consent))

        guard case .loaded(let revoked) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertNil(revoked.deviceToolConsent)
        XCTAssertNil(sut.mcpDiscoveryTask)
        XCTAssertEqual(Set(sut.agentToolDefinitions(for: revoked).map(\.function.name)), localTools)
    }

    func test_serverScopeChange_deviceChat_replacesServerChoicesWithoutDiscoveryOrResending() async throws {
        let device = DeviceInventory()
        let local = LLMModel.appleDeviceModel(contextSize: 4_096)
        device.readyModels = [local]
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://first.test"
        let sut = try makeDeviceChat(device, settings: settings)
        mockGetChatPreferences.selectedModelId = local.id
        mockFetchModels.result = .success([LLMModel(id: "old")])
        sut.send(.viewAppeared)
        await sut.loadTask?.value
        sut.send(.inputChanged("Unsent draft"))
        mockFetchModels.result = .success([LLMModel(id: "new")])
        settings.setServerBaseURL("https://second.test")

        NotificationCenter.default.post(name: .mcpToolSettingsDidChange, object: nil)
        await waitUntil {
            guard case .loaded(let current) = sut.state else { return false }
            return current.modelCatalogScope == settings.getMCPAuthorizationScope()
        }

        guard case .loaded(let result) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(result.selectedModel, local)
        XCTAssertEqual(result.inputText, "Unsent draft")
        XCTAssertEqual(result.availableModels.map(\.id), ["new", local.id])
        XCTAssertNil(result.deviceToolConsent)
        XCTAssertEqual(mockFetchMCPTools.executeCallCount, 0)
        XCTAssertTrue(mockStreamMessage.receivedMessages.isEmpty)
    }

    func test_serverTools_revokedDuringTurn_cancelsAndBlocksPreviouslyAuthorizedSearch() async throws {
        let device = DeviceInventory()
        let model = LLMModel.appleDeviceModel(contextSize: 4_096)
        device.readyModels = [model]
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.test"
        let agent = MockAgentStreamUseCase()
        agent.waitsForCancellation = true
        let sut = try makeDeviceChat(device, settings: settings, agent: agent)
        settings.globalChatModelConfiguration = .init(parameters: .init(temperature: 0.5, maxTokens: 512))
        let current = ChatViewModel.LoadedState(
            inputText: "Search", selectedModel: model, availableModels: [model],
            modelCatalogScope: settings.getMCPAuthorizationScope(), modelParameters: .init(maxTokens: 2_500),
            isWebSearchEnabled: true
        )
        sut.state = .loaded(current)
        sut.send(.serverToolsChanged(try XCTUnwrap(sut.serverToolOffer(for: current))))
        sut.send(.sendTapped)
        let task = try XCTUnwrap(sut.streamTask)
        defer { sut.send(.stopStreamingTapped) }
        await waitUntil { agent.receivedToolContext != nil }
        let context = try XCTUnwrap(agent.receivedToolContext)
        XCTAssertEqual(agent.receivedParameters, [ModelParameters(maxTokens: 2_500)])
        XCTAssertTrue(context.isConfigurationCurrent())
        XCTAssertTrue(agent.receivedToolNames.contains("web_search"))
        let call = ToolCall(
            id: "1", type: "function", function: .init(name: "web_search", arguments: #"{"query":"a"}"#)
        )
        let registry = context.toolRegistry
        let outcomes = try await registry.resolveAuthorization(registry.makeAuthorizationPlan(for: [call]))
        guard case .authorized(let invocation) = outcomes.first else { return XCTFail("Missing tool") }

        sut.send(.serverToolsChanged(nil))
        await task.value

        XCTAssertFalse(context.isConfigurationCurrent())
        XCTAssertFalse(device.busy)
        do {
            _ = try await registry.execute(invocation)
            XCTFail("Revoked search should not execute")
        } catch is CancellationError {}
        XCTAssertEqual(mockWebSearch.executeCallCount, 0)
    }

    func test_agentToolDefinitions_offline_respectsIndividualMemorySettings() throws {
        let settings = MockSettingsManager()
        settings.serverBaseURL = ""
        settings.disabledBuiltInTools = [.saveMemory]
        let sut = try makeDeviceChat(DeviceInventory(), settings: settings, isPrivateChat: false)
        let current = ChatViewModel.LoadedState(
            selectedModel: .appleDeviceModel(contextSize: 4_096), modelCatalogScope: settings.getMCPAuthorizationScope()
        )
        sut.state = .loaded(current)
        XCTAssertNil(sut.serverToolOffer(for: current))
        let definitions = sut.agentToolDefinitions(for: current)
        XCTAssertEqual(Set(definitions.map(\.function.name)), ["get_current_datetime", "delete_memory"])
        XCTAssertFalse(sut.deviceAgentPrompt("", tools: definitions).contains("save_memory"))
    }

    func textOnlyModel(contextSize: Int) -> LLMModel {
        .mlxDeviceModel(offer: .init(
            name: "Text", repoID: "Qwen/Synthetic-MLX-4bit", revision: String(repeating: "a", count: 40)
        ), contextSize: contextSize)
    }

    func makeDeviceChat(
        _ inventory: DeviceInventory, settings: MockSettingsManager = MockSettingsManager(),
        isPrivateChat: Bool = true, compaction: MockCompactConversationUseCase? = nil,
        agent: MockAgentStreamUseCase = MockAgentStreamUseCase()
    ) throws -> ChatViewModel {
        ChatViewModel(
            isPrivateChat: isPrivateChat, manageChatDraftsUseCase: try makeDraftsUseCase(),
            fetchModelsUseCase: mockFetchModels,
            manageDeviceModelsUseCase: ManageDeviceModelsUseCase(manager: inventory, runtime: MockDeviceModelRuntime()),
            streamMessageUseCase: mockStreamMessage, agentStreamUseCase: agent, webSearchUseCase: mockWebSearch,
            saveConversationUseCase: mockSaveConversation, getChatPreferencesUseCase: mockGetChatPreferences,
            saveSelectedModelUseCase: mockSaveSelectedModel, setWebSearchEnabledUseCase: mockSetWebSearchEnabled,
            fetchMCPToolsUseCase: mockFetchMCPTools,
            preferences: .make(settings: settings), resolveAudioModelIdsUseCase: mockResolveAudioModelIds,
            getUserProfileContextUseCase: mockGetUserProfileContext, getMemoryContextUseCase: mockGetMemoryContext,
            streamingBackgroundUseCase: mockStreamingBackground,
            notifyStreamingCompletedUseCase: mockNotifyStreamingCompleted, compactConversationUseCase: compaction
        )
    }
}
