//
//  TriggerHapticFeedbackUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol TriggerHapticFeedbackUseCaseProtocol: Sendable {
    func lightImpact()
}

struct TriggerHapticFeedbackUseCase: TriggerHapticFeedbackUseCaseProtocol {
    private let makeManager: @MainActor () -> any HapticManagerProtocol

    // Create feedback generators only when a transcription is applied.
    init(makeManager: @escaping @MainActor () -> any HapticManagerProtocol = { HapticManager() }) {
        self.makeManager = makeManager
    }

    func lightImpact() {
        makeManager().lightImpact()
    }
}
