//
//  ChatViewModel+EditExport.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 03/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - Phase 6: Export, Regenerate, Edit, Branch

extension ChatViewModel {
    func exportConversation() {
        guard case .loaded(var loadedState) = state,
              let conversation = loadedState.conversation else { return }

        do {
            let data = try exportConversationUseCase.execute(conversation)
            loadedState.exportedData = data
            state = .loaded(loadedState)
            log(.init(.success, "exportConversation completed"))
        } catch {
            loadedState.errorMessage = error.localizedDescription
            state = .loaded(loadedState)
            log(.init(.error, "exportConversation failed type=\(type(of: error))"))
            scheduleErrorDismiss()
        }
    }

    func clearExportedData() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.exportedData = nil
        state = .loaded(loadedState)
    }

    func regenerateLastResponse() {
        cancelSkillPreparation()
        guard case .loaded(var loadedState) = state,
              !loadedState.isStreaming,
              let model = loadedState.selectedModel else { return }

        guard loadedState.messages.last?.role == .assistant else { return }
        manageAppReviewUseCase?.invalidateLastResponse()
        guard validateImageEditRegeneration(model: model, loadedState: loadedState) else { return }
        if model.mode == .imageGeneration {
            guard let userMessage = loadedState.messages.last(where: { $0.role == .user }),
                  validateImageGenerationInput(
                    text: userMessage.content,
                    attachments: userMessage.attachments,
                    model: model
                  ) else { return }
        }
        guard loadedState.messages.count > 1, let reservation = reserveModel(model, in: loadedState) else { return }
        let previousAssistant = loadedState.messages.removeLast()
        let configuration = captureModelConfiguration(for: loadedState)
        let retainedImages = regenerationAttachments(
            previousAssistant: previousAssistant, model: model, messages: &loadedState.messages
        )
        invalidateCompactionIfNeeded(in: &loadedState, changedAt: loadedState.messages.count)

        let assistantMessageId = appendReplacementResponse(in: &loadedState, model: model, attachments: retainedImages)
        let currentMessages = loadedState.messages.filter { $0.id != assistantMessageId }
        log(.init(.info, "regenerateLastResponse messages=\(currentMessages.count)"))
        streamTask?.cancel()
        activeAssistantMessageId = assistantMessageId
        beginStreamingBackground(for: assistantMessageId)
        streamTask = Task {
            await streamWithWebSearch(SendMessageContext(
                chatID: loadedState.chatID, serverScope: reservation.serverScope, text: "",
                messages: currentMessages,
                modelId: model.id,
                assistantId: assistantMessageId,
                systemPrompt: loadedState.systemPrompt,
                parameters: configuration.parameters,
                webSearchEnabled: loadedState.effectiveSearch,
                modelCapabilities: model.capabilities,
                selectedModel: model,
                contextWindowTokens: configuration.contextWindowTokens,
                contextSummary: loadedState.conversation?.contextSummary,
                contextSummaryCursorMessageId: loadedState.conversation?.contextSummaryCursorMessageId,
                conversationConfiguration: loadedState.modelConfiguration
            ))
        }
    }

    func editAndResend(id: UUID, newContent: String) {
        cancelSkillPreparation()
        guard case .loaded(var loadedState) = state,
              !loadedState.isStreaming,
              let model = loadedState.selectedModel else { return }

        let trimmed = newContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Find the message index
        guard let messageIndex = loadedState.messages.firstIndex(where: { $0.id == id }),
              loadedState.messages[messageIndex].role == .user else { return }
        manageAppReviewUseCase?.invalidateLastResponse()
        guard validateImageGenerationInput(
            text: trimmed,
            attachments: loadedState.messages[messageIndex].attachments,
            model: model
        ) else { return }

        guard validateDeviceImages(loadedState.messages[messageIndex].attachments, in: loadedState),
              let reservation = reserveModel(model, in: loadedState) else { return }
        provisionalTurn?.edit = RejectedEdit(messageID: id, text: newContent)
        loadedState.rejectedEdit = nil
        // Update content and remove all messages after it (including previous assistant response)
        loadedState.messages[messageIndex].content = trimmed
        loadedState.messages[messageIndex].imageGenerationAttempted = nil
        loadedState.messages[messageIndex].imageOperationAttempted = nil
        loadedState.messages = Array(loadedState.messages.prefix(messageIndex + 1))
        invalidateCompactionIfNeeded(in: &loadedState, changedAt: messageIndex)

        let configuration = captureModelConfiguration(for: loadedState)

        let assistantMessageId = appendReplacementResponse(in: &loadedState, model: model)
        let currentMessages = loadedState.messages.filter { $0.id != assistantMessageId }
        let webSearchEnabled = loadedState.effectiveSearch
        let modelCapabilities = model.capabilities

        log(.init(.info, "editAndResend onDevice=\(model.isOnDevice)"))
        streamTask?.cancel()
        activeAssistantMessageId = assistantMessageId
        beginStreamingBackground(for: assistantMessageId)
        streamTask = Task {
            await streamWithWebSearch(SendMessageContext(
                chatID: loadedState.chatID, serverScope: reservation.serverScope, text: trimmed,
                messages: currentMessages,
                modelId: model.id,
                assistantId: assistantMessageId,
                systemPrompt: loadedState.systemPrompt,
                parameters: configuration.parameters,
                webSearchEnabled: webSearchEnabled,
                modelCapabilities: modelCapabilities,
                selectedModel: model,
                contextWindowTokens: configuration.contextWindowTokens,
                contextSummary: loadedState.conversation?.contextSummary,
                contextSummaryCursorMessageId: loadedState.conversation?.contextSummaryCursorMessageId,
                conversationConfiguration: loadedState.modelConfiguration
            ))
        }
    }

    func forkConversation(fromMessage messageId: UUID) {
        cancelSkillPreparation()
        guard !isPrivateChat, case .loaded(let loadedState) = state,
              loadedState.provisionalAgentReplyID != messageId else { return }
        let source = provisionalTurn?.original ?? loadedState
        guard var conversation = source.conversation else { return }
        // A visible user message can precede the first persistence checkpoint of the response.
        conversation.messages = source.messages
        if let provisionalID = loadedState.provisionalAgentReplyID {
            conversation.messages.removeAll { $0.id == provisionalID }
        }
        let pendingSave = queuedPersistenceConversation?.id == conversation.id ? persistenceTask : nil
        let resetGeneration = persistenceResetGeneration

        Task { [conversation, initialFolderID] in
            do {
                let saved = await pendingSave?.value
                guard resetGeneration == persistenceResetGeneration else { return }
                let fork = try await branchConversationUseCase.execute(
                    conversation: conversation,
                    fromMessageId: messageId,
                    initialFolderID: saved?.lastSave == nil ? initialFolderID : nil
                )
                NotificationCenter.default.post(name: .conversationDidUpdate, object: nil)
                guard case .loaded(var currentState) = state, currentState.conversation?.id == conversation.id else {
                    return
                }
                currentState.branchedConversation = fork
                state = .loaded(currentState)
                onForkCreated?(fork)
                log(.init(.success, "forkConversation completed"))
            } catch {
                guard case .loaded(var currentState) = state, currentState.conversation?.id == conversation.id else {
                    return
                }
                currentState.errorMessage = error.localizedDescription
                state = .loaded(currentState)
                log(.init(.error, "forkConversation failed type=\(type(of: error))"))
                scheduleErrorDismiss()
            }
        }
    }

    func clearBranchedConversation() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.branchedConversation = nil
        state = .loaded(loadedState)
    }

    func handlePhase6Event(_ event: Event) {
        switch event {
        case .exportConversation:
            exportConversation()
        case .exportDataConsumed:
            clearExportedData()
        case .regenerateLastResponse:
            regenerateLastResponse()
        case .retryInterruptedResponse(let messageId):
            retryInterruptedResponse(messageId)
        case .editMessage(let id, let newContent):
            editAndResend(id: id, newContent: newContent)
        case .forkFromMessage(let messageId):
            forkConversation(fromMessage: messageId)
        case .branchedConversationConsumed:
            clearBranchedConversation()
        case .toggleFavourite(let id):
            toggleFavourite(id)
        default:
            break
        }
    }

    func toggleFavourite(_ id: UUID) {
        guard case .loaded(var loadedState) = state,
              let index = loadedState.messages.firstIndex(where: { $0.id == id }) else { return }

        loadedState.messages[index].isFavourite.toggle()
        state = .loaded(loadedState)
        scheduleConversationPersistence()
        log(.init(.debug, "toggleFavourite isFavourite=\(loadedState.messages[index].isFavourite)"))
    }

    func invalidateCompactionIfNeeded(in state: inout LoadedState, changedAt messageIndex: Int) {
        guard var conversation = state.conversation else { return }
        guard let cursorMessageId = conversation.contextSummaryCursorMessageId,
              let cursorIndex = state.messages.firstIndex(where: { $0.id == cursorMessageId }),
              cursorIndex < messageIndex else {
            conversation.contextSummary = nil
            conversation.contextSummaryCursorMessageId = nil
            state.conversation = conversation
            return
        }
    }
}

