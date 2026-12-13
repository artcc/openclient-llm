//
//  SettingsViewModelTests+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
extension SettingsViewModelTests {
    func test_fetchSkills_populatesAvailableSkills_andRetainsEnabledIds() async {
        // Given
        let skillA = makeSkill(id: "litellm_skill_a")
        let skillB = makeSkill(id: "litellm_skill_b")
        mockSettingsManager.enabledSkillIds = ["litellm_skill_b"]
        mockFetchSkills.result = SkillDiscoveryResult(skills: [skillA, skillB])

        // When
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return !state.isLoadingSkills && state.availableSkills == [skillA, skillB]
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.enabledSkillIds, [skillB.id])
        XCTAssertNil(loadedState.skillsError)
    }

    func test_fetchSkills_prunesEnabledIdsMissingOnServer() async {
        // Given
        mockSettingsManager.enabledSkillIds = ["litellm_skill_gone"]
        mockFetchSkills.result = SkillDiscoveryResult(skills: [makeSkill(id: "litellm_skill_a")])

        // When
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return !state.isLoadingSkills && state.availableSkills.count == 1
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.enabledSkillIds.isEmpty)
        XCTAssertTrue(mockSettingsManager.enabledSkillIds.isEmpty)
    }

    func test_fetchSkills_failure_keepsEnabledIdsAndReportsError() async {
        // Given
        mockSettingsManager.enabledSkillIds = ["litellm_skill_a"]
        mockFetchSkills.result = SkillDiscoveryResult(skills: [], errorMessage: "boom")

        // When
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return !state.isLoadingSkills && state.skillsError != nil
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.availableSkills.isEmpty)
        XCTAssertEqual(loadedState.enabledSkillIds, ["litellm_skill_a"])
        XCTAssertEqual(loadedState.skillsError, "boom")
    }

    func test_skillToggled_persistsEnabledIdsThroughSettingsManager() async {
        // Given
        let skillA = makeSkill(id: "litellm_skill_a")
        let skillB = makeSkill(id: "litellm_skill_b")
        mockFetchSkills.result = SkillDiscoveryResult(skills: [skillA, skillB])
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return !state.isLoadingSkills && state.availableSkills.count == 2
        }

        // When
        sut.send(.skillToggled(skillId: skillA.id, enabled: true))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.enabledSkillIds, [skillA.id])
        XCTAssertEqual(Set(mockSettingsManager.enabledSkillIds), [skillA.id])

        // When
        sut.send(.skillsToggled(skillIds: [skillA.id, skillB.id], enabled: true))

        // Then
        guard case .loaded(let updatedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(updatedState.enabledSkillIds, Set([skillA.id, skillB.id]))
        XCTAssertEqual(Set(mockSettingsManager.enabledSkillIds), Set([skillA.id, skillB.id]))

        // When
        sut.send(.skillToggled(skillId: skillB.id, enabled: false))

        // Then
        guard case .loaded(let finalState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(finalState.enabledSkillIds, [skillA.id])
        XCTAssertEqual(Set(mockSettingsManager.enabledSkillIds), [skillA.id])
    }

    func test_skillUploadRequested_uploadsZipAndRefreshes() async {
        // Given
        mockFetchSkills.result = SkillDiscoveryResult(skills: [])
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return !state.isLoadingSkills
        }
        let zipData = Data([0x50, 0x4B, 0x03, 0x04])

        // When
        sut.send(.skillUploadRequested(data: zipData, fileName: "my-skill.zip"))
        await waitUntil {
            self.mockFetchSkills.uploadedSkills.count == 1 && self.mockFetchSkills.executeCallCount >= 2
        }

        // Then
        let upload = try? XCTUnwrap(mockFetchSkills.uploadedSkills.first)
        XCTAssertEqual(upload?.displayTitle, "my-skill")
        XCTAssertEqual(upload?.file.fileName, "my-skill.zip")
        XCTAssertEqual(upload?.file.field, "files[]")
        XCTAssertEqual(upload?.file.mimeType, "application/zip")
        XCTAssertEqual(upload?.file.data, zipData)
    }

    func test_skillDeleteRequested_removesSkillAndEnabledId() async {
        // Given
        let skillA = makeSkill(id: "litellm_skill_a")
        mockSettingsManager.enabledSkillIds = ["litellm_skill_a"]
        mockFetchSkills.result = SkillDiscoveryResult(skills: [skillA])
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return !state.isLoadingSkills && state.availableSkills.count == 1
        }

        // When
        sut.send(.skillDeleteRequested(skillId: skillA.id))
        await waitUntil {
            self.mockFetchSkills.deletedSkillIds == ["litellm_skill_a"]
        }

        // Then
        XCTAssertTrue(mockSettingsManager.enabledSkillIds.isEmpty)
    }

    func test_skillSettingsNotification_refreshesEnabledIdsFromSettings() async {
        // Given
        let skillA = makeSkill(id: "litellm_skill_a")
        mockFetchSkills.result = SkillDiscoveryResult(skills: [skillA])
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return !state.isLoadingSkills && state.availableSkills.count == 1
        }
        XCTAssertTrue(mockSettingsManager.enabledSkillIds.isEmpty)

        // When
        mockSettingsManager.enabledSkillIds = ["litellm_skill_a"]
        NotificationCenter.default.post(name: .skillSettingsDidChange, object: nil)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.enabledSkillIds == ["litellm_skill_a"]
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.enabledSkillIds, [skillA.id])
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
