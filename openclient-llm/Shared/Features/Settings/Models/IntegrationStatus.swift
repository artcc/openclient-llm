//
//  IntegrationStatus.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 02/01/2027.
//  Copyright © 2027 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

enum IntegrationServer {
    case unconfigured
    case configured
    case storageUnavailable
}

enum IntegrationStatus: Equatable {
    case loading(String)
    case information(String)
    case available(String)
    case error(String)

    enum Feature {
        case webSearch
        case skills
        case mcp

        var unavailableMessage: String {
            switch self {
            case .webSearch: String(localized: "Web search is unavailable on this server.")
            case .skills: String(localized: "Skills Hub is unavailable on this server.")
            case .mcp: String(localized: "MCP is unavailable on this server.")
            }
        }

        var failureMessage: String {
            switch self {
            case .webSearch: String(localized: "Web search tools could not be loaded.")
            case .skills: String(localized: "Skills could not be loaded. Try again.")
            case .mcp: String(localized: "MCP servers could not be loaded.")
            }
        }
    }

    static func discovery(_ failure: IntegrationDiscoveryFailure, for feature: Feature) -> Self {
        switch failure {
        case .unavailable:
            .information(feature.unavailableMessage)
        case .authentication:
            .error(String(localized: "Check the server’s API key."))
        case .accessDenied:
            .error(String(localized: "You don’t have permission to use this feature."))
        case .connection:
            .error(String(localized: "Could not connect to the server."))
        case .rateLimited:
            .error(String(localized: "Too many requests. Please try again later."))
        case .other:
            .error(feature.failureMessage)
        }
    }
}

extension SettingsViewModel.LoadedState {
    var searchToolsError: IntegrationStatus? {
        if integrationServer == .storageUnavailable {
            return .error(String(localized: "Loading search tools requires access to secure storage."))
        }
        return searchDiscoveryFailure.map { .discovery($0, for: .webSearch) }
    }

    var webSearchStatus: IntegrationStatus {
        if integrationServer == .unconfigured {
            return .information(String(localized: "Configure a server to use web search."))
        }
        if isLoadingSearchTools { return .loading(String(localized: "Loading web search tools...")) }
        if let searchToolsError { return searchToolsError }
        if !availableSearchTools.isEmpty {
            return .available(String(localized: "Available search tools: \(availableSearchTools.count)"))
        }
        return .information(hasLoadedSearchTools
                            ? String(localized: "No search tools are configured.")
                            : String(localized: "No search tools loaded."))
    }

    func skillsStatus(_ skills: SkillCatalog) -> IntegrationStatus {
        if integrationServer == .storageUnavailable {
            return .error(String(localized: "Skills require access to secure storage."))
        }
        if integrationServer == .unconfigured {
            return .information(String(localized: "Configure a server to load skills."))
        }
        if skills.isLoading { return .loading(String(localized: "Loading skills...")) }
        if let failure = skills.discoveryFailure { return .discovery(failure, for: .skills) }
        if let message = skills.errorMessage { return .error(message) }
        if skills.scope.isEmpty { return .information(String(localized: "No skills loaded.")) }
        let total = skills.items.count(where: \.isPortable)
        if total == 0 { return .information(String(localized: "No skills are available to enable.")) }
        let enabled = skills.enabled.count
        return .available(total == 1
                          ? String(localized: "\(enabled) of 1 skill enabled.")
                          : String(localized: "\(enabled) of \(total) skills enabled."))
    }

    var mcpToolsError: IntegrationStatus? {
        if integrationServer == .storageUnavailable {
            return .error(String(localized: "MCP permissions require access to secure storage."))
        }
        return mcpDiscoveryIssue
    }

    var mcpStatus: IntegrationStatus {
        if integrationServer == .unconfigured {
            return .information(String(localized: "Configure a server to load MCP servers."))
        }
        if isLoadingMCPTools { return .loading(String(localized: "Loading MCP servers...")) }
        if let mcpToolsError { return mcpToolsError }
        guard !availableMCPServers.isEmpty else {
            return .information(mcpDiscoveryRevision == 0
                                ? String(localized: "No MCP servers loaded.")
                                : String(localized: "No MCP servers are configured."))
        }
        let count = availableMCPServers.count { !failedMCPServerIds.contains($0.serverId) }
        guard count > 0 else { return .error(String(localized: "MCP servers unavailable")) }
        let servers = String(localized: "Available MCP servers: \(count)")
        let tools = availableMCPTools.filter {
            $0.isInputSchemaSupported && !failedMCPServerIds.contains($0.serverId)
        }
        guard !tools.isEmpty else { return .available(servers) }
        let enabled = tools.count { enabledMCPToolIds.contains($0.id) }
        let summary = tools.count == 1
            ? String(localized: "\(enabled) of 1 tool enabled.")
            : String(localized: "\(enabled) of \(tools.count) tools enabled.")
        return .available("\(servers)\n\(summary)")
    }

    var isMCPCatalogUnavailable: Bool {
        if case .information = mcpToolsError { return true }
        return false
    }
}
