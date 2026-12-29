//
//  SettingsPreferenceUseCases.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
struct SettingsPreferenceUseCases {
    let permissions: ManageMCPPermissionsUseCaseProtocol
    let discovery: ManageMCPDiscoveryUseCaseProtocol
    let search: ManageSearchToolsUseCaseProtocol
    let memoryTip: ManageMemoryTipUseCaseProtocol
    let display: ManageDisplayPreferencesUseCaseProtocol
    let appearance: ManageAppearanceUseCaseProtocol
    let model: ManageModelConfigurationUseCaseProtocol
    let cloud: ManageCloudSyncSettingsUseCaseProtocol
    let server: LoadServerSettingsUseCaseProtocol

    static func make(settings: SettingsManagerProtocol = SettingsManager()) -> Self {
        let discovery = ManageMCPDiscoveryUseCase(settings: settings)
        return Self(
            permissions: ManageMCPPermissionsUseCase(settings: settings, discovery: discovery),
            discovery: discovery,
            search: ManageSearchToolsUseCase(settings: settings),
            memoryTip: ManageMemoryTipUseCase(settings: settings),
            display: ManageDisplayPreferencesUseCase(settings: settings),
            appearance: ManageAppearanceUseCase(settings: settings),
            model: ManageModelConfigurationUseCase(settings: settings),
            cloud: ManageCloudSyncSettingsUseCase(settings: settings),
            server: LoadServerSettingsUseCase(settings: settings)
        )
    }
}
