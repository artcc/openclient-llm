//
//  MockTriggerHapticFeedbackUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
@testable import openclient_llm

@MainActor
final class MockTriggerHapticFeedbackUseCase: TriggerHapticFeedbackUseCaseProtocol {
    // MARK: - Properties

    var lightImpactCalled = false

    // MARK: - TriggerHapticFeedbackUseCaseProtocol

    func lightImpact() {
        lightImpactCalled = true
    }
}
