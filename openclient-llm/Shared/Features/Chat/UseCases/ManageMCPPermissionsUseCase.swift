//
//  ManageMCPPermissionsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageMCPPermissionsUseCaseProtocol {
    func setEnabled(_ enabled: Bool, for selection: MCPToolEditSelection, current: Set<String>) -> Set<String>?
    func setPermission(_ permission: MCPToolPermission, for selection: MCPToolEditSelection) -> [String]
    func load(for tools: [MCPToolInfo]) -> [String: MCPToolPermission]
}

struct MCPToolEditSelection {
    let ids: [String]
    let scope: String?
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

    private func configurable(_ selection: MCPToolEditSelection) -> [MCPToolInfo] {
        guard let scope = selection.scope, !scope.isEmpty, scope == discovery.scope else { return [] }
        let requested = Set(selection.ids)
        return selection.tools.filter {
            requested.contains($0.id) && $0.isInputSchemaSupported && !selection.failedServers.contains($0.serverId)
        }
    }

    func setEnabled(_ enabled: Bool, for selection: MCPToolEditSelection, current: Set<String>) -> Set<String>? {
        let ids = configurable(selection).map(\.id)
        guard !ids.isEmpty else { return nil }
        let updated = enabled ? current.union(ids) : current.subtracting(ids)
        settings.setEnabledMCPToolIds(Array(updated))
        return updated
    }

    func setPermission(_ permission: MCPToolPermission, for selection: MCPToolEditSelection) -> [String] {
        let tools = configurable(selection)
        guard !tools.isEmpty, let scope = selection.scope else { return [] }
        let url = settings.getServerBaseURL()
        let keys = tools.map { $0.permissionKey(serverBaseURL: url, authorizationScope: scope) }
        settings.setMCPToolPermission(permission, for: keys)
        return tools.map(\.id)
    }

    func load(for tools: [MCPToolInfo]) -> [String: MCPToolPermission] {
        tools.reduce(into: [:]) { result, tool in
            result[tool.id] = settings.getMCPToolPermission(for: discovery.permissionKey(for: tool))
        }
    }
}
