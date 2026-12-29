//
//  ManageBuiltInToolsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol ManageBuiltInToolsUseCaseProtocol: Sendable {
    func isEnabled(_ tool: BuiltInTool) -> Bool
    func setEnabled(_ enabled: Bool, for tool: BuiltInTool)
    func changes() -> any AsyncSequence<Void, Never>
}

struct ManageBuiltInToolsUseCase: ManageBuiltInToolsUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    func isEnabled(_ tool: BuiltInTool) -> Bool { settings.getIsBuiltInToolEnabled(tool) }

    func setEnabled(_ enabled: Bool, for tool: BuiltInTool) {
        settings.setIsBuiltInToolEnabled(enabled, for: tool)
    }

    func changes() -> any AsyncSequence<Void, Never> {
        NotificationCenter.default.notifications(named: .builtInToolSettingsDidChange).map { _ in () }
    }
}
