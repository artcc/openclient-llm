//
//  LoadRemoteConfigUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

struct RemoteSettings {
    let isTipJarEnabled: Bool
    let isFeedbackOptionVisible: Bool
    let showIconPacks: [String]?
}

@MainActor
protocol LoadRemoteConfigUseCaseProtocol {
    func load() async throws -> RemoteConfig
    func currentSettings(isTipJarAvailable: Bool) -> RemoteSettings
}

@MainActor
struct LoadRemoteConfigUseCase: LoadRemoteConfigUseCaseProtocol {
    private let manager: RemoteConfigManagerProtocol

    init(manager: RemoteConfigManagerProtocol = RemoteConfigManager.shared) {
        self.manager = manager
    }

    func load() async throws -> RemoteConfig {
        try await manager.loadConfig()
    }

    func currentSettings(isTipJarAvailable: Bool) -> RemoteSettings {
        let config = manager.currentConfig
        return RemoteSettings(
            isTipJarEnabled: isTipJarAvailable && (config?.isTipJarEnabled ?? true),
            isFeedbackOptionVisible: config?.isFeedbackOptionVisible ?? true,
            showIconPacks: config?.showIconPacks
        )
    }
}
