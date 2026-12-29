//
//  PrepareMCPToolsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

struct MCPToolSelection {
    let chatID: UUID
    let scope: String?
    let tools: [MCPToolInfo]
    let enabled: Set<String>
    let failedServers: Set<String>
    let permissions: [String: MCPToolPermission]
}

@MainActor
protocol PrepareMCPToolsUseCaseProtocol {
    func makeAuthorization() -> any ManageMCPAuthorizationUseCaseProtocol
    func execute(
        _ selection: MCPToolSelection,
        allowsServer: @escaping @MainActor @Sendable (String) -> Bool
    ) -> [MCPTool]
}

struct PrepareMCPToolsUseCase: PrepareMCPToolsUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol) {
        self.settings = settings
    }

    func makeAuthorization() -> any ManageMCPAuthorizationUseCaseProtocol {
        MCPToolAuthorizationCoordinator(settingsManager: settings)
    }

    func execute(
        _ selection: MCPToolSelection,
        allowsServer: @escaping @MainActor @Sendable (String) -> Bool
    ) -> [MCPTool] {
        guard selection.scope == settings.getMCPAuthorizationScope(), !settings.getIsMCPDiscoveryFailed() else {
            return []
        }
        let failed = settings.getFailedMCPServerIds()
        let repository = MCPRepository(apiClient: settings.chatClient(id: selection.chatID))
        let discovery = ManageMCPDiscoveryUseCase(settings: settings)
        return selection.tools.compactMap { tool in
            guard selection.enabled.contains(tool.id), !selection.failedServers.contains(tool.serverId),
                  !failed.contains(tool.serverId), tool.isInputSchemaSupported else { return nil }
            let key = discovery.permissionKey(for: tool)
            guard settings.getMCPToolConfigurationKey(for: tool.id) == key else { return nil }
            return MCPTool(
                serverId: tool.serverId,
                toolName: tool.prefixedName,
                rawName: tool.name,
                description: tool.description ?? tool.name,
                parameters: MCPTool.toolParameters(from: tool),
                repository: repository,
                inputSchema: tool.inputSchema,
                serverName: tool.serverName,
                permissionKey: key,
                permission: selection.permissions[tool.id] ?? .ask,
                permissionProvider: { settings.getMCPToolPermission(for: key) },
                isEnabled: { settings.getEnabledMCPToolIds().contains(tool.id) },
                isConfigurationCurrent: {
                    allowsServer(tool.serverId) && !settings.getIsMCPDiscoveryFailed()
                        && !settings.getFailedMCPServerIds().contains(tool.serverId)
                        && key == discovery.permissionKey(for: tool)
                        && settings.getMCPToolConfigurationKey(for: tool.id) == key
                }
            )
        }
    }
}
