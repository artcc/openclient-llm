//
//  ResetFeatureTipsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ResetFeatureTipsUseCaseProtocol {
    func execute() async
}

struct ResetFeatureTipsUseCase: ResetFeatureTipsUseCaseProtocol {
    func execute() async {
        await AppTips.resetEligibility()
    }
}
