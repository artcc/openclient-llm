//
//  FetchSkillsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated struct SkillDiscoveryResult: Sendable {
    let skills: [SkillInfo]
    let errorMessage: String?

    init(skills: [SkillInfo], errorMessage: String? = nil) {
        self.skills = skills
        self.errorMessage = errorMessage
    }
}

protocol FetchSkillsUseCaseProtocol: Sendable {
    func execute() async -> SkillDiscoveryResult
    func uploadSkill(displayTitle: String?, file: MultipartFileData) async throws -> SkillInfo
    func deleteSkill(skillId: String) async throws
}

struct FetchSkillsUseCase: FetchSkillsUseCaseProtocol {
    // MARK: - Properties

    private let repository: SkillsRepositoryProtocol?
    private let settingsManager: SettingsManagerProtocol

    // MARK: - Init

    init(
        repository: SkillsRepositoryProtocol? = nil,
        settingsManager: SettingsManagerProtocol = SettingsManager()
    ) {
        self.repository = repository
        self.settingsManager = settingsManager
    }

    // MARK: - Execute

    func execute() async -> SkillDiscoveryResult {
        let empty = SkillDiscoveryResult(skills: [])
        let serverBaseURL = settingsManager.getServerBaseURL()
        let apiKey = settingsManager.getAPIKey()
        let customHeaders = settingsManager.getCustomHeaders()
        guard !serverBaseURL.isEmpty else { return empty }
        let repository = repository ?? SkillsRepository(apiClient: APIClient(
            serverBaseURL: serverBaseURL,
            apiKey: apiKey,
            customHeaders: customHeaders
        ))
        do {
            let response = try await repository.fetchSkills(limit: 100, afterId: nil, beforeId: nil)
            guard !Task.isCancelled,
                  isConfigurationCurrent(serverBaseURL: serverBaseURL, apiKey: apiKey) else { return empty }
            return SkillDiscoveryResult(skills: response.data)
        } catch {
            guard !Task.isCancelled else { return empty }
            LogManager.debug("FetchSkillsUseCase: skills not available — \(error.localizedDescription)")
            let errorMessage = String(localized: """
                Skills could not be loaded. Check the server connection and try again.
                """)
            return SkillDiscoveryResult(skills: [], errorMessage: errorMessage)
        }
    }

    func uploadSkill(displayTitle: String?, file: MultipartFileData) async throws -> SkillInfo {
        try await resolveRepository().createSkill(displayTitle: displayTitle, file: file)
    }

    func deleteSkill(skillId: String) async throws {
        _ = try await resolveRepository().deleteSkill(skillId: skillId)
    }
}

private extension FetchSkillsUseCase {
    func resolveRepository() -> SkillsRepositoryProtocol {
        repository ?? SkillsRepository(apiClient: APIClient(
            serverBaseURL: settingsManager.getServerBaseURL(),
            apiKey: settingsManager.getAPIKey(),
            customHeaders: settingsManager.getCustomHeaders()
        ))
    }

    func isConfigurationCurrent(serverBaseURL: String, apiKey: String) -> Bool {
        MCPToolInfo.normalizedServerURL(settingsManager.getServerBaseURL())
            == MCPToolInfo.normalizedServerURL(serverBaseURL)
            && settingsManager.getAPIKey() == apiKey
    }
}
