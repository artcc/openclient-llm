//
//  ChatViewModelTests+DeviceTurns.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension ChatViewModelTests {
    func test_viewDisappeared_duringFirstLocalSend_persistsQuestionAndAttachment() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        sut.state = .loaded(.init(inputText: "Question", selectedModel: model))
        sut.send(.attachmentAdded(data: Data([1]), fileName: "report.pdf", type: .pdf))
        sut.send(.sendTapped)
        let task = try XCTUnwrap(sut.streamTask)
        sut.send(.viewDisappeared)
        await task.value
        _ = await sut.persistenceTask?.value

        let saved = try XCTUnwrap(mockSaveConversation.savedConversations.last)
        XCTAssertEqual(saved.messages.map(\.content), ["Question"])
        XCTAssertEqual(saved.messages.first?.attachments.map(\.fileName), ["report.pdf"])
    }

    func test_stopDuringPreparation_newDraft_keepsSentTextAndAttachmentsTogether() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        let chat = Conversation(modelId: model.id, messages: [ChatMessage(role: .user, content: "Earlier")])
        sut.state = .loaded(.init(conversation: chat, messages: chat.messages, inputText: "A", selectedModel: model))
        sut.send(.attachmentAdded(data: Data([1]), fileName: "report.pdf", type: .pdf))
        sut.send(.sendTapped)
        let task = try XCTUnwrap(sut.streamTask)
        sut.editComposerText("B")
        sut.send(.stopStreamingTapped)
        await task.value
        _ = await sut.persistenceTask?.value

        guard case .loaded(let current) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(sut.composerText, "B")
        XCTAssertTrue(current.pendingAttachments.isEmpty)
        let saved = try XCTUnwrap(mockSaveConversation.savedConversations.last)
        XCTAssertEqual(saved.messages.map(\.content), ["Earlier", "A"])
        XCTAssertEqual(saved.messages.last?.attachments.map(\.fileName), ["report.pdf"])
        sut.flushDraft()
    }

    func test_retry_expirationBeforeFirstDeviceToken_marksNewAttempt() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        let old = ChatMessage(role: .assistant, content: "", responseInterruption: .backgroundTaskEnded)
        let chat = Conversation(modelId: model.id, messages: [ChatMessage(role: .user, content: "Question"), old])
        sut.state = .loaded(.init(conversation: chat, messages: chat.messages, selectedModel: model))
        mockStreamMessage.onExecute = { [background = mockStreamingBackground] in background?.expire() }

        sut.send(.retryInterruptedResponse(old.id))
        let attempt = try XCTUnwrap(sut.activeAssistantMessageId)
        await sut.streamTask?.value
        _ = await sut.persistenceTask?.value

        let saved = try XCTUnwrap(mockSaveConversation.savedConversations.last)
        XCTAssertNotEqual(attempt, old.id)
        XCTAssertEqual(saved.messages.last?.id, attempt)
        XCTAssertEqual(saved.messages.last?.responseInterruption, .backgroundTaskEnded)
    }

    func test_prepareForAppHandoff_devicePreflight_keepsQuestionWithoutProvisionalSummary() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        let chat = Conversation(modelId: model.id, messages: [ChatMessage(role: .user, content: "Earlier")])
        sut.state = .loaded(.init(conversation: chat, messages: chat.messages, inputText: "Next", selectedModel: model))
        sut.send(.sendTapped)
        let task = try XCTUnwrap(sut.streamTask)
        guard case .loaded(var current) = sut.state else { return XCTFail("Missing chat") }
        current.conversation?.contextSummary = "Provisional"
        current.conversation?.contextSummaryCursorMessageId = chat.messages.first?.id
        sut.state = .loaded(current)

        let result = await sut.prepareForAppHandoff()
        await task.value

        guard case .conversation(let saved) = result else { return XCTFail("Missing handoff") }
        XCTAssertEqual(saved.messages.map(\.content), ["Earlier", "Next"])
        XCTAssertNil(saved.contextSummary)
        XCTAssertNil(saved.contextSummaryCursorMessageId)
    }

    func test_editMessage_discardedOutputBeforeInvalidCall_restoresOriginalHistory() async throws {
        let model = LLMModel.mlxDeviceModel(offer: .init(
            name: "Synthetic", repoID: "Qwen/Synthetic-MLX-4bit", revision: String(repeating: "a", count: 40),
            capabilities: ["text", "functionCalling"]
        ), contextSize: 4_096, supportsTools: true)
        let inventory = DeviceInventory()
        inventory.readyModels = [model]
        let agent = MockAgentStreamUseCase()
        agent.events = [.reasoning("Thinking"), .token("Checking"), .responseDiscarded]
        agent.error = AgentStreamError.invalidResponse
        let sut = try makeDeviceChat(inventory, isPrivateChat: false, agent: agent)
        let question = ChatMessage(role: .user, content: "Original")
        let history = [question, ChatMessage(role: .assistant, content: "Answer")]
        let chat = Conversation(modelId: model.id, messages: history)
        sut.state = .loaded(.init(conversation: chat, messages: history, selectedModel: model))

        sut.send(.editMessage(id: question.id, newContent: "Replacement"))
        await sut.streamTask?.value

        guard case .loaded(let current) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(agent.executeCallCount, 1)
        XCTAssertEqual(current.messages, history)
        XCTAssertEqual(current.rejectedEdit?.text, "Replacement")
        XCTAssertEqual(mockSaveConversation.savedConversations.map(\.messages), [history])
    }

    func test_send_rejectedFirstMessage_restoresDraftWithoutSavingAnEmptyChat() async throws {
        let inventory = DeviceInventory()
        let apple = LLMModel.appleDeviceModel(contextSize: 4_096)
        inventory.readyModels = [apple, textOnlyModel(contextSize: 4_096)]
        let agent = MockAgentStreamUseCase()
        agent.error = AppleChatError.contextExceeded
        mockStreamMessage.error = MLXChatError.contextExceeded
        let sut = try makeDeviceChat(inventory, isPrivateChat: false, agent: agent)
        for model in inventory.readyModels {
            let chat = Conversation(modelId: model.id)
            sut.state = .loaded(.init(conversation: chat, inputText: "Question", selectedModel: model))

            sut.send(.sendTapped)
            await sut.streamTask?.value

            guard case .loaded(let current) = sut.state else { return XCTFail("Missing chat") }
            XCTAssertNotNil(current.errorMessage)
            XCTAssertEqual(current.inputText, "Question")
            XCTAssertTrue(current.messages.isEmpty)
            XCTAssertTrue(mockSaveConversation.savedConversations.isEmpty)
        }
    }

    func test_send_expirationAfterCompaction_preservesRetryWithoutSavingProvisionalSummary() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 1_024)
        inventory.readyModels = [model]
        let history = [
            ChatMessage(role: .user, content: String(repeating: "abc ", count: 1_200)),
            ChatMessage(role: .assistant, content: "Previous answer")
        ]
        let chat = Conversation(modelId: model.id, messages: history)
        let compaction = MockCompactConversationUseCase()
        compaction.result = CompactedConversation(summary: "Provisional", cursorMessageId: history[1].id)
        let sut = try makeDeviceChat(inventory, isPrivateChat: false, compaction: compaction)
        sut.state = .loaded(.init(conversation: chat, messages: history, inputText: "Next", selectedModel: model))
        mockStreamMessage.onExecute = { [background = mockStreamingBackground] in background?.expire() }

        sut.send(.sendTapped)
        await sut.streamTask?.value
        _ = await sut.persistenceTask?.value

        XCTAssertEqual(compaction.callCount, 1)
        let saved = try XCTUnwrap(mockSaveConversation.savedConversations.last)
        XCTAssertNil(saved.contextSummary)
        XCTAssertNil(saved.contextSummaryCursorMessageId)
        XCTAssertEqual(saved.messages.dropLast().last?.content, "Next")
        XCTAssertEqual(saved.messages.last?.responseInterruption, .backgroundTaskEnded)
    }

    func test_selectModel_staleServerCatalog_refreshesDeviceToolOfferWithoutConsent() async throws {
        let inventory = DeviceInventory()
        let model = LLMModel.appleDeviceModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://first.test"
        let sut = try makeDeviceChat(inventory, settings: settings)
        let server = LLMModel(id: "old")
        sut.state = .loaded(.init(
            selectedModel: server, availableModels: [server, model],
            modelCatalogScope: settings.getMCPAuthorizationScope()
        ))
        settings.setServerBaseURL("https://second.test")
        mockFetchModels.result = .success([LLMModel(id: "new")])

        sut.send(.modelSelected(model))
        await sut.loadTask?.value

        guard case .loaded(let current) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(current.availableModels.map(\.id), ["new", model.id])
        XCTAssertEqual(sut.serverToolOffer(for: current)?.server, "https://second.test")
        XCTAssertFalse(sut.allowsServerTools(in: current))
        XCTAssertEqual(mockFetchMCPTools.executeCallCount, 0)
    }

    func test_selectModel_firstServerConfiguredAfterOfflineLaunch_offersToolsWithoutDiscovery() async throws {
        let inventory = DeviceInventory()
        let model = LLMModel.appleDeviceModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let settings = MockSettingsManager()
        let sut = try makeDeviceChat(inventory, settings: settings)
        sut.state = .loaded(sut.makeLoadedState(models: [model], pending: nil, localOnly: true))
        settings.setServerBaseURL("https://new.test")

        sut.send(.modelSelected(model))
        await sut.loadTask?.value

        guard case .loaded(let current) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(sut.serverToolOffer(for: current)?.server, "https://new.test")
        XCTAssertFalse(sut.allowsServerTools(in: current))
        XCTAssertEqual(mockFetchMCPTools.executeCallCount, 0)
    }
}
