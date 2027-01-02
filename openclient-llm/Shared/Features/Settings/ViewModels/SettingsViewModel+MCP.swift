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
        var update = loadedState
        update.integrationServer = preferences.server.integrationServer(scope: discoveryScope)
        guard !discoveryScope.isEmpty else {
            mcpDiscoveryTask = nil
            clearMCPTools(scope: discoveryScope, in: &update)
            update.isLoadingMCPTools = false
            update.mcpDiscoveryIssue = nil
            state = .loaded(update)
            return
        }
        observedMCPAuthorizationScope = discoveryScope
        let discoveryRevision = preferences.discovery.begin()
        if update.mcpDiscoveryScope != discoveryScope {
            clearMCPTools(scope: discoveryScope, in: &update)
        }
        update.isLoadingMCPTools = true
        update.mcpDiscoveryIssue = nil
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

    func toggleMCPTools(toolIds: [String], enabled: Bool, catalog: MCPToolEditCatalog) {
        guard case .loaded(var loadedState) = state, loadedState.mcpEditCatalog == catalog,
              let updated = preferences.permissions.setEnabled(enabled, for: toolIds, in: catalog) else { return }
        loadedState.enabledMCPToolIds = updated
        state = .loaded(loadedState)
    }

    func updateMCPToolPermissions(toolIds: [String], permission: MCPToolPermission, catalog: MCPToolEditCatalog) {
        guard case .loaded(var loadedState) = state, loadedState.mcpEditCatalog == catalog else { return }
        let updated = preferences.permissions.setPermission(permission, for: toolIds, in: catalog)
        guard !updated.isEmpty else { return }
        for id in updated { loadedState.mcpToolPermissions[id] = permission }
        state = .loaded(loadedState)
    }
}

extension SettingsViewModel.LoadedState {
    var mcpEditCatalog: MCPToolEditCatalog {
        .init(scope: mcpDiscoveryScope, revision: mcpDiscoveryRevision,
              tools: availableMCPTools, failedServers: failedMCPServerIds)
    }
}

extension SettingsViewModel {
    func applyMCPDiscovery(
        _ result: MCPDiscoveryResult,
        scope: String,
        discoveryRevision: Int,
        alreadyPublished: Bool = false,
        to state: inout LoadedState
    ) -> Bool {
        if state.integrationServer == .storageUnavailable {
            state.integrationServer = preferences.server.integrationServer(scope: scope)
        }
        let canRetainPreviousTools = state.mcpDiscoveryScope == scope
        if result.errorMessage != nil && result.servers.isEmpty {
            guard alreadyPublished || preferences.discovery.publishFailure(result, revision: discoveryRevision)
            else { return false }
            state.isLoadingMCPTools = false
            state.mcpDiscoveryIssue = .discovery(result.discoveryFailure ?? .other, for: .mcp)
            if canRetainPreviousTools {
                state.failedMCPServerIds = Set(state.availableMCPServers.map(\.serverId))
            } else {
                clearMCPTools(scope: scope, in: &state)
            }
            state.mcpDiscoveryRevision = discoveryRevision
            return true
        }
        guard let published = preferences.discovery.resolve(
            result, previous: canRetainPreviousTools ? state.availableMCPTools : [],
            revision: discoveryRevision, alreadyPublished: alreadyPublished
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
        state.mcpDiscoveryIssue = result.errorMessage.map { .error($0) }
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
        let notifications = preferences.discovery.changes()
        mcpSettingsObservationTask = Task { [weak self] in
            for await update in notifications {
                guard let self else { return }
                let currentScope = preferences.discovery.scope
                let scopeChanged = currentScope != observedMCPAuthorizationScope
                observedMCPAuthorizationScope = currentScope
                if scopeChanged, case .loaded(var current) = state {
                    reloadSearchCatalog(in: &current)
                    state = .loaded(current)
                }
                if let update, !scopeChanged {
                    guard case .loaded(var current) = state, !current.isLoadingMCPTools,
                          update.revision > current.mcpDiscoveryRevision, preferences.discovery.isCurrent(update)
                    else { continue }
                    _ = applyMCPDiscovery(
                        update.result, scope: currentScope, discoveryRevision: update.revision,
                        alreadyPublished: true, to: &current
                    )
                    state = .loaded(current)
                    continue
                }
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
