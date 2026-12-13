//
//  SettingsViewModel+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension SettingsViewModel {
    func fetchSkills(replacingCurrent: Bool = false) {
        guard case .loaded(let loadedState) = state else { return }
        guard !loadedState.isLoadingSkills || replacingCurrent else { return }
        skillsDiscoveryTask?.cancel()
        skillsDiscoveryGeneration += 1
        let generation = skillsDiscoveryGeneration
        var update = loadedState
        update.isLoadingSkills = true
        update.skillsError = nil
        state = .loaded(update)
        let fetchUseCase = fetchSkillsUseCase
        skillsDiscoveryTask = Task { [weak self] in
            let result = await fetchUseCase.execute()
            guard let self else { return }
            defer {
                if skillsDiscoveryGeneration == generation { skillsDiscoveryTask = nil }
            }
            guard !Task.isCancelled, generation == skillsDiscoveryGeneration else { return }
            guard case .loaded(var currentState) = state else { return }
            currentState.availableSkills = result.skills
            currentState.skillsError = result.errorMessage
            currentState.isLoadingSkills = false
            if result.errorMessage == nil {
                let availableIds = Set(result.skills.map(\.id))
                let normalizedEnabledIds = Set(
                    currentState.enabledSkillIds.filter { availableIds.contains($0) }
                )
                if normalizedEnabledIds != currentState.enabledSkillIds {
                    currentState.enabledSkillIds = normalizedEnabledIds
                    settingsManager.setEnabledSkillIds(Array(normalizedEnabledIds))
                }
            }
            state = .loaded(currentState)
        }
    }

    func toggleSkill(skillId: String, enabled: Bool) {
        toggleSkills(skillIds: [skillId], enabled: enabled)
    }

    func toggleSkills(skillIds: [String], enabled: Bool) {
        guard case .loaded(var loadedState) = state else { return }
        let availableIds = Set(loadedState.availableSkills.map(\.id))
        let configurableIds = skillIds.filter { availableIds.contains($0) }
        guard !configurableIds.isEmpty else { return }
        if enabled {
            loadedState.enabledSkillIds.formUnion(configurableIds)
        } else {
            loadedState.enabledSkillIds.subtract(configurableIds)
        }
        settingsManager.setEnabledSkillIds(Array(loadedState.enabledSkillIds))
        state = .loaded(loadedState)
    }

    func uploadSkill(data: Data, fileName: String) {
        guard case .loaded(var loadedState) = state else { return }
        guard !loadedState.isUploadingSkill else { return }
        loadedState.isUploadingSkill = true
        loadedState.skillsError = nil
        state = .loaded(loadedState)
        let displayTitle = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        let fetchUseCase = fetchSkillsUseCase
        Task { [weak self] in
            let file = MultipartFileData(
                field: "files[]",
                data: data,
                fileName: fileName,
                mimeType: "application/zip"
            )
            do {
                _ = try await fetchUseCase.uploadSkill(displayTitle: displayTitle, file: file)
                guard let self else { return }
                guard case .loaded(var currentState) = state else { return }
                currentState.isUploadingSkill = false
                state = .loaded(currentState)
                self.fetchSkills(replacingCurrent: true)
            } catch {
                guard let self else { return }
                LogManager.error("Skill upload failed: \(error)")
                guard case .loaded(var currentState) = state else { return }
                currentState.isUploadingSkill = false
                currentState.skillsError = error.localizedDescription
                state = .loaded(currentState)
            }
        }
    }

    func deleteSkill(skillId: String) {
        guard case .loaded = state else { return }
        let fetchUseCase = fetchSkillsUseCase
        Task { [weak self] in
            do {
                try await fetchUseCase.deleteSkill(skillId: skillId)
                guard let self else { return }
                guard case .loaded(var currentState) = state else { return }
                currentState.availableSkills.removeAll { $0.id == skillId }
                currentState.enabledSkillIds.remove(skillId)
                settingsManager.setEnabledSkillIds(Array(currentState.enabledSkillIds))
                state = .loaded(currentState)
                self.fetchSkills(replacingCurrent: true)
            } catch {
                guard let self else { return }
                LogManager.error("Skill delete failed: \(error)")
                guard case .loaded(var currentState) = state else { return }
                currentState.skillsError = error.localizedDescription
                state = .loaded(currentState)
            }
        }
    }

    func observeSkillSettingsChanges() {
        skillsSettingsObservationTask?.cancel()
        skillsSettingsObservationTask = Task { [weak self] in
            let notifications = NotificationCenter.default.notifications(named: .skillSettingsDidChange)
            for await _ in notifications {
                guard let self else { return }
                refreshSkillSettingsState()
            }
        }
    }

    func refreshSkillSettingsState() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.enabledSkillIds = Set(settingsManager.getEnabledSkillIds())
        state = .loaded(loadedState)
    }
}
