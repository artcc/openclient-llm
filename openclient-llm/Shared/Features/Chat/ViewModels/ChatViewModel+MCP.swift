//
//  ChatViewModel+MCP.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/07/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel {
    func makeLoadedState(
        models: [LLMModel],
        mcpResult: MCPDiscoveryResult? = nil,
        pending: Conversation?,
        errorMessage: String? = nil,
        localOnly: Bool = false
    ) -> LoadedState {
        let mcpTools = mcpResult?.tools ?? []
        let mcpServers = mcpResult?.servers ?? []
        let audioModelIDs = resolveAudioModelIdsUseCase.execute(from: models)
        var loadedState = LoadedState(
            conversation: pending,
            messages: pending?.messages ?? [],
            availableModels: models.filter(\.isChatChoice),
            modelCatalogScope: localOnly ? nil : preferences.identity.scope,
            conversationStarters: (pending?.messages ?? []).isEmpty
                ? getConversationStartersUseCase.execute(count: 4)
                : [],
            errorMessage: errorMessage,
            systemPrompt: pending?.systemPrompt ?? "",
            modelParameters: pending?.modelParameters ?? .default,
            contextWindowTokens: pending?.contextWindowTokens,
            showTokenUsage: getChatPreferencesUseCase.getShowTokenUsage(),
            ttsModelId: audioModelIDs.ttsModelId,
            transcriptionModelId: audioModelIDs.transcriptionModelId,
            isWebSearchEnabled: getChatPreferencesUseCase.getIsWebSearchEnabled(),
            isWebSearchToolConfigured: !getChatPreferencesUseCase.getWebSearchToolName().isEmpty,
            isMCPSupported: !mcpTools.isEmpty,
            availableMCPTools: mcpTools,
            availableMCPServers: mcpServers,
            failedMCPServerIds: mcpResult?.failedServerIds ?? [],
            enabledMCPToolIds: preferences.discovery.enabledIDs(for: mcpTools),
            mcpToolPermissions: preferences.permissions.load(for: mcpTools)
        )
        resolveInitialSelection(in: &loadedState)
        refreshContextUsage(in: &loadedState)
        return loadedState
    }

    func handleMCPEvent(_ event: Event) {
        switch event {
        case .mcpButtonTapped:
            refreshMCPTools()
        case .mcpToolsRefreshed:
            refreshMCPTools()
        case .mcpToolsToggled(let toolIds, let enabled, let catalog):
            toggleMCPTools(toolIds: toolIds, enabled: enabled, catalog: catalog)
        case .mcpToolsPermissionChanged(let toolIds, let permission, let catalog):
            updateMCPToolPermissions(toolIds: toolIds, permission: permission, catalog: catalog)
        case .mcpAuthorizationDecision(let batchId, let requestId, let decision):
            mcpAuthorizationCoordinator.select(decision, for: requestId, batchId: batchId)
        case .mcpAuthorizationSubmitted(let batchId):
            mcpAuthorizationCoordinator.submit(batchId: batchId)
        case .mcpAuthorizationDismissed(let batchId):
            mcpAuthorizationCoordinator.dismiss(batchId: batchId)
        default:
            break
        }
    }

    func cancelMCPDiscovery() {
        mcpDiscoveryTask?.cancel()
        finishMCPDiscovery(generation: mcpDiscoveryGeneration)
        mcpDiscoveryGeneration += 1
    }

    private func finishMCPDiscovery(generation: Int) {
        guard generation == mcpDiscoveryGeneration else { return }
        mcpDiscoveryTask = nil
        guard case .loaded(var current) = state, current.isLoadingMCPTools else { return }
        current.isLoadingMCPTools = false
        state = .loaded(current)
    }

    func refreshMCPTools(replacingCurrent: Bool = false) {
        guard case .loaded(let loadedState) = state, allowsServerTools(in: loadedState),
              fetchModelsUseCase.isConfigured else { return }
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
        // A retry can see new credentials before the model catalog receives the change.
        observedMCPAuthorizationScope = loadedState.modelCatalogScope ?? discoveryScope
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
            defer { self?.finishMCPDiscovery(generation: generation) }
            guard self?.validatedMCPDiscoveryState(generation: generation, scope: discoveryScope) != nil else { return }
            let result = await fetchUseCase.execute()
            self?.receiveMCPDiscovery(
                result,
                generation: generation,
                scope: discoveryScope,
                revision: discoveryRevision
            )
        }
    }

    private func validatedMCPDiscoveryState(generation: Int, scope: String) -> LoadedState? {
        guard !Task.isCancelled, generation == mcpDiscoveryGeneration,
              case .loaded(let current) = state, allowsServerTools(in: current) else { return nil }
        guard scope == preferences.discovery.scope else {
            refreshMCPTools(replacingCurrent: true)
            return nil
        }
        return current
    }

    func receiveMCPDiscovery(
        _ result: MCPDiscoveryResult,
        generation: Int,
        scope: String,
        revision: Int
    ) {
        guard var currentState = validatedMCPDiscoveryState(generation: generation, scope: scope) else { return }
        let accepted = applyMCPDiscovery(result, scope: scope, revision: revision, to: &currentState)
        state = .loaded(currentState)
        if !accepted { refreshMCPTools(replacingCurrent: true) }
    }

    private func applyMCPDiscovery(
        _ result: MCPDiscoveryResult, scope: String, revision: Int, alreadyPublished: Bool = false,
        to currentState: inout LoadedState
    ) -> Bool {
        let canRetainPreviousTools = currentState.mcpDiscoveryScope == scope
        if result.errorMessage != nil && result.servers.isEmpty {
            guard alreadyPublished || preferences.discovery.publishFailure(result, revision: revision)
            else { return false }
            applyMCPDiscoveryFailure(result, canRetainPreviousTools: canRetainPreviousTools, to: &currentState)
            currentState.mcpDiscoveryRevision = revision
            refreshContextUsage(in: &currentState)
            return true
        }
        guard let published = preferences.discovery.resolve(
            result, previous: canRetainPreviousTools ? currentState.availableMCPTools : [],
            revision: revision, alreadyPublished: alreadyPublished
        ) else { return false }
        applyMCPDiscoverySuccess(result, published: published, scope: scope, revision: revision, to: &currentState)
        return true
    }

    func applyMCPDiscoveryFailure(
        _ result: MCPDiscoveryResult,
        canRetainPreviousTools: Bool,
        to state: inout LoadedState
    ) {
        state.isLoadingMCPTools = false
        state.mcpToolsError = result.errorMessage
        if !canRetainPreviousTools {
            clearMCPTools(scope: preferences.discovery.scope, in: &state)
        } else {
            state.failedMCPServerIds = Set(state.availableMCPServers.map(\.serverId))
        }
    }

    func applyMCPDiscoverySuccess(
        _ result: MCPDiscoveryResult,
        published: PublishedMCPDiscovery,
        scope: String,
        revision: Int,
        to state: inout LoadedState
    ) {
        state.isMCPSupported = !published.tools.isEmpty
        state.availableMCPTools = published.tools
        state.availableMCPServers = result.servers
        state.failedMCPServerIds = result.failedServerIds
        state.mcpDiscoveryScope = scope
        state.mcpDiscoveryRevision = revision
        state.enabledMCPToolIds = published.enabledIDs
        state.mcpToolPermissions = preferences.permissions.load(for: published.tools)
        state.isLoadingMCPTools = false
        state.mcpToolsError = result.errorMessage
        refreshContextUsage(in: &state)
    }

    func toggleMCPTools(toolIds: [String], enabled: Bool, catalog: MCPToolEditCatalog) {
        guard case .loaded(var loadedState) = state, loadedState.mcpEditCatalog == catalog,
              let updated = preferences.permissions.setEnabled(enabled, for: toolIds, in: catalog) else { return }
        loadedState.enabledMCPToolIds = updated
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
    }

    func updateMCPToolPermissions(toolIds: [String], permission: MCPToolPermission, catalog: MCPToolEditCatalog) {
        guard case .loaded(var loadedState) = state, loadedState.mcpEditCatalog == catalog else { return }
        let updated = preferences.permissions.setPermission(permission, for: toolIds, in: catalog)
        guard !updated.isEmpty else { return }
        for id in updated { loadedState.mcpToolPermissions[id] = permission }
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
    }

    func refreshMCPToolSettings() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.enabledMCPToolIds = preferences.discovery.enabledIDs(for: loadedState.availableMCPTools)
        loadedState.mcpToolPermissions = preferences.permissions.load(for: loadedState.availableMCPTools)
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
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
                if scopeChanged {
                    reloadServerCatalog()
                    continue
                }
                guard case .loaded(var current) = state, allowsServerTools(in: current) else { continue }
                if let update {
                    guard !current.isLoadingMCPTools, update.revision > current.mcpDiscoveryRevision,
                          preferences.discovery.isCurrent(update) else { continue }
                    _ = applyMCPDiscovery(
                        update.result, scope: currentScope, revision: update.revision,
                        alreadyPublished: true, to: &current
                    )
                    state = .loaded(current)
                } else if mcpConfigurationNeedsRefresh() {
                    refreshMCPTools(replacingCurrent: true)
                } else {
                    refreshMCPToolSettings()
                }
            }
        }
    }

    func mcpConfigurationNeedsRefresh() -> Bool {
        guard case .loaded(let loadedState) = state, !loadedState.isLoadingMCPTools else { return false }
        return preferences.discovery.needsRefresh(
            revision: loadedState.mcpDiscoveryRevision, tools: loadedState.availableMCPTools
        )
    }

    func clearMCPTools(scope: String, in state: inout LoadedState) {
        state.isMCPSupported = false
        state.availableMCPTools = []
        state.availableMCPServers = []
        state.failedMCPServerIds = []
        state.enabledMCPToolIds = []
        state.mcpToolPermissions = [:]
        state.mcpDiscoveryScope = scope
        state.mcpDiscoveryRevision = 0
        refreshContextUsage(in: &state)
    }
}

extension ChatViewModel.LoadedState {
    var mcpEditCatalog: MCPToolEditCatalog {
        .init(scope: mcpDiscoveryScope, revision: mcpDiscoveryRevision,
              tools: availableMCPTools, failedServers: failedMCPServerIds)
    }
}
