//
//  ManageCloudSyncSettingsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol ManageCloudSyncSettingsUseCaseProtocol {
    var isEnabled: Bool { get }
    var lastSuccessfulSync: Date? { get }
    func setEnabled(_ enabled: Bool)
}

struct ManageCloudSyncSettingsUseCase: ManageCloudSyncSettingsUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    var isEnabled: Bool { settings.getIsCloudSyncEnabled() }
    var lastSuccessfulSync: Date? { settings.getLastSuccessfulCloudSyncDate() }

    func setEnabled(_ enabled: Bool) { settings.setIsCloudSyncEnabled(enabled) }
}
