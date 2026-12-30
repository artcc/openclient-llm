//
//  ManageCloudSyncSettingsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import Foundation

@MainActor
protocol ObserveCloudSyncIntentUseCaseProtocol {
    var isEnabled: Bool { get }
    func observeIntentChanges(_ handler: @escaping @MainActor @Sendable () -> Void) -> AnyCancellable
}

@MainActor
protocol ManageCloudSyncSettingsUseCaseProtocol: ObserveCloudSyncIntentUseCaseProtocol {
    var lastSuccessfulSync: Date? { get }
    func setEnabled(_ enabled: Bool)
}

struct ManageCloudSyncSettingsUseCase: ManageCloudSyncSettingsUseCaseProtocol {
    private let settings: SettingsManagerProtocol
    private let center: NotificationCenter

    init(settings: SettingsManagerProtocol = SettingsManager(), center: NotificationCenter = .default) {
        self.settings = settings
        self.center = center
    }

    var isEnabled: Bool { settings.getIsCloudSyncEnabled() }
    var lastSuccessfulSync: Date? { settings.getLastSuccessfulCloudSyncDate() }

    func setEnabled(_ enabled: Bool) { settings.setIsCloudSyncEnabled(enabled) }

    func observeIntentChanges(_ handler: @escaping @MainActor @Sendable () -> Void) -> AnyCancellable {
        // Invalidate retries synchronously, including an off/on pair in the same main actor turn.
        let token = center.addObserver(forName: .cloudSyncIntentDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
        return AnyCancellable { [center] in center.removeObserver(token) }
    }
}
