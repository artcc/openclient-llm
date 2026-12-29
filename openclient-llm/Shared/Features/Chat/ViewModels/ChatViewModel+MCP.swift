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
        case .mcpToolToggled(let toolId, let enabled):
            toggleMCPTool(toolId: toolId, enabled: enabled)
        case .mcpToolsToggled(let toolIds, let enabled):
            toggleMCPTools(toolIds: toolIds, enabled: enabled)
        case .mcpToolPermissionChanged(let toolId, let permission):
            updateMCPToolPermission(toolId: toolId, permission: permission)
        case .mcpToolsPermissionChanged(let toolIds, let permission):
            updateMCPToolPermissions(toolIds: toolIds, permission: permission)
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
        let canRetainPreviousTools = currentState.mcpDiscoveryScope == scope
        if result.errorMessage != nil && result.servers.isEmpty {
            let didPublishFailure = preferences.discovery.publishFailure(revision: revision)
            guard didPublishFailure else {
                currentState.isLoadingMCPTools = false
                state = .loaded(currentState)
                refreshMCPTools(replacingCurrent: true)
                return
            }
            applyMCPDiscoveryFailure(result, canRetainPreviousTools: canRetainPreviousTools, to: &currentState)
            currentState.mcpDiscoveryRevision = revision
            state = .loaded(currentState)
            return
        }
        let didPublishDiscovery = applyMCPDiscoverySuccess(
            result,
            canRetainPreviousTools: canRetainPreviousTools,
            scope: scope,
            revision: revision,
            to: &currentState
        )
        state = .loaded(currentState)
        if !didPublishDiscovery { refreshMCPTools(replacingCurrent: true) }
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
        canRetainPreviousTools: Bool,
        scope: String,
        revision: Int,
        to state: inout LoadedState
    ) -> Bool {
        guard let published = preferences.discovery.publish(
            result, previous: canRetainPreviousTools ? state.availableMCPTools : [], revision: revision
        ) else {
            state.isLoadingMCPTools = false
            return false
        }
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
        return true
    }

    func toggleMCPTool(toolId: String, enabled: Bool) {
        toggleMCPTools(toolIds: [toolId], enabled: enabled)
    }

    func toggleMCPTools(toolIds: [String], enabled: Bool) {
        guard case .loaded(var loadedState) = state else { return }
        let tools = configurableMCPTools(toolIds: toolIds, state: loadedState)
        guard !tools.isEmpty else { return }
        loadedState.enabledMCPToolIds = preferences.permissions.setEnabled(
            enabled, for: tools, current: loadedState.enabledMCPToolIds
        )
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
    }

    func updateMCPToolPermission(toolId: String, permission: MCPToolPermission) {
        updateMCPToolPermissions(toolIds: [toolId], permission: permission)
    }

    func updateMCPToolPermissions(toolIds: [String], permission: MCPToolPermission) {
        guard case .loaded(var loadedState) = state else { return }
        let tools = configurableMCPTools(toolIds: toolIds, state: loadedState)
        guard !tools.isEmpty else { return }
        preferences.permissions.setPermission(permission, for: tools)
        for tool in tools {
            loadedState.mcpToolPermissions[tool.id] = permission
        }
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
    }

    private func configurableMCPTools(toolIds: [String], state: LoadedState) -> [MCPToolInfo] {
        preferences.permissions.configurable(
            toolIds, tools: state.availableMCPTools, failedServers: state.failedMCPServerIds
        )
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
        mcpSettingsObservationTask = Task { [weak self] in
            guard let notifications = self?.preferences.discovery.changes() else { return }
            for await _ in notifications {
                guard let self else { return }
                let currentScope = preferences.discovery.scope
                let scopeChanged = currentScope != observedMCPAuthorizationScope
                observedMCPAuthorizationScope = currentScope
                if case .loaded(let current) = state, current.isDeviceChat {
                    if scopeChanged { reloadServerCatalogForDeviceChat() }
                    guard allowsServerTools(in: current) && !scopeChanged else { continue }
                } else if scopeChanged {
                    cancelActiveStreaming()
                    refreshSkills()
                }
                let needsRefresh = scopeChanged || mcpConfigurationNeedsRefresh()
                if needsRefresh {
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
