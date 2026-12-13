//
//  SkillsRepository.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

protocol SkillsRepositoryProtocol: Sendable {
    func fetchSkills(limit: Int?, afterId: String?, beforeId: String?) async throws -> SkillsListResponse
    func createSkill(displayTitle: String?, file: MultipartFileData) async throws -> SkillInfo
    func deleteSkill(skillId: String) async throws -> DeleteSkillResponse
}

struct SkillsRepository: SkillsRepositoryProtocol {
    // MARK: - Properties

    private let apiClient: APIClientProtocol

    // MARK: - Init

    init(apiClient: APIClientProtocol = APIClient()) {
        self.apiClient = apiClient
    }

    // MARK: - Public

    func fetchSkills(limit: Int?, afterId: String?, beforeId: String?) async throws -> SkillsListResponse {
        try await apiClient.listSkills(limit: limit, afterId: afterId, beforeId: beforeId)
    }

    func createSkill(displayTitle: String?, file: MultipartFileData) async throws -> SkillInfo {
        try await apiClient.createSkill(displayTitle: displayTitle, file: file)
    }

    func deleteSkill(skillId: String) async throws -> DeleteSkillResponse {
        try await apiClient.deleteSkill(skillId: skillId)
    }
}
