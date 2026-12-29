//
//  ManageMCPPermissionsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageMCPPermissionsUseCaseProtocol {
    func setEnabled(_ enabled: Bool, for ids: [String], in catalog: MCPToolEditCatalog) -> Set<String>?
    func setPermission(_ permission: MCPToolPermission, for ids: [String], in catalog: MCPToolEditCatalog) -> [String]
    func load(for tools: [MCPToolInfo]) -> [String: MCPToolPermission]
}

struct MCPToolEditCatalog: Equatable {
    let scope: String?
    let revision: Int
    let tools: [MCPToolInfo]
    let failedServers: Set<String>
}

struct ManageMCPPermissionsUseCase: ManageMCPPermissionsUseCaseProtocol {
    private let settings: SettingsManagerProtocol
    private let discovery: ManageMCPDiscoveryUseCaseProtocol

    init(settings: SettingsManagerProtocol, discovery: ManageMCPDiscoveryUseCaseProtocol) {
        self.settings = settings
        self.discovery = discovery
    }

    private func configurable(_ ids: [String], in catalog: MCPToolEditCatalog) -> [(tool: MCPToolInfo, key: String)] {
        guard let scope = catalog.scope, !scope.isEmpty, scope == discovery.scope,
              !settings.getIsMCPDiscoveryFailed() else { return [] }
        let requested = Set(ids)
        let failed = catalog.failedServers.union(settings.getFailedMCPServerIds())
        let url = settings.getServerBaseURL()
        // Another window can publish an identical catalog under a newer revision.
        return catalog.tools.compactMap { tool in
            guard requested.contains(tool.id), tool.isInputSchemaSupported,
                  !failed.contains(tool.serverId) else { return nil }
            let key = tool.permissionKey(serverBaseURL: url, authorizationScope: scope)
            guard settings.getMCPToolConfigurationKey(for: tool.id) == key else { return nil }
            return (tool, key)
        }
    }

    func setEnabled(_ enabled: Bool, for ids: [String], in catalog: MCPToolEditCatalog) -> Set<String>? {
        let tools = configurable(ids, in: catalog)
        guard !tools.isEmpty else { return nil }
        // A partial catalog can omit saved tools. Only replace the edited IDs and their legacy aliases.
        var saved = discovery.savedIDs
        for (tool, _) in tools {
            saved.subtract([tool.legacyId, tool.legacyPrefixedName, tool.prefixedName])
            if enabled { saved.insert(tool.id) } else { saved.remove(tool.id) }
        }
        settings.setEnabledMCPToolIds(Array(saved))
        return discovery.enabledIDs(for: catalog.tools)
    }

    func setPermission(_ permission: MCPToolPermission, for ids: [String], in catalog: MCPToolEditCatalog) -> [String] {
        let tools = configurable(ids, in: catalog)
        guard !tools.isEmpty else { return [] }
        settings.setMCPToolPermission(permission, for: tools.map { $0.key })
        return tools.map { $0.tool.id }
    }

    func load(for tools: [MCPToolInfo]) -> [String: MCPToolPermission] {
        tools.reduce(into: [:]) { result, tool in
            result[tool.id] = settings.getMCPToolPermission(for: discovery.permissionKey(for: tool))
        }
    }
}
