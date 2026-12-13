//
//  ChatViewModel+Networking.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 04/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel.LoadedState {
    var chatID: UUID { conversation?.id ?? pendingSessionId }
}

extension ChatViewModel {
    func makeChatAPIClient(chatID: UUID, streamTimeoutInterval: TimeInterval = 60) -> APIClient {
        APIClient(
            serverBaseURL: settingsManager.getServerBaseURL(),
            apiKey: settingsManager.getAPIKey(),
            customHeaders: settingsManager.getCustomHeaders(),
            chatIDHeaderName: settingsManager.getChatIDHeaderName(),
            chatID: chatID,
            streamTimeoutInterval: streamTimeoutInterval
        )
    }

    func makeChatRepository(chatID: UUID, generatesImages: Bool = false) -> ChatRepository {
        ChatRepository(
            apiClient: makeChatAPIClient(chatID: chatID, streamTimeoutInterval: generatesImages ? 600 : 60),
            attachmentRepository: attachmentRepository,
            responseModalities: generatesImages ? ["image", "text"] : nil,
            enabledSkillIds: settingsManager.getEnabledSkillIds(),
            requestTimeoutInterval: generatesImages ? 600 : 60
        )
    }

    func makeImageGenerationUseCase(chatID: UUID) -> any GenerateImageUseCaseProtocol {
        generateImageUseCase ?? GenerateImageUseCase(
            repository: ImageGenerationRepository(apiClient: makeChatAPIClient(chatID: chatID)),
            attachmentRepository: attachmentRepository
        )
    }

    func makeChatRepository(
        for context: SendMessageContext, summary: Bool = false
    ) throws -> any ChatRepositoryProtocol {
        let model = context.selectedModel
        guard model.id == context.modelId else { throw CancellationError() }
        guard model.isOnDevice else {
            guard !LLMModel.isDeviceID(model.id) else { throw CancellationError() }
            return makeChatRepository(
                chatID: context.chatID, generatesImages: !summary && model.supportsNativeImageGeneration
            )
        }
        guard let limit = model.maxInputTokens else { throw CancellationError() }
        let window = min(context.contextWindowTokens ?? limit, limit)
        if model.id == LLMModel.appleDeviceID {
            return AppleChatRepository(contextWindow: window)
        }
        guard let directory = deviceModels.directory(for: model.id) else {
            throw DeviceChatError.unavailable
        }
        return MLXChatRepository(directory: directory, contextWindow: window)
    }

    func makeCompactionUseCase(for context: SendMessageContext) throws -> any CompactConversationUseCaseProtocol {
        try compactConversationUseCase ?? CompactConversationUseCase(
            repository: makeChatRepository(for: context, summary: true), attachmentRepository: attachmentRepository
        )
    }
}

private enum DeviceChatError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        String(localized: "The on-device model is unavailable. Check its installation in Models.")
    }
}
