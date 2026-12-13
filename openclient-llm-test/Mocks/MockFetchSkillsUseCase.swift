//
//  MockFetchSkillsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
@testable import openclient_llm

// Safety: Only used within serialized @MainActor test methods.
final class MockFetchSkillsUseCase: FetchSkillsUseCaseProtocol, @unchecked Sendable {
    var result = SkillDiscoveryResult(skills: [])
    var executeHandler: (@Sendable () async -> SkillDiscoveryResult)?
    var executeCallCount = 0
    var uploadedSkills: [(displayTitle: String?, file: MultipartFileData)] = []
    var uploadResult: Result<SkillInfo, Error> = .success(
        SkillInfo(
            id: "litellm_skill_mock",
            displayTitle: "Mock Skill",
            description: nil,
            latestVersion: nil,
            source: "custom",
            type: "skill",
            createdAt: nil,
            updatedAt: nil,
            searchScore: nil
        )
    )
    var deletedSkillIds: [String] = []
    var deleteError: Error?

    func execute() async -> SkillDiscoveryResult {
        executeCallCount += 1
        if let executeHandler { return await executeHandler() }
        return result
    }

    func uploadSkill(displayTitle: String?, file: MultipartFileData) async throws -> SkillInfo {
        uploadedSkills.append((displayTitle: displayTitle, file: file))
        return try uploadResult.get()
    }

    func deleteSkill(skillId: String) async throws {
        if let deleteError { throw deleteError }
        deletedSkillIds.append(skillId)
    }
}
