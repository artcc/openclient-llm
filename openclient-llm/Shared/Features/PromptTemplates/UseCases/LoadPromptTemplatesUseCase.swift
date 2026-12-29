//
//  LoadPromptTemplatesUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 04/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

protocol LoadPromptTemplatesUseCaseProtocol: Sendable {
    func execute() async throws -> [PromptTemplate]
    func externalChanges() -> any AsyncSequence<Void, Never>
}

struct LoadPromptTemplatesUseCase: LoadPromptTemplatesUseCaseProtocol {
    // MARK: - Properties

    private let repository: PromptTemplateRepositoryProtocol
    private let center: NotificationCenter

    // MARK: - Init

    init(
        repository: PromptTemplateRepositoryProtocol = PromptTemplateRepository(),
        center: NotificationCenter = .default
    ) {
        self.repository = repository
        self.center = center
    }

    // MARK: - Execute

    func execute() async throws -> [PromptTemplate] {
        try await repository.loadAll()
    }

    func externalChanges() -> any AsyncSequence<Void, Never> {
        center.notifications(named: .promptTemplatesDidChangeExternally).map { _ in () }
    }
}
