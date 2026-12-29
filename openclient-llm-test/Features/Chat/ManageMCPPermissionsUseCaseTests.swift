//
//  ManageMCPPermissionsUseCaseTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ManageMCPPermissionsUseCaseTests: XCTestCase {
    private let settings = MockSettingsManager()
    private let tool = MCPToolInfo(name: "read", description: nil, serverId: "a", serverName: "A", inputSchema: nil)
    private var discovery: ManageMCPDiscoveryUseCase { .init(settings: settings) }
    private var sut: ManageMCPPermissionsUseCase { .init(settings: settings, discovery: discovery) }

    func test_edit_otherWindowReplacesSchema_rejectsBothEditsBeforeNotification() throws {
        let catalog = try publish([tool])
        let replacement = MCPToolInfo(
            name: tool.name, description: tool.description, serverId: tool.serverId, serverName: tool.serverName,
            inputSchema: MCPJSONSchema(
                type: "object", properties: [:], required: nil, description: nil, items: nil, enum: nil
            )
        )
        let current = try publish([replacement])
        XCTAssertEqual(tool.id, replacement.id)
        XCTAssertEqual(catalog.scope, current.scope)

        assertRejected(catalog)

        XCTAssertEqual(sut.setPermission(.alwaysAllow, for: [tool.id], in: current), [tool.id])
        XCTAssertEqual(settings.mcpToolPermissions, [discovery.permissionKey(for: replacement): .alwaysAllow])
    }

    func test_edit_otherWindowPublishesIdenticalCatalog_acceptsBothEdits() throws {
        let catalog = try publish([tool])
        let newer = try publish([tool])
        XCTAssertGreaterThan(newer.revision, catalog.revision)

        XCTAssertEqual(sut.setEnabled(true, for: [tool.id], in: catalog), [tool.id])
        XCTAssertEqual(sut.setPermission(.deny, for: [tool.id], in: catalog), [tool.id])
        XCTAssertEqual(settings.enabledMCPToolWriteCount, 1)
        XCTAssertEqual(settings.mcpPermissionBatchWriteCount, 1)
    }

    func test_edit_otherWindowRemovesTool_rejectsBothEdits() throws {
        let catalog = try publish([tool])
        _ = try publish([])
        XCTAssertNil(settings.mcpToolConfigurationKeys[tool.id])

        assertRejected(catalog)
    }

    func test_edit_otherWindowPublishesFailure_rejectsEditsDespiteRetainedKey() throws {
        let catalog = try publish([tool])
        let failure = MCPDiscoveryResult(servers: [], tools: [], errorMessage: "Offline")
        XCTAssertTrue(discovery.publishFailure(failure, revision: discovery.begin()))
        XCTAssertEqual(settings.mcpToolConfigurationKeys[tool.id], discovery.permissionKey(for: tool))

        assertRejected(catalog)
    }

    func test_edit_otherWindowPublishesPartialFailure_onlyEditsAvailableTools() throws {
        let other = MCPToolInfo(name: "write", description: nil, serverId: "b", serverName: "B", inputSchema: nil)
        let catalog = try publish([tool, other])
        _ = try publish([other], failed: [tool])
        XCTAssertEqual(settings.mcpToolConfigurationKeys[tool.id], discovery.permissionKey(for: tool))
        let ids = [tool.id, other.id]

        XCTAssertEqual(sut.setEnabled(true, for: ids, in: catalog), [other.id])
        XCTAssertEqual(sut.setPermission(.alwaysAllow, for: ids, in: catalog), [other.id])

        XCTAssertEqual(settings.enabledMCPToolIds, [other.id])
        XCTAssertEqual(settings.mcpToolPermissions, [discovery.permissionKey(for: other): .alwaysAllow])
        XCTAssertEqual(settings.enabledMCPToolWriteCount, 1)
        XCTAssertEqual(settings.mcpPermissionBatchWriteCount, 1)
    }

    private func assertRejected(_ catalog: MCPToolEditCatalog, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(sut.setEnabled(true, for: [tool.id], in: catalog), file: file, line: line)
        XCTAssertTrue(sut.setPermission(.alwaysAllow, for: [tool.id], in: catalog).isEmpty, file: file, line: line)
        XCTAssertEqual(settings.enabledMCPToolWriteCount, 0, file: file, line: line)
        XCTAssertEqual(settings.mcpPermissionBatchWriteCount, 0, file: file, line: line)
    }

    private func publish(_ tools: [MCPToolInfo], failed: [MCPToolInfo] = []) throws -> MCPToolEditCatalog {
        let servers = (tools + failed).map {
            MCPServerInfo(serverId: $0.serverId, serverName: $0.serverName, description: nil, allowedTools: nil)
        }
        let result = MCPDiscoveryResult(
            servers: servers, tools: tools, failedServerIds: Set(failed.map(\.serverId))
        )
        let revision = discovery.begin()
        let published = try XCTUnwrap(discovery.publish(result, previous: [], revision: revision))
        return MCPToolEditCatalog(
            scope: discovery.scope, revision: revision, tools: published.tools, failedServers: result.failedServerIds
        )
    }
}
