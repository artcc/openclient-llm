//
//  ManageMCPDiscoveryUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

struct PublishedMCPDiscovery {
    let tools: [MCPToolInfo]
    let enabledIDs: Set<String>
}

nonisolated struct MCPDiscoveryUpdate: Sendable {
    let scope: String
    let revision: Int
    let result: MCPDiscoveryResult
}

@MainActor
protocol ManageMCPDiscoveryUseCaseProtocol {
    var scope: String { get }
    var savedIDs: Set<String> { get }
    func enabledIDs(for tools: [MCPToolInfo]) -> Set<String>
    func begin() -> Int
    func publishFailure(_ result: MCPDiscoveryResult, revision: Int) -> Bool
    func publish(_ result: MCPDiscoveryResult, previous: [MCPToolInfo], revision: Int) -> PublishedMCPDiscovery?
    func permissionKey(for tool: MCPToolInfo) -> String
    func needsRefresh(revision: Int, tools: [MCPToolInfo]) -> Bool
    func changes() -> any AsyncSequence<MCPDiscoveryUpdate?, Never>
    func isCurrent(_ update: MCPDiscoveryUpdate) -> Bool
}

extension ManageMCPDiscoveryUseCaseProtocol {
    func resolve(
        _ result: MCPDiscoveryResult, previous: [MCPToolInfo], revision: Int, alreadyPublished: Bool
    ) -> PublishedMCPDiscovery? {
        guard alreadyPublished else { return publish(result, previous: previous, revision: revision) }
        let tools = result.mergingPreviouslyDiscoveredTools(previous)
        return PublishedMCPDiscovery(tools: tools, enabledIDs: enabledIDs(for: tools))
    }
}

struct ManageMCPDiscoveryUseCase: ManageMCPDiscoveryUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol) {
        self.settings = settings
    }

    var scope: String { settings.getMCPAuthorizationScope() }
    var savedIDs: Set<String> { Set(settings.getEnabledMCPToolIds()) }

    func enabledIDs(for tools: [MCPToolInfo]) -> Set<String> {
        MCPToolInfo.migratedEnabledToolIds(savedIds: settings.getEnabledMCPToolIds(), tools: tools)
    }

    func begin() -> Int { settings.beginMCPToolDiscovery() }

    func publishFailure(_ result: MCPDiscoveryResult, revision: Int) -> Bool {
        guard settings.publishMCPToolDiscoveryFailure(revision: revision) else { return false }
        notify(result, revision: revision)
        return true
    }

    func publish(_ result: MCPDiscoveryResult, previous: [MCPToolInfo], revision: Int) -> PublishedMCPDiscovery? {
        let tools = result.mergingPreviouslyDiscoveredTools(previous)
        let enabled = enabledIDs(for: tools)
        // Retained tools stay visible during partial failure, but only fresh results establish authorization.
        let keys = result.tools.reduce(into: [String: String]()) { keys, tool in
            keys[tool.id] = permissionKey(for: tool)
        }
        guard settings.publishMCPToolDiscovery(
            revision: revision, configurationKeys: keys, enabledToolIds: Array(enabled),
            servers: result.servers, failedServerIds: result.failedServerIds
        ) else { return nil }
        notify(result, revision: revision)
        return PublishedMCPDiscovery(tools: tools, enabledIDs: enabled)
    }

    func permissionKey(for tool: MCPToolInfo) -> String {
        tool.permissionKey(serverBaseURL: settings.getServerBaseURL(), authorizationScope: scope)
    }

    func needsRefresh(revision: Int, tools: [MCPToolInfo]) -> Bool {
        revision < settings.getPublishedMCPToolDiscoveryRevision() || tools.contains { tool in
            settings.getMCPToolConfigurationKey(for: tool.id) != permissionKey(for: tool)
        }
    }

    func isCurrent(_ update: MCPDiscoveryUpdate) -> Bool {
        !update.scope.isEmpty && update.scope == scope
            && update.revision == settings.getPublishedMCPToolDiscoveryRevision()
    }

    func changes() -> any AsyncSequence<MCPDiscoveryUpdate?, Never> {
        NotificationCenter.default.notifications(named: .mcpToolSettingsDidChange).map {
            $0.object as? MCPDiscoveryUpdate
        }
    }

    // Share the accepted result so other windows never turn a publication into another network request.
    private func notify(_ result: MCPDiscoveryResult, revision: Int) {
        let update = MCPDiscoveryUpdate(scope: scope, revision: revision, result: result)
        NotificationCenter.default.post(name: .mcpToolSettingsDidChange, object: update)
    }
}
