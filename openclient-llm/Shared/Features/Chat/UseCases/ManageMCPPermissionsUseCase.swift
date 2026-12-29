//
//  ManageMCPPermissionsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageMCPPermissionsUseCaseProtocol {
    func configurable(_ ids: [String], tools: [MCPToolInfo], failedServers: Set<String>) -> [MCPToolInfo]
    func setEnabled(_ enabled: Bool, for tools: [MCPToolInfo], current: Set<String>) -> Set<String>
    func setPermission(_ permission: MCPToolPermission, for tools: [MCPToolInfo])
    func load(for tools: [MCPToolInfo]) -> [String: MCPToolPermission]
}

struct ManageMCPPermissionsUseCase: ManageMCPPermissionsUseCaseProtocol {
    private let settings: SettingsManagerProtocol
    private let discovery: ManageMCPDiscoveryUseCaseProtocol

    init(settings: SettingsManagerProtocol, discovery: ManageMCPDiscoveryUseCaseProtocol) {
        self.settings = settings
        self.discovery = discovery
    }

    func configurable(_ ids: [String], tools: [MCPToolInfo], failedServers: Set<String>) -> [MCPToolInfo] {
        let requested = Set(ids)
        return tools.filter {
            requested.contains($0.id) && $0.isInputSchemaSupported && !failedServers.contains($0.serverId)
        }
    }

    func setEnabled(_ enabled: Bool, for tools: [MCPToolInfo], current: Set<String>) -> Set<String> {
        let ids = tools.map(\.id)
        let updated = enabled ? current.union(ids) : current.subtracting(ids)
        settings.setEnabledMCPToolIds(Array(updated))
        return updated
    }

    func setPermission(_ permission: MCPToolPermission, for tools: [MCPToolInfo]) {
        settings.setMCPToolPermission(permission, for: tools.map { discovery.permissionKey(for: $0) })
    }

    func load(for tools: [MCPToolInfo]) -> [String: MCPToolPermission] {
        tools.reduce(into: [:]) { result, tool in
            result[tool.id] = settings.getMCPToolPermission(for: discovery.permissionKey(for: tool))
        }
    }
}
