//
//  SkillCatalog.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import Foundation

@MainActor
@Observable
final class SkillCatalog {
    static let shared = SkillCatalog(useCase: ManageSkillsUseCase.live())

    private let useCase: ManageSkillsUseCaseProtocol

    init(useCase: ManageSkillsUseCaseProtocol = ManageSkillsUseCase()) {
        self.useCase = useCase
    }

    var items: [SkillInfo] { useCase.items }
    var isLoading: Bool { useCase.isLoading }
    var errorMessage: String? { useCase.errorMessage }
    var discoveryFailure: IntegrationDiscoveryFailure? { useCase.discoveryFailure }
    var scope: String { useCase.scope }
    var enabled: [SkillInfo] { useCase.enabled }
    var hasPermissions: Bool { useCase.hasPermissions }
    var isCurrent: Bool { useCase.isCurrent }
    var discovery: Task<Void, Never>? { useCase.discovery }
    var changes: AnyPublisher<Void, Never> { useCase.changes }

    func isEnabled(_ skill: SkillInfo) -> Bool { useCase.isEnabled(skill) }
    func setEnabled(_ enabled: Bool, for skills: [SkillInfo]) { useCase.setEnabled(enabled, for: skills) }
    func loadIfNeeded() { useCase.loadIfNeeded() }
    func refresh(requester: UUID? = nil) { useCase.refresh(requester: requester) }
    func withdraw(_ requester: UUID) { useCase.withdraw(requester) }

    func preview(_ skill: SkillInfo, isAuthorized: () -> Bool = { true }) async throws -> String {
        try await useCase.preview(skill, isAuthorized: isAuthorized)
    }

    func resources(_ skill: SkillInfo, isAuthorized: () -> Bool = { true }) async throws -> [String] {
        try await useCase.resources(skill, isAuthorized: isAuthorized)
    }

    func makeRun(chatID: UUID, authorized: @escaping () -> Bool) -> SkillRun? {
        useCase.makeRun(chatID: chatID, authorized: authorized)
    }
}
