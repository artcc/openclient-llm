//
//  ManageMemoryTipUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageMemoryTipUseCaseProtocol {
    var isEligible: Bool { get }
    func recordConversationCount(_ count: Int)
}

struct ManageMemoryTipUseCase: ManageMemoryTipUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    var isEligible: Bool { settings.getHasEnoughConversationsForMemoryTip() }

    func recordConversationCount(_ count: Int) {
        if count >= 3 {
            settings.setHasEnoughConversationsForMemoryTip(true)
        }
    }
}
