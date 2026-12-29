//
//  ChatViewModelTests+DeviceTurns.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation
import XCTest
@testable import openclient_llm

extension ChatViewModelTests {
    func test_availabilityChanges_localModelRemoved_keepsDraftWithoutServerFallback() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        let server = LLMModel(id: "server")
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory)
        sut.state = .loaded(.init(inputText: "draft", selectedModel: model, availableModels: [server, model]))
        let updated = expectation(description: "Chat applied inventory change")
        withObservationTracking { _ = sut.state } onChange: { updated.fulfill() }

        inventory.readyModels = []
        inventory.notifications.post(name: .deviceModelsDidChange, object: nil)
        await fulfillment(of: [updated], timeout: 2)

        guard case .loaded(let state) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(state.inputText, "draft")
        XCTAssertNil(state.selectedModel)
        XCTAssertEqual(state.unavailableDeviceID, model.id)
        XCTAssertEqual(state.availableModels, [server])
    }

    func test_enterBackground_activeMLXTurn_interruptsBeforeReturning() async throws {
        let reset = expectation(description: "MLX runtime reset")
        let runtime = MockDeviceModelRuntime()
        await runtime.observeReset { reset.fulfill() }
        let sut = ChatViewModel(
            isPrivateChat: true,
            manageDeviceModelsUseCase: ManageDeviceModelsUseCase(manager: DeviceInventory(), runtime: runtime),
            preferences: .make(settings: MockSettingsManager()),
            streamingBackgroundUseCase: mockStreamingBackground,
            notifyStreamingCompletedUseCase: mockNotifyStreamingCompleted
        )
        let reply = ChatMessage(role: .assistant, content: "Partial")
        sut.state = .loaded(.init(
            messages: [reply], isStreaming: true, selectedModel: textOnlyModel(contextSize: 4_096)
        ))
        sut.activeAssistantMessageId = reply.id
        sut.beginStreamingBackground(for: reply.id)

        mockStreamingBackground.enterBackground()

        guard case .loaded(let state) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertFalse(state.isStreaming)
        XCTAssertTrue(state.messages.last?.isInterruptedResponse == true)
        XCTAssertEqual(mockStreamingBackground.completionResults, [false])
        XCTAssertNil(sut.backgroundPersistenceObserver)
        await fulfillment(of: [reset], timeout: 2)
    }

    func test_willReset_activeLocalTurn_stopsAndRevokesConsentSynchronously() throws {
        let inventory = DeviceInventory()
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.test/v1"
        let sut = try makeDeviceChat(inventory, settings: settings, isPrivateChat: false)
        let model = LLMModel.appleDeviceModel(contextSize: 4_096)
        let chat = Conversation(modelId: model.id, messages: [ChatMessage(role: .user, content: "Question")])
        var current = ChatViewModel.LoadedState(
            conversation: chat, messages: chat.messages, isStreaming: true, selectedModel: model,
            modelCatalogScope: settings.getMCPAuthorizationScope()
        )
        current.deviceToolConsent = try XCTUnwrap(sut.serverToolOffer(for: current))
        sut.state = .loaded(current)

        inventory.notifications.post(name: .deviceModelsWillReset, object: inventory)

        guard case .loaded(let state) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertFalse(state.isStreaming)
        XCTAssertNil(state.deviceToolConsent)
        XCTAssertNil(sut.persistenceTask)
    }

    func test_viewAppeared_deviceDraftAfterTemporaryUnavailability_keepsTextAttachmentsAndRoute() async throws {
        let model = textOnlyModel(contextSize: 4_096)
        let inventory = DeviceInventory()
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        sut.state = .loaded(.init(inputText: "Question", selectedModel: model))
        sut.send(.attachmentAdded(data: Data([1]), fileName: "note.pdf", type: .pdf))
        sut.updateDeviceModels()
        sut.send(.viewDisappeared)
        inventory.readyModels = [model]
        mockFetchModels.result = .success([LLMModel(id: "server")])
        sut.send(.viewAppeared)
        await sut.loadTask?.value

        guard case .loaded(let state) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(state.inputText, "Question")
        XCTAssertEqual(state.pendingAttachments.map(\.fileName), ["note.pdf"])
        XCTAssertEqual(state.selectedModel, model)
        XCTAssertNil(state.deviceToolConsent)
    }

    func test_send_localPreparation_keepsStoredDraftUntilAcceptance() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        let chat = Conversation(modelId: model.id, messages: [ChatMessage(role: .user, content: "Earlier")])
        sut.state = .loaded(.init(conversation: chat, messages: chat.messages, selectedModel: model))
        sut.editComposerText("Question")
        sut.flushDraft()
        mockStreamMessage.chunks = [.token("Answer")]

        sut.send(.sendTapped)
        XCTAssertEqual(try sut.manageChatDraftsUseCase.record(for: chat.id)?.text, "Question")
        sut.refreshDraft()
        XCTAssertEqual(sut.composerText, "")
        await sut.streamTask?.value
        XCTAssertEqual(try sut.manageChatDraftsUseCase.record(for: chat.id)?.text, "")
        XCTAssertEqual(mockSaveConversation.savedConversations.last?.messages.last?.content, "Answer")
    }

    func test_send_rejectedAfterNewDraftCleared_preservesExplicitClearAndSentMessage() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        let chat = Conversation(modelId: model.id, messages: [ChatMessage(role: .user, content: "Earlier")])
        sut.state = .loaded(.init(conversation: chat, messages: chat.messages, inputText: "A", selectedModel: model))
        mockStreamMessage.error = MLXChatError.contextExceeded
        sut.send(.sendTapped)
        sut.editComposerText("B")
        sut.editComposerText("")
        sut.flushDraft()
        await sut.streamTask?.value
        XCTAssertEqual(sut.composerText, "")
        XCTAssertEqual(mockSaveConversation.savedConversations.last?.messages.map(\.content), ["Earlier", "A"])
    }

    func test_send_newerStoredDraftDuringLocalGeneration_isNotClearedByPreviousTurn() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        let chat = Conversation(modelId: model.id, messages: [ChatMessage(role: .user, content: "Earlier")])
        sut.state = .loaded(.init(conversation: chat, messages: chat.messages, selectedModel: model))
        sut.editComposerText("Question")
        mockStreamMessage.chunks = [.token("Answer")]
        sut.send(.sendTapped)
        try sut.manageChatDraftsUseCase.save(
            text: "Newer", for: chat.id, parentRevision: chat.updatedAt, replacingSubmittedRevision: nil
        )
        sut.refreshDraft()
        await sut.streamTask?.value

        XCTAssertEqual(sut.composerText, "Newer")
        XCTAssertEqual(try sut.manageChatDraftsUseCase.record(for: chat.id)?.text, "Newer")
    }

    func test_send_retypedSameTextDuringGeneration_keepsNewDraft() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        let chat = Conversation(modelId: model.id, messages: [ChatMessage(role: .user, content: "Earlier")])
        sut.state = .loaded(.init(conversation: chat, messages: chat.messages, selectedModel: model))
        sut.editComposerText("Continue")
        mockStreamMessage.chunks = [.token("Answer")]
        sut.send(.sendTapped)
        sut.editComposerText("Continue")
        sut.flushDraft()
        await sut.streamTask?.value
        sut.refreshDraft()

        XCTAssertEqual(sut.composerText, "Continue")
        XCTAssertEqual(try sut.manageChatDraftsUseCase.record(for: chat.id)?.text, "Continue")
    }

    func test_send_rejectedAfterAnotherWindowClearedDraft_respectsNewerRevision() async throws {
        let inventory = DeviceInventory()
        let model = textOnlyModel(contextSize: 4_096)
        inventory.readyModels = [model]
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        let chat = Conversation(modelId: model.id, messages: [ChatMessage(role: .user, content: "Earlier")])
        sut.state = .loaded(.init(conversation: chat, messages: chat.messages, selectedModel: model))
        sut.editComposerText("Question")
        mockStreamMessage.error = MLXChatError.contextExceeded
        sut.send(.sendTapped)
        try sut.manageChatDraftsUseCase.save(
            text: "", for: chat.id, parentRevision: chat.updatedAt, replacingSubmittedRevision: nil
        )
        sut.refreshDraft()
        await sut.streamTask?.value
        sut.flushDraft()

        XCTAssertEqual(sut.composerText, "")
        XCTAssertEqual(try sut.manageChatDraftsUseCase.record(for: chat.id)?.text, "")
        XCTAssertEqual(mockSaveConversation.savedConversations.last?.messages.last?.content, "Question")
    }

    func test_fork_duringDevicePreflight_excludesProvisionalSummary() async throws {
        let model = textOnlyModel(contextSize: 4_096)
        let previous = ChatMessage(role: .user, content: "Earlier")
        let chat = Conversation(modelId: model.id, messages: [previous])
        var current = ChatViewModel.LoadedState(conversation: chat, messages: chat.messages, selectedModel: model)
        sut.provisionalTurn = .init(original: current, sendingDraft: true)
        current.conversation?.contextSummary = "Provisional"
        current.conversation?.contextSummaryCursorMessageId = previous.id
        sut.state = .loaded(current)
        mockBranchConversation.branchResult = .success(chat)

        sut.forkConversation(fromMessage: previous.id)
        await waitUntil { !self.mockBranchConversation.executedConversations.isEmpty }
        let source = try XCTUnwrap(mockBranchConversation.executedConversations.first)
        XCTAssertNil(source.contextSummary)
        XCTAssertNil(source.contextSummaryCursorMessageId)
    }

    func test_updateDeviceModels_removedDefaultInEmptyChat_requiresSelectionAfterReinstall() throws {
        let model = textOnlyModel(contextSize: 4_096)
        let inventory = DeviceInventory()
        let sut = try makeDeviceChat(inventory, isPrivateChat: false)
        let chat = Conversation(modelId: model.id)
        sut.state = .loaded(.init(conversation: chat, inputText: "Draft", selectedModel: model))
        mockGetChatPreferences.requiresModelSelection = true
        sut.updateDeviceModels()
        inventory.readyModels = [model]
        sut.updateDeviceModels()

        guard case .loaded(let state) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertNil(state.selectedModel)
        XCTAssertTrue(state.awaitingDeviceReplacement)
        XCTAssertEqual(sut.composerText, "Draft")
        sut.send(.conversationLoaded(chat))
        guard case .loaded(let restored) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertNil(restored.selectedModel)
        XCTAssertTrue(restored.awaitingDeviceReplacement)
    }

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
