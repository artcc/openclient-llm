//
//  ModelPreferenceUseCases.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
struct ModelPreferenceUseCases {
    let catalog: ManageModelCatalogUseCaseProtocol
    let images: ManageImageModelsUseCaseProtocol
    let audio: ManageAudioModelsUseCaseProtocol
    let chat: GetChatPreferencesUseCaseProtocol
    let saveSelection: SaveSelectedModelUseCaseProtocol

    static func make(settings: SettingsManagerProtocol = SettingsManager()) -> Self {
        Self(
            catalog: ManageModelCatalogUseCase(settings: settings),
            images: ManageImageModelsUseCase(settings: settings),
            audio: ManageAudioModelsUseCase(settings: settings),
            chat: GetChatPreferencesUseCase(settingsManager: settings),
            saveSelection: SaveSelectedModelUseCase(settingsManager: settings)
        )
    }
}
