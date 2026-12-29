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

@MainActor
protocol ManageMCPDiscoveryUseCaseProtocol {
    var scope: String { get }
    var savedIDs: Set<String> { get }
    func enabledIDs(for tools: [MCPToolInfo]) -> Set<String>
    func begin() -> Int
    func publishFailure(revision: Int) -> Bool
    func publish(_ result: MCPDiscoveryResult, previous: [MCPToolInfo], revision: Int) -> PublishedMCPDiscovery?
    func permissionKey(for tool: MCPToolInfo) -> String
    func needsRefresh(revision: Int, tools: [MCPToolInfo]) -> Bool
    func changes() -> any AsyncSequence<Void, Never>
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

    func publishFailure(revision: Int) -> Bool {
        settings.publishMCPToolDiscoveryFailure(revision: revision)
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

    func changes() -> any AsyncSequence<Void, Never> {
        NotificationCenter.default.notifications(named: .mcpToolSettingsDidChange).map { _ in () }
    }
}
