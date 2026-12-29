//
//  SettingsViewModel+MCP.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension SettingsViewModel {
    func fetchMCPTools(replacingCurrent: Bool = false) {
        guard case .loaded(let loadedState) = state else { return }
        guard !loadedState.isLoadingMCPTools || replacingCurrent else { return }
        mcpDiscoveryTask?.cancel()
        mcpDiscoveryGeneration += 1
        let generation = mcpDiscoveryGeneration
        let discoveryScope = preferences.discovery.scope
        guard !discoveryScope.isEmpty else {
            var update = loadedState
            mcpDiscoveryTask = nil
            clearMCPTools(scope: discoveryScope, in: &update)
            update.isLoadingMCPTools = false
            update.mcpToolsError = String(localized: "MCP permissions require access to secure storage.")
            state = .loaded(update)
            return
        }
        observedMCPAuthorizationScope = discoveryScope
        let discoveryRevision = preferences.discovery.begin()
        var update = loadedState
        if update.mcpDiscoveryScope != discoveryScope {
            clearMCPTools(scope: discoveryScope, in: &update)
        }
        update.isLoadingMCPTools = true
        update.mcpToolsError = nil
        state = .loaded(update)
        let fetchUseCase = fetchMCPToolsUseCase
        mcpDiscoveryTask = Task { [weak self] in
            let result = await fetchUseCase.execute()
            guard let self else { return }
            defer {
                if mcpDiscoveryGeneration == generation { mcpDiscoveryTask = nil }
            }
            guard !Task.isCancelled, generation == mcpDiscoveryGeneration else { return }
            guard case .loaded(var currentState) = state else { return }
            guard discoveryScope == preferences.discovery.scope else {
                currentState.isLoadingMCPTools = false
                state = .loaded(currentState)
                fetchMCPTools(replacingCurrent: true)
                return
            }
            let didPublishDiscovery = applyMCPDiscovery(
                result,
                scope: discoveryScope,
                discoveryRevision: discoveryRevision,
                to: &currentState
            )
            state = .loaded(currentState)
            if !didPublishDiscovery { fetchMCPTools(replacingCurrent: true) }
        }
    }

    func toggleMCPTools(toolIds: [String], enabled: Bool, scope: String?) {
        guard case .loaded(var loadedState) = state, loadedState.mcpDiscoveryScope == scope else { return }
        guard let updated = preferences.permissions.setEnabled(
            enabled, for: loadedState.mcpSelection(toolIds), current: loadedState.enabledMCPToolIds
        ) else { return }
        loadedState.enabledMCPToolIds = updated
        state = .loaded(loadedState)
    }

    func updateMCPToolPermissions(toolIds: [String], permission: MCPToolPermission, scope: String?) {
        guard case .loaded(var loadedState) = state, loadedState.mcpDiscoveryScope == scope else { return }
        let updated = preferences.permissions.setPermission(permission, for: loadedState.mcpSelection(toolIds))
        guard !updated.isEmpty else { return }
        for id in updated { loadedState.mcpToolPermissions[id] = permission }
        state = .loaded(loadedState)
    }
}

private extension SettingsViewModel.LoadedState {
    func mcpSelection(_ ids: [String]) -> MCPToolEditSelection {
        .init(ids: ids, scope: mcpDiscoveryScope, tools: availableMCPTools, failedServers: failedMCPServerIds)
    }
}

extension SettingsViewModel {
    func applyMCPDiscovery(
        _ result: MCPDiscoveryResult,
        scope: String,
        discoveryRevision: Int,
        to state: inout LoadedState
    ) -> Bool {
        let canRetainPreviousTools = state.mcpDiscoveryScope == scope
        if result.errorMessage != nil && result.servers.isEmpty {
            let didPublishFailure = preferences.discovery.publishFailure(revision: discoveryRevision)
            guard didPublishFailure else { return false }
            state.isLoadingMCPTools = false
            state.mcpToolsError = result.errorMessage
            if canRetainPreviousTools {
                state.failedMCPServerIds = Set(state.availableMCPServers.map(\.serverId))
            } else {
                clearMCPTools(scope: scope, in: &state)
            }
            state.mcpDiscoveryRevision = discoveryRevision
            return true
        }
        guard let published = preferences.discovery.publish(
            result, previous: canRetainPreviousTools ? state.availableMCPTools : [], revision: discoveryRevision
        ) else {
            state.isLoadingMCPTools = false
            return false
        }
        state.availableMCPTools = published.tools
        state.availableMCPServers = result.servers
        state.failedMCPServerIds = result.failedServerIds
        state.mcpDiscoveryScope = scope
        state.mcpDiscoveryRevision = discoveryRevision
        state.enabledMCPToolIds = published.enabledIDs
        state.mcpToolPermissions = preferences.permissions.load(for: published.tools)
        state.mcpToolsError = result.errorMessage
        state.isLoadingMCPTools = false
        return true
    }

    func clearMCPTools(scope: String, in state: inout LoadedState) {
        state.availableMCPTools = []
        state.availableMCPServers = []
        state.failedMCPServerIds = []
        state.enabledMCPToolIds = []
        state.mcpToolPermissions = [:]
        state.mcpDiscoveryScope = scope
        state.mcpDiscoveryRevision = 0
    }

    func observeMCPToolSettingsChanges() {
        mcpSettingsObservationTask?.cancel()
        mcpSettingsObservationTask = Task { [weak self] in
            guard let notifications = self?.preferences.discovery.changes() else { return }
            for await _ in notifications {
                guard let self else { return }
                let currentScope = preferences.discovery.scope
                let scopeChanged = currentScope != observedMCPAuthorizationScope
                observedMCPAuthorizationScope = currentScope
                let needsRefresh = scopeChanged || mcpConfigurationNeedsRefresh()
                if needsRefresh {
                    fetchMCPTools(replacingCurrent: true)
                } else {
                    refreshMCPSettingsState()
                }
            }
        }
    }

    func refreshMCPSettingsState() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.enabledMCPToolIds = preferences.discovery.enabledIDs(for: loadedState.availableMCPTools)
        loadedState.mcpToolPermissions = preferences.permissions.load(for: loadedState.availableMCPTools)
        state = .loaded(loadedState)
    }

    func mcpConfigurationNeedsRefresh() -> Bool {
        guard case .loaded(let loadedState) = state, !loadedState.isLoadingMCPTools else { return false }
        return preferences.discovery.needsRefresh(
            revision: loadedState.mcpDiscoveryRevision, tools: loadedState.availableMCPTools
        )
    }
}