// MARK: - Private

private extension ChatViewModel {
    func appendReplacementResponse(
        in loadedState: inout LoadedState, model: LLMModel, attachments: [ChatMessage.Attachment] = []
    ) -> UUID {
        cancelSpeechIfSourceChanged(in: &loadedState)
        let message = ChatMessage(
            role: .assistant, content: "", attachments: attachments,
            generatedOnDevice: loadedState.isDeviceChat ? true : nil
        )
        loadedState.beginResponse(message, model: model)
        loadedState.errorMessage = nil
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
        return message.id
    }

    func validateImageEditRegeneration(model: LLMModel, loadedState: LoadedState) -> Bool {
        guard model.supportsNativeImageGeneration,
              ImageOperationAttempt(messages: loadedState.messages).preventsNativeRestart else { return true }

        var current = loadedState
        current.errorMessage = String(localized: """
            This image request cannot be regenerated with the selected model. \
            Start a new message and attach any image needed.
            """)
        state = .loaded(current)
        scheduleErrorDismiss()
        return false
    }

    func regenerationAttachments(
        previousAssistant: ChatMessage,
        model: LLMModel,
        messages: inout [ChatMessage]
    ) -> [ChatMessage.Attachment] {
        guard let userIndex = messages.lastIndex(where: { $0.role == .user }),
              ImageOperationAttempt(messages: messages).wasAttempted else { return [] }

        if model.supportsNativeImageGeneration {
            // Native regeneration restarts the turn instead of reusing completed tool generation.
            messages = Array(messages.prefix(userIndex + 1))
            messages[userIndex].imageGenerationAttempted = nil
            messages[userIndex].imageOperationAttempted = nil
            return []
        }
        return previousAssistant.attachments.filter { $0.type == .image }
    }
}
