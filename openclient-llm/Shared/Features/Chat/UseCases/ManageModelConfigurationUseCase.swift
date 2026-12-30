//
//  ManageModelConfigurationUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol ManageModelConfigurationUseCaseProtocol {
    var configuration: ChatModelConfiguration { get }
    func save(_ configuration: ChatModelConfiguration) -> ChatModelConfiguration
    func changes() -> any AsyncSequence<Void, Never>
}

struct ManageModelConfigurationUseCase: ManageModelConfigurationUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    var configuration: ChatModelConfiguration { settings.getGlobalChatModelConfiguration() }

    func save(_ configuration: ChatModelConfiguration) -> ChatModelConfiguration {
        settings.setGlobalChatModelConfiguration(configuration)
        return self.configuration
    }

    func changes() -> any AsyncSequence<Void, Never> {
        NotificationCenter.default.notifications(named: .chatModelConfigurationDidChange).map { _ in () }
    }
}
