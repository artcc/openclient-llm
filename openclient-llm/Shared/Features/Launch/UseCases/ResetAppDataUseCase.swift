//
//  ResetAppDataUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

protocol ResetAppDataUseCaseProtocol: Sendable {
    func execute() async throws
}

struct ResetAppDataUseCase: ResetAppDataUseCaseProtocol {
    // MARK: - Properties

    private let settingsManager: SettingsManagerProtocol
    private let conversationRepository: ConversationRepositoryProtocol
    private let index: ConversationIndexCleaning
    private let userProfileManager: UserProfileManagerProtocol
    private let memoryManager: MemoryManagerProtocol
    private let promptTemplateRepository: PromptTemplateRepositoryProtocol
    private let deviceModels: DeviceModelResetting
    private let categoryOperationGate: CloudCategoryOperationGate
    private let mutationGate: CloudSynchronizationMutationGate

    // MARK: - Init

    @MainActor
    init(
        settingsManager: SettingsManagerProtocol = SettingsManager(),
        conversationRepository: ConversationRepositoryProtocol = ConversationRepository(),
        index: ConversationIndexCleaning = SpotlightManager(),
        userProfileManager: UserProfileManagerProtocol = UserProfileManager(),
        memoryManager: MemoryManagerProtocol = MemoryManager(),
        promptTemplateRepository: PromptTemplateRepositoryProtocol = PromptTemplateRepository(),
        deviceModels: DeviceModelResetting = DeviceModelManager.shared,
        categoryOperationGate: CloudCategoryOperationGate = .shared,
        mutationGate: CloudSynchronizationMutationGate = .shared
    ) {
        self.settingsManager = settingsManager
        self.conversationRepository = conversationRepository
        self.index = index
        self.userProfileManager = userProfileManager
        self.memoryManager = memoryManager
        self.promptTemplateRepository = promptTemplateRepository
        self.deviceModels = deviceModels
        self.categoryOperationGate = categoryOperationGate
        self.mutationGate = mutationGate
    }

    // MARK: - Execute

    func execute() async throws {
        try await mutationGate.perform {
            try await self.categoryOperationGate.fence {
                try await self.conversationRepository.validateLocalReset()
                try await self.userProfileManager.validateLocalReset()
                try await self.memoryManager.validateLocalReset()
                try await self.promptTemplateRepository.validateLocalReset()

                try await self.deviceModels.reset()
                try await self.conversationRepository.cancelSynchronizationAndDeleteAll()
                self.index.removeAll()
                try await self.userProfileManager.deleteLocalProfile()
                try await self.memoryManager.deleteLocalData()
                try await self.promptTemplateRepository.deleteAllLocal()
                await self.settingsManager.deleteAll()
            }
        }
    }
}
