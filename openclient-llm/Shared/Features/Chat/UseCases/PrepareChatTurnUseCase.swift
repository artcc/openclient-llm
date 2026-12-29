//
//  PrepareChatTurnUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

struct ChatTurnRoute {
    let chatID: UUID
    let modelId: String
    let selectedModel: LLMModel
    let contextWindowTokens: Int?
}

@MainActor
protocol PrepareChatTurnUseCaseProtocol {
    func stream(
        _ route: ChatTurnRoute, devices: ManageDeviceModelsUseCaseProtocol
    ) throws -> any StreamMessageUseCaseProtocol
    func agent(
        _ route: ChatTurnRoute, devices: ManageDeviceModelsUseCaseProtocol
    ) throws -> any AgentStreamUseCaseProtocol
    func compact(
        _ route: ChatTurnRoute, devices: ManageDeviceModelsUseCaseProtocol
    ) throws -> any CompactConversationUseCaseProtocol
    func compactSkillHistory(chatID: UUID) -> any CompactConversationUseCaseProtocol
}

struct PrepareChatTurnUseCase: PrepareChatTurnUseCaseProtocol {
    private let settings: SettingsManagerProtocol
    private let attachments: AttachmentRepositoryProtocol

    init(settings: SettingsManagerProtocol, attachments: AttachmentRepositoryProtocol) {
        self.settings = settings
        self.attachments = attachments
    }

    func stream(
        _ route: ChatTurnRoute, devices: ManageDeviceModelsUseCaseProtocol
    ) throws -> any StreamMessageUseCaseProtocol {
        try StreamMessageUseCase(repository: repository(for: route, devices: devices))
    }

    func agent(
        _ route: ChatTurnRoute, devices: ManageDeviceModelsUseCaseProtocol
    ) throws -> any AgentStreamUseCaseProtocol {
        try AgentStreamUseCase(repository: repository(for: route, devices: devices))
    }

    func compact(
        _ route: ChatTurnRoute, devices: ManageDeviceModelsUseCaseProtocol
    ) throws -> any CompactConversationUseCaseProtocol {
        try CompactConversationUseCase(
            repository: repository(for: route, devices: devices, summary: true), attachmentRepository: attachments
        )
    }

    func compactSkillHistory(chatID: UUID) -> any CompactConversationUseCaseProtocol {
        CompactConversationUseCase(
            repository: settings.chatRepository(id: chatID, attachments: attachments),
            attachmentRepository: attachments
        )
    }

    func repository(
        for context: ChatTurnRoute, devices: ManageDeviceModelsUseCaseProtocol, summary: Bool = false
    ) throws -> any ChatRepositoryProtocol {
        let model = context.selectedModel
        guard model.id == context.modelId else { throw CancellationError() }
        guard model.isOnDevice else {
            guard !LLMModel.isDeviceID(model.id) else { throw CancellationError() }
            return settings.chatRepository(
                id: context.chatID, attachments: attachments, images: !summary && model.supportsNativeImageGeneration
            )
        }
        guard let limit = model.maxInputTokens else { throw CancellationError() }
        let window = min(context.contextWindowTokens ?? limit, limit)
        if model.id == LLMModel.appleDeviceID {
            return AppleChatRepository(contextWindow: window)
        }
        guard let directory = devices.directory(for: model.id) else {
            throw DeviceChatError.unavailable
        }
        return MLXChatRepository(directory: directory, contextWindow: window)
    }
}

private enum DeviceChatError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        String(localized: "The on-device model is unavailable. Check its installation in Models.")
    }
}
