//
//  LoadServerSettingsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

struct EditableServerSettings {
    let serverURL: String
    let apiKey: String
    let customHeaders: [ServerHTTPHeader]
    let chatIDHeaderName: String?
}

@MainActor
protocol LoadServerSettingsUseCaseProtocol {
    func integrationServer(scope: String) -> IntegrationServer
    func load() -> EditableServerSettings
    func hasChanges(_ draft: EditableServerSettings) -> Bool
}

struct LoadServerSettingsUseCase: LoadServerSettingsUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    func integrationServer(scope: String) -> IntegrationServer {
        guard !scope.isEmpty else { return .storageUnavailable }
        return settings.hasValidServerConfiguration() ? .configured : .unconfigured
    }

    func load() -> EditableServerSettings {
        var url = settings.getServerBaseURL()
#if DEBUG
        if url.isEmpty { url = Constants.URLs.serverUrl }
#endif
        return EditableServerSettings(
            serverURL: url, apiKey: settings.getAPIKey(), customHeaders: settings.getCustomHeaders(),
            chatIDHeaderName: settings.getChatIDHeaderName()
        )
    }

    func hasChanges(_ draft: EditableServerSettings) -> Bool {
        draft.serverURL != settings.getServerBaseURL()
            || draft.apiKey != settings.getAPIKey()
            || !ServerHTTPHeader.hasSameValues(draft.customHeaders, settings.getCustomHeaders())
            || draft.chatIDHeaderName?.lowercased() != settings.getChatIDHeaderName()?.lowercased()
    }
}
