//
//  ManageDisplayPreferencesUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageDisplayPreferencesUseCaseProtocol {
    var showTokenUsage: Bool { get }
    var isPrivacyScreenEnabled: Bool { get }
    func setShowTokenUsage(_ show: Bool)
    func setPrivacyScreenEnabled(_ enabled: Bool)
}

struct ManageDisplayPreferencesUseCase: ManageDisplayPreferencesUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    var showTokenUsage: Bool { settings.getShowTokenUsage() }
    var isPrivacyScreenEnabled: Bool { settings.getIsPrivacyScreenEnabled() }

    func setShowTokenUsage(_ show: Bool) { settings.setShowTokenUsage(show) }
    func setPrivacyScreenEnabled(_ enabled: Bool) { settings.setIsPrivacyScreenEnabled(enabled) }
}
