//
//  HelpViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation

@Observable
@MainActor
final class HelpViewModel {
    var didResetTips = false
    private(set) var isResettingTips = false
    private let resetFeatureTipsUseCase: ResetFeatureTipsUseCaseProtocol

    init(resetFeatureTipsUseCase: ResetFeatureTipsUseCaseProtocol = ResetFeatureTipsUseCase()) {
        self.resetFeatureTipsUseCase = resetFeatureTipsUseCase
    }

    func resetTips() async {
        guard !isResettingTips else { return }
        isResettingTips = true
        defer { isResettingTips = false }
        await resetFeatureTipsUseCase.execute()
        didResetTips = true
    }
}
