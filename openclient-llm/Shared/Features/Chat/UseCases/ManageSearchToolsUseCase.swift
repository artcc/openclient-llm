//
//  ManageSearchToolsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol ManageSearchToolsUseCaseProtocol {
    var name: String { get }
    var maxResults: Int { get }
    var tools: [SearchToolItem] { get }
    func select(_ name: String)
    func setMaxResults(_ count: Int)
    func save(_ tools: [SearchToolItem], current: String) -> String
    func search(for chatID: UUID) -> any WebSearchUseCaseProtocol
}

struct ManageSearchToolsUseCase: ManageSearchToolsUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol) {
        self.settings = settings
    }

    var name: String { settings.getWebSearchToolName() }
    var maxResults: Int { settings.getWebSearchMaxResults() }
    var tools: [SearchToolItem] { settings.getAvailableSearchTools() }

    func select(_ name: String) { settings.setWebSearchToolName(name) }
    func setMaxResults(_ count: Int) { settings.setWebSearchMaxResults(count) }

    func save(_ tools: [SearchToolItem], current: String) -> String {
        settings.setAvailableSearchTools(tools)
        guard let first = tools.first, !tools.contains(where: { $0.searchToolName == current }) else {
            return current
        }
        select(first.searchToolName)
        return first.searchToolName
    }

    func search(for chatID: UUID) -> any WebSearchUseCaseProtocol {
        WebSearchUseCase(apiClient: settings.chatClient(id: chatID), settingsManager: settings)
    }
}
