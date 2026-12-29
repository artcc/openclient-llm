//
//  ChatPreferenceUseCases.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
struct ChatPreferenceUseCases {
    let resetEvents: ObserveAppDataResetUseCaseProtocol
    let turns: PrepareChatTurnUseCaseProtocol
    let media: PrepareChatMediaUseCaseProtocol
    let mcpTools: PrepareMCPToolsUseCaseProtocol
    let permissions: ManageMCPPermissionsUseCaseProtocol
    let discovery: ManageMCPDiscoveryUseCaseProtocol
    let search: ManageSearchToolsUseCaseProtocol
    let identity: GetServerIdentityUseCaseProtocol
    let images: ManageImageModelsUseCaseProtocol
    let builtIns: ManageBuiltInToolsUseCaseProtocol
    let configuration: ManageModelConfigurationUseCaseProtocol
    let appearance: ManageAppearanceUseCaseProtocol

    static func make(
        settings: SettingsManagerProtocol = SettingsManager(),
        attachments: AttachmentRepositoryProtocol = AttachmentRepository(),
        imageToolChat: ChatRepositoryProtocol? = nil,
        resetEvents: ObserveAppDataResetUseCaseProtocol = AppDataResetEventsUseCase()
    ) -> Self {
        let discovery = ManageMCPDiscoveryUseCase(settings: settings)
        return Self(
            resetEvents: resetEvents,
            turns: PrepareChatTurnUseCase(settings: settings, attachments: attachments),
            media: PrepareChatMediaUseCase(settings: settings, attachments: attachments, imageToolChat: imageToolChat),
            mcpTools: PrepareMCPToolsUseCase(settings: settings),
            permissions: ManageMCPPermissionsUseCase(settings: settings, discovery: discovery),
            discovery: discovery,
            search: ManageSearchToolsUseCase(settings: settings),
            identity: GetServerIdentityUseCase(settings: settings),
            images: ManageImageModelsUseCase(settings: settings),
            builtIns: ManageBuiltInToolsUseCase(settings: settings),
            configuration: ManageModelConfigurationUseCase(settings: settings),
            appearance: ManageAppearanceUseCase(settings: settings)
        )
    }
}
