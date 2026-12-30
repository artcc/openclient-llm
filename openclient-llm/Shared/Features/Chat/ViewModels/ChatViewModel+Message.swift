//
//  ChatViewModel+Message.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - Message

extension ChatViewModel {
    struct SendMessageContext {
        let chatID: UUID
        let serverScope: String?
        let text: String
        let messages: [ChatMessage]
        let modelId: String
        let assistantId: UUID
        let systemPrompt: String
        let parameters: ModelParameters
        let webSearchEnabled: Bool
        let modelCapabilities: [LLMModel.Capability]
        let selectedModel: LLMModel
        let contextWindowTokens: Int?
        let contextSummary: String?
        let contextSummaryCursorMessageId: UUID?
        let conversationConfiguration: ChatModelConfiguration

        var route: ChatTurnRoute {
            ChatTurnRoute(
                chatID: chatID, modelId: modelId, selectedModel: selectedModel, contextWindowTokens: contextWindowTokens
            )
        }
    }

    func isTurnServerCurrent(_ context: SendMessageContext) -> Bool {
        context.selectedModel.isOnDevice || context.serverScope == preferences.identity.scope
    }

    func validateTurnForDispatch(_ context: SendMessageContext) throws {
        try Task.checkCancellation()
        guard isTurnServerCurrent(context) else { throw CancellationError() }
        try activeSkillRun?.validate()
        if !context.selectedModel.isOnDevice { provisionalTurn = nil }
    }

    func streamWithWebSearch(_ context: SendMessageContext) async {
        await runTurn(context)
        guard context.selectedModel.isOnDevice else { return }
        await manageDeviceModelsUseCase.finishUse(context.modelId)
        updateDeviceModels()
    }

    private func runTurn(_ context: SendMessageContext) async {
        guard !Task.isCancelled, isActiveStream(context.assistantId),
              case .loaded(let loadedState) = state, loadedState.chatID == context.chatID else { return }
        guard isTurnServerCurrent(context) else {
            cancelActiveStreaming()
            return
        }
        if context.selectedModel.mode == .imageGeneration {
            provisionalTurn = nil
            await performImageGeneration(context)
            return
        }
        let useAgentMode = context.modelCapabilities.contains(.functionCalling)
        if useAgentMode {
            await performAgentStreaming(context)
        } else {
            await performStreaming(context)
        }
    }

    func sendMessage() {
        commitComposerEdit()
        guard case .loaded(var loadedState) = state else { return }
        guard !loadedState.isPreparingAttachment,
              !loadedState.isStartingRecording, !loadedState.isRecording, !loadedState.isTranscribing else { return }
        let text = loadedState.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !loadedState.pendingAttachments.isEmpty,
              let model = loadedState.selectedModel else { return }
        manageAppReviewUseCase?.invalidateLastResponse()
        guard validateImageGenerationInput(
            text: text,
            attachments: loadedState.pendingAttachments,
            model: model
        ) else { return }

        guard validateDeviceImages(loadedState.pendingAttachments, in: loadedState) else { return }
        if !selectedSkills.isEmpty {
            prepareSkillSend(selectedSkills, text: text, model: model, snapshot: loadedState)
            return
        }
        guard let reservation = reserveModel(model, in: loadedState, sendingDraft: true) else { return }
        if activeAssistantMessageId != nil {
            cancelActiveStreaming()
            guard case .loaded(var loadedState) = state else { return }
            let followUpText = loadedState.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !followUpText.isEmpty || !loadedState.pendingAttachments.isEmpty else { return }
            performSend(text: followUpText, reservation: reservation, loadedState: &loadedState)
        } else {
            performSend(text: text, reservation: reservation, loadedState: &loadedState)
        }
    }

    func prepareMessageState(text: String, model: LLMModel, loadedState: inout LoadedState) -> UUID {
        let draftParent = draftConversation(in: loadedState)
        if loadedState.conversation == nil, !isPrivateChat {
            loadedState.conversation = Conversation(
                id: loadedState.pendingSessionId,
                modelId: model.id,
                systemPrompt: loadedState.systemPrompt,
                contextWindowTokens: loadedState.contextWindowTokens
            )
        }
        let userMessage = ChatMessage(role: .user, content: text, attachments: loadedState.pendingAttachments)
        loadedState.errorMessage = nil
        if let draftParent, model.isOnDevice {
            captureSubmittedDraft(for: draftParent.id, messageID: userMessage.id, in: &loadedState)
        }
        loadedState.messages.append(userMessage)
        loadedState.inputText = ""
        loadedState.inputRevision += 1
        loadedState.pendingAttachments = []
        let assistantMessage = ChatMessage(
            role: .assistant, content: "", generatedOnDevice: model.isOnDevice ? true : nil
        )
        loadedState.beginResponse(assistantMessage, model: model)
        refreshContextUsage(in: &loadedState)
        if loadedState.conversation?.title.isEmpty == true {
            loadedState.conversation?.title = text.isEmpty
                ? String(localized: "New Conversation")
                : String(text.prefix(50))
        }
        state = .loaded(loadedState)
        if let draftParent, !model.isOnDevice {
            pendingDrafts[draftParent.id] = PendingDraft(text: "", parentRevision: draftParent.updatedAt)
            flushDraft()
        }
        return assistantMessage.id
    }

    func performSend(
        text: String, reservation: ReservedModel, loadedState: inout LoadedState,
        capturedConfiguration: ChatModelConfiguration? = nil
    ) {
        log(.init(.info, "sendMessage attachments=\(loadedState.pendingAttachments.count)"))

        let model = reservation.model
        let configuration = capturedConfiguration ?? effectiveModelConfiguration(for: loadedState)
        activeModelConfiguration = configuration
        let assistantId = prepareMessageState(text: text, model: model, loadedState: &loadedState)
        let currentMessages = loadedState.messages.filter { $0.id != assistantId }
        let systemPrompt = loadedState.systemPrompt
        let parameters = configuration.parameters
        let webSearchEnabled = loadedState.effectiveSearch
        let modelCapabilities = model.capabilities
        let contextWindowTokens = configuration.contextWindowTokens
        let conversationConfiguration = loadedState.modelConfiguration
        let contextSummary = loadedState.conversation?.contextSummary
        let contextSummaryCursorMessageId = loadedState.conversation?.contextSummaryCursorMessageId
        let chatID = loadedState.chatID

        streamTask?.cancel()
        activeAssistantMessageId = assistantId
        beginStreamingBackground(for: assistantId)
        streamTask = Task {
            await streamWithWebSearch(SendMessageContext(
                chatID: chatID,
                serverScope: reservation.serverScope,
                text: text,
                messages: currentMessages,
                modelId: model.id,
                assistantId: assistantId,
                systemPrompt: systemPrompt,
                parameters: parameters,
                webSearchEnabled: webSearchEnabled,
                modelCapabilities: modelCapabilities,
                selectedModel: model,
                contextWindowTokens: contextWindowTokens,
                contextSummary: contextSummary,
                contextSummaryCursorMessageId: contextSummaryCursorMessageId,
                conversationConfiguration: conversationConfiguration
            ))
        }
    }
}
