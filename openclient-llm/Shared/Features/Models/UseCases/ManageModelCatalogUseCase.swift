//
//  ManageModelCatalogUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import Foundation

@MainActor
protocol ManageModelCatalogUseCaseProtocol {
    var serverURL: String { get }
    var authorizationScope: String { get }
    var isConfigured: Bool { get }
    var selectionChanges: AnyPublisher<Void, Never> { get }
    var serverChanges: AnyPublisher<Void, Never> { get }
    var resets: AnyPublisher<Void, Never> { get }
    func setCapabilities(_ capabilities: [LLMModel.Capability]?, for modelID: String, server: String)
}

struct ManageModelCatalogUseCase: ManageModelCatalogUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    var serverURL: String { settings.getServerBaseURL() }
    var authorizationScope: String { settings.getMCPAuthorizationScope() }
    var isConfigured: Bool { settings.hasValidServerConfiguration() }
    var selectionChanges: AnyPublisher<Void, Never> {
        events(.selectedModelDidChange).merge(with: events(.builtInToolSettingsDidChange)).eraseToAnyPublisher()
    }
    var serverChanges: AnyPublisher<Void, Never> { events(.serverConfigurationDidChange) }
    var resets: AnyPublisher<Void, Never> { events(.appDataDidReset) }

    func setCapabilities(_ capabilities: [LLMModel.Capability]?, for modelID: String, server: String) {
        settings.setModelCapabilityOverride(capabilities, for: modelID, serverBaseURL: server)
    }

    private func events(_ name: Notification.Name) -> AnyPublisher<Void, Never> {
        NotificationCenter.default.publisher(for: name).map { _ in () }.eraseToAnyPublisher()
    }
}
