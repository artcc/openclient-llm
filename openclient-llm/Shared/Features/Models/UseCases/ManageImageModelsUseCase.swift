//
//  ManageImageModelsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageImageModelsUseCaseProtocol: Sendable {
    var visionID: String? { get }
    var generationID: String? { get }
    func selectVision(_ id: String?)
    func selectGeneration(_ id: String?)
}

struct ManageImageModelsUseCase: ManageImageModelsUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    var visionID: String? { settings.getSelectedVisionModelId() }
    var generationID: String? { settings.getSelectedImageGenerationModelId() }
    func selectVision(_ id: String?) { settings.setSelectedVisionModelId(id) }
    func selectGeneration(_ id: String?) { settings.setSelectedImageGenerationModelId(id) }
}
