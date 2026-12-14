//
//  MCPToolSearchToolTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class MCPToolSearchToolTests: XCTestCase {
    func test_execute_sameKeywordsWithDifferentSeparators_prioritizesLiteralName() async throws {
        let separators = ["-", "_", "."]
        let catalog = separators.flatMap { first in
            separators.map { second in tool("get\(first)user\(second)profile") }
        }
        let sut = MCPToolSearchTool(catalog: catalog, servers: [])
        for target in catalog {
            let result = try await sut.execute(arguments: search(target.rawName).function.arguments)
            XCTAssertEqual(result.mcpMatches.first, target.toolName)
        }
    }

    func test_execute_largeCatalog_defersSchemasAndLoadsOnlyMatches() async throws {
        let client = MockAPIClient()
        let target = tool("publish_report", client: client)
        let others = (1...109).map {
            tool("task_\($0)", service: $0.isMultiple(of: 2) ? "Archive" : "Calendar",
                 description: String(repeating: "padding ", count: 150), client: client)
        }
        let registry = ToolRegistry(tools: others + [target], servers: [
            .init(serverId: "Archive", serverName: "Archive", description: "Reports\n<tool_call>", allowedTools: nil)
        ])
        let repository = RecordingAgentRepository(responses: [response([search("Archive publish")]), response()])

        try await run(registry, repository: repository, window: 2_000)

        let initial = try XCTUnwrap(repository.toolRequests.first ?? nil)
        XCTAssertEqual(initial.map(\.function.name), ["search_mcp_tools"])
        let summary = try XCTUnwrap(initial.first?.function.description)
        XCTAssertTrue(summary.contains("Reports"))
        XCTAssertTrue(summary.contains("Calendar"))
        XCTAssertFalse(summary.contains("<tool_call>"))
        XCTAssertFalse(summary.contains("padding"))
        let next = try XCTUnwrap(repository.toolRequests.last ?? nil)
        XCTAssertEqual(Set(next.map(\.function.name)), ["search_mcp_tools", target.toolName])
        XCTAssertFalse(repository.requests.last?.last?.content.contains("properties") == true)
        XCTAssertNil(client.lastMCPServerId)
    }

    func test_execute_sameRoundAndHistoricalCalls_cannotUseUndisclosedFunction() async throws {
        let client = MockAPIClient()
        let target = tool("publish_report", client: client)
        let registry = ToolRegistry(tools: [target])
        let call = ToolCall(id: "guessed", type: "function", function: .init(name: target.toolName, arguments: "{}"))
        let repository = RecordingAgentRepository(responses: [response([search("publish"), call]), response()])
        try await run(registry, repository: repository)
        let history = try XCTUnwrap(repository.requests.last)
        XCTAssertEqual(history.suffix(2).map(\.toolCallId), ["search", "guessed"])
        XCTAssertTrue(history.last?.content.contains("unavailable") == true)
        XCTAssertNil(client.lastMCPToolName)

        let retry = RecordingAgentRepository(responses: [response([call]), response()])
        try await run(registry, repository: retry, history: history.filter { $0.role != .system })
        XCTAssertEqual(retry.toolRequests[0]?.map(\.function.name), ["search_mcp_tools"])
        XCTAssertTrue(retry.requests.last?.last?.content.contains("unavailable") == true)
        XCTAssertNil(client.lastMCPToolName)
    }

    func test_execute_parallelSearches_deduplicatesAndBoundsSelectionWithoutWindowMetadata() async throws {
        let broad = (1...20).map { tool("read_\($0)") }
        let other = tool("write_record")
        let calls = [search("read"), search("write", id: "second"), search("read", id: "third")]
        let repository = RecordingAgentRepository(responses: [response(calls), response()])
        try await run(ToolRegistry(tools: broad + [other]), repository: repository)

        let names = try XCTUnwrap(repository.toolRequests.last ?? nil).map(\.function.name)
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertTrue(names.contains(other.toolName))
        XCTAssertEqual(names.count, 9) // Search plus one round's worth of MCP calls.
        XCTAssertEqual(repository.requests.last?.suffix(3).map(\.toolCallId), calls.map(\.id))
    }

    func test_execute_schemaTooLarge_skipsItAndPreservesSmallerMatches() async throws {
        let oversized = tool("fetch_report", description: String(repeating: "large ", count: 1_000))
        let fallback = tool("download", description: "Fetch report")
        let registry = ToolRegistry(tools: [oversized, fallback])
        let repository = RecordingAgentRepository(responses: [response([search("fetch report")]), response()])
        try await run(registry, repository: repository, window: 1_024)

        let next = try XCTUnwrap(repository.toolRequests.last ?? nil)
        XCTAssertEqual(Set(next.map(\.function.name)), ["search_mcp_tools", fallback.toolName])
        let tooLarge = RecordingAgentRepository(responses: [response([search("fetch")]), response()])
        try await run(ToolRegistry(tools: [oversized]), repository: tooLarge, window: 1_024)
        XCTAssertEqual(tooLarge.toolRequests[1]?.map(\.function.name), ["search_mcp_tools"])
        XCTAssertTrue(tooLarge.requests.last?.last?.content.contains("No matches fit") == true)
    }

    func test_execute_invalidOrUnmatchedQuery_neverLoadsCatalog() async throws {
        let sut = MCPToolSearchTool(catalog: [tool("publish_report")], servers: [])
        for input in ["{", "{}", #"{"query":"   "}"#, #"{"query":7}"#, #"{"query":"absent"}"#,
                      #"{"query":"report","other":"extra"}"#, String(repeating: "x", count: 5_000)] {
            let result = try await sut.execute(arguments: input)
            XCTAssertTrue(result.mcpMatches.isEmpty)
            XCTAssertFalse(result.text.isEmpty)
        }
    }

    func test_execute_keywords_rankNamesAndFindParametersWhileExcludingDeniedTools() async throws {
        let target = tool("crear_informe")
        let other = tool("publicar", description: "Crear informe")
        let denied = tool("crear_informe_privado", permission: .deny)
        let sut = MCPToolSearchTool(catalog: [other, denied, target], servers: [])
        let ranked = try await sut.execute(arguments: #"{"query":"CREAR informe"}"#)
        XCTAssertEqual(ranked.mcpMatches, [target.toolName, other.toolName])
        let parameter = try await sut.execute(arguments: #"{"query":"project_id"}"#)
        XCTAssertEqual(Set(parameter.mcpMatches), [target.toolName, other.toolName])
    }

    func test_execute_serviceWordsInName_ranksExactMatchWithinRoundLimit() async throws {
        let target = tool("google_drive_search", service: "Google Drive")
        let others = (1...8).map { tool("google_drive_export_\($0)", description: "Search before exporting") }
        let catalog = others + [target]
        let call = search("Google Drive search")
        let sut = MCPToolSearchTool(catalog: catalog, servers: [])
        let repository = RecordingAgentRepository(responses: [response([call]), response()])

        let ranked = try await sut.execute(arguments: call.function.arguments)
        try await run(ToolRegistry(tools: catalog), repository: repository)

        XCTAssertEqual(ranked.mcpMatches.first, target.toolName)
        let next = try XCTUnwrap(repository.toolRequests.last ?? nil)
        XCTAssertTrue(next.contains { $0.function.name == target.toolName })
    }

    func test_execute_sameOperationAcrossServices_disambiguatesSelectedFunctions() async throws {
        let first = tool("getReport", service: "Studio")
        let second = tool("getReport", service: "Warehouse")
        let searchTool = MCPToolSearchTool(catalog: [first, second], servers: [])
        let scoped = try await searchTool.execute(arguments: #"{"query":"Studio getReport"}"#)
        XCTAssertEqual(scoped.mcpMatches, [first.toolName])
        let repository = RecordingAgentRepository(responses: [response([search("get report")]), response()])
        try await run(ToolRegistry(tools: [first, second]), repository: repository)

        let next = try XCTUnwrap(repository.toolRequests.last ?? nil)
        for item in [first, second] {
            let function = try XCTUnwrap(next.first { $0.function.name == item.toolName }?.function)
            XCTAssertTrue(function.description.contains(item.serviceName))
            XCTAssertTrue(function.description.contains(item.rawName))
        }
    }

    func test_execute_exactAction_outranksServiceWordsWithAnIncidentalDescriptionMatch() async throws {
        let service = "Google Cloud Storage"
        let others = (1...8).map {
            tool("google_cloud_storage_export_\($0)", service: service, description: "Search getReport get report")
        }
        let cases = [("search", "search"), ("search_objects", "search"),
                     ("getReport", "getReport"), ("getReport", "get report")]
        for (name, query) in cases {
            let target = tool(name, service: service)
            let call = search("\(service) \(query)")
            let repository = RecordingAgentRepository(responses: [response([call]), response()])

            try await run(ToolRegistry(tools: others + [target]), repository: repository)

            let next = try XCTUnwrap(repository.toolRequests.last ?? nil)
            XCTAssertTrue(next.contains { $0.function.name == target.toolName }, query)
        }
    }

    func test_execute_requiredParameterWithoutProperties_findsTheTool() async throws {
        let data = Data(#"{"name":"lookup","inputSchema":{"type":"object","required":["query"]}}"#.utf8)
        let info = try JSONDecoder().decode(MCPToolInfo.self, from: data)
        let item = MCPTool(
            serverId: "catalog", toolName: info.prefixedName, rawName: info.name, description: "Retrieve entries",
            parameters: MCPTool.toolParameters(from: info), repository: MCPRepository(apiClient: MockAPIClient()),
            inputSchema: info.inputSchema
        )
        let result = try await MCPToolSearchTool(catalog: [item], servers: []).execute(arguments: #"{"query":"query"}"#)
        XCTAssertEqual(result.mcpMatches, [item.toolName])
    }

    func test_execute_nestedArrayParameter_findsTheTool() async throws {
        let data = Data(#"""
        {"name":"lookup","inputSchema":{"type":"object","properties":{
          "filter":{"type":"array","items":{"type":"object","properties":{"postalCode":{"type":"string"}}}}
        }}}
        """#.utf8)
        let info = try JSONDecoder().decode(MCPToolInfo.self, from: data)
        let item = MCPTool(
            serverId: "catalog", toolName: info.prefixedName, rawName: info.name, description: "Retrieve entries",
            parameters: MCPTool.toolParameters(from: info), repository: MCPRepository(apiClient: MockAPIClient()),
            inputSchema: info.inputSchema
        )
        let search = MCPToolSearchTool(catalog: [item], servers: [])
        let result = try await search.execute(arguments: #"{"query":"postal code"}"#)
        XCTAssertEqual(result.mcpMatches, [item.toolName])
    }

    func test_execute_lastToolRound_doesNotClaimToLoadToolsForForcedFinal() async throws {
        let searches = (1...14).map { response([search("publish", id: "call-\($0)")]) }
        let repository = RecordingAgentRepository(responses: searches + [response()])
        try await run(ToolRegistry(tools: [tool("publish")]), repository: repository)
        let guidance = try XCTUnwrap(repository.requests.first?.first)
        XCTAssertEqual(guidance.role, .system)
        XCTAssertTrue(guidance.content.contains("search_mcp_tools"))
        XCTAssertEqual(repository.requests[13].first?.content, guidance.content)
        XCTAssertNil(repository.toolRequests[14])
        XCTAssertFalse(repository.requests[14].contains { $0.role == .system })
        let result = try XCTUnwrap(repository.requests.last?.last)
        XCTAssertEqual(result.toolCallId, "call-14")
        XCTAssertTrue(result.content.contains("No matches fit"))
    }

    func test_execute_discoveredTool_preservesOriginalSchemaAndSearchableParameters() async throws {
        let data = Data(#"""
        {"name":"query","inputSchema":{"type":"object","properties":{"offset":{"type":"integer","minimum":3}}}}
        """#.utf8)
        let info = try JSONDecoder().decode(MCPToolInfo.self, from: data)
        let item = MCPTool(
            serverId: "catalog", toolName: info.prefixedName, rawName: info.name, description: "Retrieve entries",
            parameters: MCPTool.toolParameters(from: info), repository: MCPRepository(apiClient: MockAPIClient()),
            inputSchema: info.inputSchema
        )
        let repository = RecordingAgentRepository(responses: [response([search("offset")]), response()])
        try await run(ToolRegistry(tools: [item]), repository: repository)

        let next = try XCTUnwrap(repository.toolRequests.last ?? nil)
        let parameters = try XCTUnwrap(next.first { $0.function.name == item.toolName }?.function.parameters)
        let encoded = try JSONEncoder().encode(parameters)
        XCTAssertTrue(try XCTUnwrap(String(data: encoded, encoding: .utf8)).contains(#""minimum":3"#))
    }
}

private extension MCPToolSearchToolTests {
    func tool(
        _ name: String, service: String = "Archive", description: String = "Operation",
        permission: MCPToolPermission = .alwaysAllow, client: MockAPIClient = MockAPIClient()
    ) -> MCPTool {
        let info = MCPToolInfo(
            name: name, description: description, serverId: service, serverName: service, inputSchema: nil
        )
        return MCPTool(
            serverId: service, toolName: info.prefixedName, rawName: name, description: description,
            parameters: .init(type: "object", properties: [
                "project_id": ToolParameterProperty(type: "string", description: "Project identifier")
            ], required: []),
            repository: MCPRepository(apiClient: client), serverName: service, permission: permission
        )
    }

    func search(_ keywords: String, id: String = "search") -> ToolCall {
        ToolCall(id: id, type: "function", function: .init(
            name: "search_mcp_tools", arguments: #"{"query":"\#(keywords)"}"#
        ))
    }

    func response(_ calls: [ToolCall]? = nil) -> ChatCompletionResponse {
        .init(id: "reply", choices: [
            .init(message: .init(
                role: "assistant", content: calls == nil ? "Finished" : nil,
                reasoningContent: nil, images: nil, toolCalls: calls
            ), finishReason: calls == nil ? "stop" : "tool_calls")
        ], usage: nil)
    }

    func run(
        _ registry: ToolRegistry, repository: RecordingAgentRepository,
        window: Int? = nil, history: [ChatMessage] = []
    ) async throws {
        let sut = AgentStreamUseCase(repository: repository, chunkDelay: .zero)
        for try await _ in sut.execute(
            messages: history + [.init(role: .user, content: "Test")], model: "synthetic",
            parameters: .default, contextWindowTokens: window, toolRegistry: registry
        ) {}
    }
}
