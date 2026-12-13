//
//  FetchSkillsUseCaseTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class FetchSkillsUseCaseTests: XCTestCase {
    func test_execute_returnsSkillsFromRepository() async {
        // Given
        let repository = MockSkillsRepository()
        repository.listResult = .success(SkillsListResponse(data: [makeSkill(id: "litellm_skill_a")]))
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.com"
        let sut = FetchSkillsUseCase(repository: repository, settingsManager: settings)

        // When
        let result = await sut.execute()

        // Then
        XCTAssertEqual(result.skills.map(\.id), ["litellm_skill_a"])
        XCTAssertNil(result.errorMessage)
        XCTAssertEqual(repository.requestedLimit, 100)
    }

    func test_execute_withoutServerURL_returnsEmptyResult() async {
        // Given
        let repository = MockSkillsRepository()
        let settings = MockSettingsManager()
        settings.serverBaseURL = ""
        let sut = FetchSkillsUseCase(repository: repository, settingsManager: settings)

        // When
        let result = await sut.execute()

        // Then
        XCTAssertTrue(result.skills.isEmpty)
        XCTAssertNil(result.errorMessage)
        XCTAssertEqual(repository.fetchCallCount, 0)
    }

    func test_execute_repositoryFails_returnsErrorMessage() async {
        // Given
        let repository = MockSkillsRepository()
        repository.listError = APIError.serverUnreachable
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.com"
        let sut = FetchSkillsUseCase(repository: repository, settingsManager: settings)

        // When
        let result = await sut.execute()

        // Then
        XCTAssertTrue(result.skills.isEmpty)
        XCTAssertNotNil(result.errorMessage)
    }

    func test_execute_configurationChangesDuringFetch_discardsResult() async {
        // Given
        let gate = SkillFetchGate()
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.com"
        settings.apiKey = "first-key"
        let sut = FetchSkillsUseCase(repository: GatedSkillsRepository(gate: gate), settingsManager: settings)
        let task = Task { await sut.execute() }
        for _ in 0..<100 {
            if await gate.started { break }
            await Task.yield()
        }

        // When
        settings.apiKey = "second-key"
        await gate.resume(skills: [makeSkill(id: "litellm_skill_a")])
        let result = await task.value

        // Then
        XCTAssertTrue(result.skills.isEmpty)
    }

    func test_uploadSkill_createsSkillThroughRepository() async throws {
        // Given
        let repository = MockSkillsRepository()
        repository.createResult = .success(makeSkill(id: "litellm_skill_new"))
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.com"
        let sut = FetchSkillsUseCase(repository: repository, settingsManager: settings)
        let file = MultipartFileData(
            field: "files[]",
            data: Data([0x01, 0x02]),
            fileName: "skill.zip",
            mimeType: "application/zip"
        )

        // When
        let skill = try await sut.uploadSkill(displayTitle: "skill", file: file)

        // Then
        XCTAssertEqual(skill.id, "litellm_skill_new")
        XCTAssertEqual(repository.createdDisplayTitle, "skill")
        XCTAssertEqual(repository.createdFile?.fileName, "skill.zip")
        XCTAssertEqual(repository.createdFile?.data, file.data)
    }

    func test_deleteSkill_deletesThroughRepository() async throws {
        // Given
        let repository = MockSkillsRepository()
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.com"
        let sut = FetchSkillsUseCase(repository: repository, settingsManager: settings)

        // When
        try await sut.deleteSkill(skillId: "litellm_skill_a")

        // Then
        XCTAssertEqual(repository.deletedSkillIds, ["litellm_skill_a"])
    }

    // MARK: - Helpers

    private func makeSkill(id: String) -> SkillInfo {
        SkillInfo(
            id: id,
            displayTitle: "Skill \(id)",
            description: nil,
            latestVersion: nil,
            source: "custom",
            type: "skill",
            createdAt: "2026-12-01T10:00:00Z",
            updatedAt: "2026-12-01T10:00:00Z",
            searchScore: nil
        )
    }
}

// Safety: Only used within serialized @MainActor test methods.
private final class MockSkillsRepository: SkillsRepositoryProtocol, @unchecked Sendable {
    var listResult: Result<SkillsListResponse, Error>?
    var listError: Error?
    var createResult: Result<SkillInfo, Error> = .success(
        SkillInfo(
            id: "litellm_skill_default",
            displayTitle: nil,
            description: nil,
            latestVersion: nil,
            source: "custom",
            type: "skill",
            createdAt: nil,
            updatedAt: nil,
            searchScore: nil
        )
    )
    var deleteError: Error?
    private(set) var fetchCallCount = 0
    private(set) var requestedLimit: Int?
    private(set) var createdDisplayTitle: String?
    private(set) var createdFile: MultipartFileData?
    private(set) var deletedSkillIds: [String] = []

    func fetchSkills(limit: Int?, afterId: String?, beforeId: String?) async throws -> SkillsListResponse {
        fetchCallCount += 1
        requestedLimit = limit
        if let listError { throw listError }
        return try listResult?.get() ?? SkillsListResponse(data: [])
    }

    func createSkill(displayTitle: String?, file: MultipartFileData) async throws -> SkillInfo {
        createdDisplayTitle = displayTitle
        createdFile = file
        return try createResult.get()
    }

    func deleteSkill(skillId: String) async throws -> DeleteSkillResponse {
        deletedSkillIds.append(skillId)
        if let deleteError { throw deleteError }
        return DeleteSkillResponse(id: skillId, type: "skill_deleted")
    }
}

private actor SkillFetchGate {
    private(set) var started = false
    private var continuation: CheckedContinuation<SkillsListResponse, Never>?

    func wait() async -> SkillsListResponse {
        started = true
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    func resume(skills: [SkillInfo]) {
        let response = SkillsListResponse(data: skills)
        continuation?.resume(returning: response)
        continuation = nil
    }
}

private struct GatedSkillsRepository: SkillsRepositoryProtocol {
    let gate: SkillFetchGate

    func fetchSkills(limit: Int?, afterId: String?, beforeId: String?) async throws -> SkillsListResponse {
        await gate.wait()
    }

    func createSkill(displayTitle: String?, file: MultipartFileData) async throws -> SkillInfo {
        SkillInfo(
            id: "litellm_skill_gated",
            displayTitle: nil,
            description: nil,
            latestVersion: nil,
            source: "custom",
            type: "skill",
            createdAt: nil,
            updatedAt: nil,
            searchScore: nil
        )
    }

    func deleteSkill(skillId: String) async throws -> DeleteSkillResponse {
        DeleteSkillResponse(id: skillId, type: "skill_deleted")
    }
}
