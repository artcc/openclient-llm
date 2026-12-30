//
//  PrepareChatMediaUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol PrepareChatMediaUseCaseProtocol {
    func imageData(_ attachment: ChatMessage.Attachment) throws -> Data
    func documents(messages: [ChatMessage], compactedCount: Int, model: LLMModel) async throws -> DeviceDocumentContext
    func speech(chatID: UUID) -> any SynthesizeSpeechUseCaseProtocol
    func transcription(modelID: String, chatID: UUID) -> any TranscribeAudioUseCaseProtocol
    func generateImage(chatID: UUID) -> any GenerateImageUseCaseProtocol
    func imageTools(chatID: UUID) -> ChatImageTools
}

struct PrepareChatMediaUseCase: PrepareChatMediaUseCaseProtocol {
    let settings: SettingsManagerProtocol
    let attachments: AttachmentRepositoryProtocol
    let imageToolChat: ChatRepositoryProtocol?

    func imageData(_ attachment: ChatMessage.Attachment) throws -> Data {
        try attachment.transientData ?? attachments.load(attachment: attachment)
    }

    func documents(
        messages: [ChatMessage], compactedCount: Int, model: LLMModel
    ) async throws -> DeviceDocumentContext {
        try await DeviceDocumentContext.prepare(
            messages: messages, compactedCount: compactedCount, model: model, repository: attachments
        )
    }

    func speech(chatID: UUID) -> any SynthesizeSpeechUseCaseProtocol {
        SynthesizeSpeechUseCase(repository: TextToSpeechRepository(apiClient: settings.chatClient(id: chatID)))
    }

    func transcription(modelID: String, chatID: UUID) -> any TranscribeAudioUseCaseProtocol {
        if modelID == LLMModel.appleSpeechRecognition.id { return TranscribeAudioUseCase() }
        return TranscribeAudioUseCase(repository: AudioTranscriptionRepository(
            apiClient: settings.chatClient(id: chatID)
        ))
    }

    func generateImage(chatID: UUID) -> any GenerateImageUseCaseProtocol {
        GenerateImageUseCase(
            repository: ImageGenerationRepository(apiClient: settings.chatClient(id: chatID)),
            attachmentRepository: attachments
        )
    }

    func imageTools(chatID: UUID) -> ChatImageTools {
        ChatImageTools(
            client: settings.chatClient(id: chatID), attachments: attachments, chat: imageToolChat,
            makeImageChat: {
                imageToolChat ?? settings.chatRepository(id: chatID, attachments: attachments, images: true)
            }
        )
    }
}

struct ChatImageTools {
    private let client: APIClient
    private let attachments: AttachmentRepositoryProtocol
    private let chat: ChatRepositoryProtocol
    private let makeImageChat: () -> any ChatRepositoryProtocol

    fileprivate init(
        client: APIClient, attachments: AttachmentRepositoryProtocol, chat: ChatRepositoryProtocol?,
        makeImageChat: @escaping () -> any ChatRepositoryProtocol
    ) {
        self.client = client
        self.attachments = attachments
        self.chat = chat ?? ChatRepository(apiClient: client, attachmentRepository: attachments)
        self.makeImageChat = makeImageChat
    }

    func analysis(
        model: LLMModel, inputs: [ChatMessage.Attachment], chatID: UUID,
        preparation: PrepareImageAttachmentUseCaseProtocol, isAvailable: @escaping @MainActor @Sendable () -> Bool
    ) -> AnalyzeImagesTool {
        AnalyzeImagesTool(
            modelId: model.id, attachments: inputs, conversationId: chatID,
            chatRepository: chat, attachmentRepository: attachments, prepareImageAttachmentUseCase: preparation,
            maxOutputTokens: model.maxOutputTokens, maxInputTokens: model.maxInputTokens, isAvailable: isAvailable
        )
    }

    func generation(
        _ model: LLMModel, isAvailable: @escaping @MainActor @Sendable (Bool) -> Bool
    ) -> any GenerateImageUseCaseProtocol {
        if model.mode == .imageGeneration {
            return GenerateImageUseCase(
                repository: ImageGenerationRepository(apiClient: client), attachmentRepository: attachments,
                isRequestAvailable: isAvailable
            )
        }
        return GenerateChatImageUseCase(repository: makeImageChat())
    }
}
