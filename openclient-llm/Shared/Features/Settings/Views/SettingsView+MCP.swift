//
//  SettingsView+MCP.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/07/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

extension SettingsView {
    func mcpBlock(_ loadedState: SettingsViewModel.LoadedState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            mcpRefreshButton(loadedState)
            IntegrationStatusView(status: loadedState.mcpStatus)
            if !loadedState.isLoadingMCPTools {
                mcpServerRows(loadedState)
            }
        }
    }

    @ViewBuilder
    func mcpServerRows(_ loadedState: SettingsViewModel.LoadedState) -> some View {
        if !loadedState.availableMCPServers.isEmpty {
            ForEach(loadedState.availableMCPServers) { server in
                let serverTools = loadedState.toolsForServer(server.serverId)
                let isServerAvailable = !loadedState.failedMCPServerIds.contains(server.serverId)
                let enabled = serverTools.filter {
                    isServerAvailable && $0.isInputSchemaSupported
                        && loadedState.enabledMCPToolIds.contains($0.id)
                }.count
                Button {
                    mcpServerSheet = server
                } label: {
                    serverRowLabel(
                        server: server,
                        enabled: enabled,
                        total: serverTools.count,
                        isAvailable: isServerAvailable,
                        isCatalogUnavailable: loadedState.isMCPCatalogUnavailable
                    )
                    .integrationActionLabel()
                }
                .buttonStyle(.plain)
            }
        }
    }

    func mcpToolSheet(
        server: MCPServerInfo,
        loadedState: SettingsViewModel.LoadedState
    ) -> some View {
        AppSheet(
            title: Text(verbatim: server.displayName),
            isRefreshing: loadedState.isLoadingMCPTools,
            onRefresh: {
                mcpServerSheet = nil
                viewModel.send(.fetchMCPToolsTapped)
            },
            content: {
                let tools = loadedState.toolsForServer(server.serverId)
                serverToolListView(server: server, tools: tools, loadedState: loadedState)
            }
        )
    }

    func serverRowLabel(
        server: MCPServerInfo, enabled: Int, total: Int, isAvailable: Bool, isCatalogUnavailable: Bool
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(server.displayName)
                    .font(.headline)
                if let description = server.displayDescription {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if isAvailable {
                Text("\(enabled)/\(total)")
                    .accessibilityLabel(Text("\(enabled) of \(total) tools enabled"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if isCatalogUnavailable {
                Label("Unavailable", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Label(String(localized: "Unavailable"), systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
    }

    func mcpRefreshButton(_ loadedState: SettingsViewModel.LoadedState) -> some View {
        Button {
            viewModel.send(.fetchMCPToolsTapped)
        } label: {
            Label(
                loadedState.availableMCPServers.isEmpty
                    ? String(localized: "Load MCP Servers")
                    : String(localized: "Refresh MCP Servers"),
                systemImage: "arrow.clockwise"
            )
            .fixedSize(horizontal: false, vertical: true)
            .integrationActionLabel()
        }
        #if os(macOS)
        .buttonStyle(.bordered)
        #else
        .buttonStyle(.plain)
        #endif
        .disabled(loadedState.isLoadingMCPTools || loadedState.integrationServer == .unconfigured)
    }

    @ViewBuilder
    func serverToolListView(
        server: MCPServerInfo,
        tools: [MCPToolInfo],
        loadedState: SettingsViewModel.LoadedState
    ) -> some View {
        let catalog = loadedState.mcpEditCatalog
        MCPServerToolsView(
            tools: tools,
            isServerAvailable: !loadedState.failedMCPServerIds.contains(server.serverId),
            isCatalogUnavailable: loadedState.isMCPCatalogUnavailable,
            enabledToolIds: loadedState.enabledMCPToolIds,
            permissions: loadedState.mcpToolPermissions,
            onToolsEnabledChanged: { ids, enabled in
                viewModel.send(.mcpToolsToggled(toolIds: ids, enabled: enabled, catalog: catalog))
            },
            onPermissionsChanged: { ids, permission in
                viewModel.send(.mcpToolsPermissionChanged(toolIds: ids, permission: permission, catalog: catalog))
            },
            onRetry: {
                mcpServerSheet = nil
                viewModel.send(.fetchMCPToolsTapped)
            }
        )
    }
}

extension SettingsViewModel.LoadedState {
    func toolsForServer(_ serverId: String) -> [MCPToolInfo] {
        availableMCPTools.filter { $0.serverId == serverId }
    }
}
