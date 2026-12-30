//
//  GetServerIdentityUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

enum ServerConsentPurpose {
    case tools
    case voice
}

@MainActor
protocol GetServerIdentityUseCaseProtocol: Sendable {
    var scope: String { get }
    func origin(for purpose: ServerConsentPurpose, scope: String) -> String?
}

struct GetServerIdentityUseCase: GetServerIdentityUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    var scope: String { settings.getMCPAuthorizationScope() }

    func origin(for purpose: ServerConsentPurpose, scope: String) -> String? {
        guard !scope.isEmpty, scope == self.scope else { return nil }
        let rawURL = settings.getServerBaseURL()
        let value = purpose == .tools ? rawURL.trimmingCharacters(in: .whitespacesAndNewlines) : rawURL
        guard let url = URLComponents(string: value),
              let scheme = url.scheme, ["http", "https"].contains(scheme.lowercased()),
              let host = url.host, !host.isEmpty else { return nil }
        // Existing voice consent preserves the original scheme spelling.
        let displayScheme = purpose == .tools ? scheme.lowercased() : scheme
        return "\(displayScheme)://\(host)" + (url.port.map { ":\($0)" } ?? "")
    }
}
