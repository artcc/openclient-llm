//
//  ChatViewModel+ImageTools.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 10/09/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel {
    func updateImageToolModelNames(registry: ToolRegistry) {
        guard case .loaded(var loadedState) = state else { return }
        let names = Set(registry.definitions.map(\.function.name))
        loadedState.imageToolModelNames = [:]
        if names.contains("analyze_images"), let model = preferences.images.visionID {
            loadedState.imageToolModelNames["analyze_images"] = model
        }
        if names.contains("generate_image"), let model = preferences.images.generationID {
            loadedState.imageToolModelNames["generate_image"] = model
        }
        if names.contains("edit_image"), let model = preferences.images.generationID {
            loadedState.imageToolModelNames["edit_image"] = model
        }
        state = .loaded(loadedState)
    }

    func appendImageTools(
        from loadedState: LoadedState,
        messages: [ChatMessage]?,
        to tools: inout [any ChatToolProtocol]
    ) {
        guard let principal = loadedState.selectedModel,
              principal.capabilities.contains(.functionCalling),
              let scope = loadedState.modelCatalogScope, !scope.isEmpty,
              scope == preferences.identity.scope else { return }
        let imageTools = preferences.media.imageTools(chatID: loadedState.chatID)
        let attachments = messages.map { $0.flatMap(\.attachments) }
            ?? (loadedState.messages.flatMap(\.attachments) + loadedState.pendingAttachments)
        var inventoryChecks: [@MainActor @Sendable () -> Bool] = []
        if !principal.supportsNativeVision,
           attachments.contains(where: { $0.type == .image }),
           let specialist = loadedState.availableModels.first(where: {
               $0.id == preferences.images.visionID && $0.isVisionSpecialist
           }) {
            let isAvailable = imageToolAvailability(
                model: specialist, principal: principal, state: loadedState, vision: true
            )
            tools.append(imageTools.analysis(
                model: specialist, inputs: attachments, chatID: loadedState.chatID,
                preparation: prepareImageAttachmentUseCase, isAvailable: isAvailable
            ))
            inventoryChecks.append(isAvailable)
        }
        if !principal.supportsNativeImageGeneration,
           let specialist = loadedState.availableModels.first(where: {
               $0.id == preferences.images.generationID && $0.isImageGenerationSpecialist
           }) {
            let executor = generationTool(
                specialist: specialist, principal: principal, state: loadedState,
                messages: messages ?? loadedState.messages, imageTools: imageTools
            )
            tools.append(executor)
            if specialist.mode == .imageGeneration, specialist.supportsNativeVision,
               attachments.contains(where: { $0.type == .image }) {
                let editing = editingTool(
                    specialist: specialist, principal: principal, state: loadedState,
                    attachments: attachments, executor: executor
                )
                tools.append(editing)
                inventoryChecks.append { editing.isAvailableForAdvertisement }
            }
        }
        if !inventoryChecks.isEmpty {
            let checks = inventoryChecks
            tools.append(ListImageAttachmentsTool(attachments: attachments, isAvailable: {
                checks.contains { $0() }
            }))
        }
    }

    private func editingTool(
        specialist: LLMModel,
        principal: LLMModel,
        state: LoadedState,
        attachments: [ChatMessage.Attachment],
        executor: GenerateImageTool
    ) -> EditImageTool {
        let generationAvailable = imageToolAvailability(
            model: specialist, principal: principal, state: state, vision: false
        )
        return EditImageTool(
            attachments: attachments, conversationId: state.conversation?.id ?? state.pendingSessionId,
            executor: executor,
            isAvailable: { [weak self, builtIns = preferences.builtIns] in
                guard generationAvailable(), builtIns.isEnabled(.editImage),
                      let self else { return false }
                guard case .loaded(let current) = self.state else { return true }
                guard let model = current.availableModels.first(where: { $0.id == specialist.id }) else { return false }
                return model.mode == .imageGeneration && model.supportsNativeVision
            }
        )
    }

    private func generationTool(
        specialist: LLMModel,
        principal: LLMModel,
        state: LoadedState,
        messages: [ChatMessage],
        imageTools: ChatImageTools
    ) -> GenerateImageTool {
        let isAvailable = imageToolAvailability(model: specialist, principal: principal, state: state, vision: false)
        let builtIns = preferences.builtIns
        let generation = imageToolGenerationUseCase ?? imageTools.generation(specialist) { [weak self] hasImages in
            guard isAvailable() else { return false }
            guard hasImages else { return builtIns.isEnabled(.generateImage) }
            guard builtIns.isEnabled(.editImage),
                  let self, case .loaded(let current) = self.state,
                  let model = current.availableModels.first(where: { $0.id == specialist.id }) else { return false }
            return model.mode == .imageGeneration && model.supportsNativeVision
        }
        let user = messages.last { $0.role == .user }
        return GenerateImageTool(
            modelId: specialist.id,
            generateImageUseCase: generation,
            hasAttemptedGeneration: ImageOperationAttempt(messages: messages).wasAttempted,
            onAttempt: imageGenerationAttemptCallback(
                userId: user?.id, conversationId: state.conversation?.id ?? state.pendingSessionId,
                isAvailable: isAvailable
            ),
            isAvailable: isAvailable
        )
    }

    private func imageGenerationAttemptCallback(
        userId: UUID?,
        conversationId: UUID,
        isAvailable: @escaping @MainActor @Sendable () -> Bool
    ) -> @MainActor @Sendable (ChatMessage.ImageOperation) async throws -> Void {
        { [weak self] operation in
            try Task.checkCancellation()
            guard let self, let userId, isAvailable(),
                  case .loaded(var current) = self.state,
                  (current.conversation?.id ?? current.pendingSessionId) == conversationId,
                  let index = current.messages.lastIndex(where: { $0.role == .user }),
                  current.messages[index].id == userId,
                   !ImageOperationAttempt(messages: current.messages).wasAttempted else { throw CancellationError() }
            current.messages[index].imageGenerationAttempted = true
            current.messages[index].imageOperationAttempted = operation
            self.state = .loaded(current)
            await self.persistConversation()
            try Task.checkCancellation()
            let tool: BuiltInTool = operation == .editing ? .editImage : .generateImage
            guard isAvailable(), self.preferences.builtIns.isEnabled(tool), case .loaded(let latest) = self.state,
                  (latest.conversation?.id ?? latest.pendingSessionId) == conversationId,
                  let user = latest.messages.last(where: { $0.role == .user }),
                   user.id == userId, user.imageGenerationAttempted == true,
                   user.imageOperationAttempted == operation else { throw CancellationError() }
        }
    }

    private func imageToolAvailability(
        model: LLMModel,
        principal: LLMModel,
        state snapshot: LoadedState,
        vision: Bool
    ) -> @MainActor @Sendable () -> Bool {
        let scope = snapshot.modelCatalogScope
        let conversationId = snapshot.conversation?.id ?? snapshot.pendingSessionId
        return { [weak self, preferences] in
            guard scope == preferences.identity.scope else { return false }
            let selectedId = vision
                ? preferences.images.visionID
                : preferences.images.generationID
            guard selectedId == model.id else { return false }
            // Definitions are also estimated while the initial loaded state is being constructed.
            guard let self else { return false }
            guard case .loaded(let current) = self.state else { return true }
            guard self.allowsServerTools(in: current), current.modelCatalogScope == scope,
                  (current.conversation?.id ?? current.pendingSessionId) == conversationId,
                  current.selectedModel?.id == principal.id,
                  current.selectedModel?.capabilities.contains(.functionCalling) == true,
                  let available = current.availableModels.first(where: { $0.id == model.id }) else { return false }
            return vision
                ? available.isVisionSpecialist && current.selectedModel?.supportsNativeVision == false
                    && preferences.builtIns.isEnabled(.analyzeImages)
                : available.isImageGenerationSpecialist && current.selectedModel?.supportsNativeImageGeneration == false
        }
    }
}
