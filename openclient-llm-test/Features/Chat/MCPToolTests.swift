//
//  MCPToolTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/07/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class MCPToolTests: XCTestCase {
    func test_appleDecision_objectWithAnyOf_keepsCommonAndAlternativeParameters() throws {
        for type in ["", #""type":"object","#] {
            let json = """
            {\(type)"properties":{"searchTerm":{"type":"string"}},"required":["searchTerm"],
             "anyOf":[{"properties":{"pageNumber":{"type":"integer"}},"required":["pageNumber"]},
                      {"properties":{"pageCursor":{"type":"string"}},"required":["pageCursor"]}]}
            """
            let schema = try JSONDecoder().decode(MCPCallValue.self, from: Data(json.utf8))
            let lookup = ToolFunctionDefinition(name: "lookup", description: "", parameters: .init(rawSchema: schema))
            let decision = try AppleChatDecision(tools: [.init(type: "function", function: lookup)])
            let data = try JSONEncoder().encode(decision.schema)
            let encoded = try XCTUnwrap(String(data: data, encoding: .utf8))
            for key in ["searchTerm", "pageNumber", "pageCursor"] {
                XCTAssertTrue(encoded.contains(key), "Missing parameter: \(key)")
            }
        }
    }

    func test_validateForAuthorization_nullableNumericEnum_preservesTypesAndRejectsOtherValues() throws {
        let json = #"""
        {"name":"lookup","inputSchema":{"type":"object","required":["limit"],"properties":{
          "limit":{"anyOf":[{"type":"integer","enum":[1,2]},{"type":"null"}]}
        }}}
        """#
        let info = try JSONDecoder().decode(MCPToolInfo.self, from: Data(json.utf8))
        XCTAssertTrue(info.isInputSchemaSupported)
        let tool = MCPTool(
            serverId: "catalog", toolName: info.prefixedName, rawName: info.name, description: "Retrieve entries",
            parameters: MCPTool.toolParameters(from: info), repository: MockMCPToolRepository(),
            inputSchema: try XCTUnwrap(info.inputSchema)
        )
        XCTAssertNoThrow(try AppleChatDecision(tools: [tool.definition]))
        for value in ["1", "1.0", "2", "null"] {
            XCTAssertNoThrow(try tool.validateForAuthorization(arguments: #"{"limit":\#(value)}"#))
        }
        for value in ["3", "true", #""1""#, "1.5"] {
            XCTAssertThrowsError(try tool.validateForAuthorization(arguments: #"{"limit":\#(value)}"#))
        }
    }

    func test_validateForAuthorization_nullableInteger_rejectsStringAndAllowsNullOrInteger() throws {
        let json = #"""
        {"name":"lookup","inputSchema":{"type":"object","required":["limit"],"properties":{
          "limit":{"anyOf":[{"type":"integer"},{"type":"null"}]}
        }}}
        """#
        let info = try JSONDecoder().decode(MCPToolInfo.self, from: Data(json.utf8))
        let tool = MCPTool(
            serverId: "catalog", toolName: info.prefixedName, rawName: info.name, description: "Retrieve entries",
            parameters: MCPTool.toolParameters(from: info), repository: MockMCPToolRepository(),
            inputSchema: info.inputSchema
        )
        XCTAssertNoThrow(try AppleChatDecision(tools: [tool.definition]))
        XCTAssertNoThrow(try tool.validateForAuthorization(arguments: #"{"limit":0}"#))
        XCTAssertNoThrow(try tool.validateForAuthorization(arguments: #"{"limit":1}"#))
        XCTAssertNoThrow(try tool.validateForAuthorization(arguments: #"{"limit":3}"#))
        XCTAssertNoThrow(try tool.validateForAuthorization(arguments: #"{"limit":null}"#))
        XCTAssertThrowsError(try tool.validateForAuthorization(arguments: #"{"limit":false}"#))
        XCTAssertThrowsError(try tool.validateForAuthorization(arguments: #"{"limit":true}"#))
        XCTAssertThrowsError(try tool.validateForAuthorization(arguments: #"{"limit":"3"}"#))
    }

    func test_execute_validArguments_usesServerIdAndRawToolName() async throws {
        // Given
        let repository = MockMCPToolRepository()
        let tool = MCPTool(
            serverId: "srv-1",
            toolName: "GitHub-search",
            rawName: "search",
            description: "Search",
            parameters: ToolParameters(type: "object", properties: [:], required: []),
            repository: repository,
            permission: .alwaysAllow
        )

        // When
        _ = try await tool.execute(arguments: "{}")

        // Then
        XCTAssertEqual(repository.serverId, "srv-1")
        XCTAssertEqual(repository.toolName, "search")
        XCTAssertEqual(repository.arguments, "{}")
    }

    func test_execute_invalidJSON_doesNotCallRepository() async {
        // Given
        let repository = MockMCPToolRepository()
        let tool = MCPTool(
            serverId: "srv-1",
            toolName: "GitHub-search",
            rawName: "search",
            description: "Search",
            parameters: ToolParameters(type: "object", properties: [:], required: []),
            repository: repository
        )

        // When
        let caughtError: Error?
        do {
            _ = try await tool.execute(arguments: "not-json")
            caughtError = nil
        } catch {
            caughtError = error
        }

        // Then
        XCTAssertEqual(caughtError as? MCPToolError, .invalidArguments)
        XCTAssertNil(repository.serverId)
    }

    func test_execute_missingRequiredArgument_doesNotCallRepository() async {
        // Given
        let schema = MCPJSONSchema(
            type: nil,
            properties: [
                "query": MCPJSONSchema(
                    type: "string",
                    properties: nil,
                    required: nil,
                    description: nil,
                    items: nil,
                    enum: nil
                )
            ],
            required: ["query"],
            description: nil,
            items: nil,
            enum: nil
        )
        let repository = MockMCPToolRepository()
        let tool = MCPTool(
            serverId: "srv-1",
            toolName: "GitHub-search",
            rawName: "search",
            description: "Search",
            parameters: MCPTool.toolParameters(from: schema),
            repository: repository,
            inputSchema: schema
        )

        // When
        let caughtError: Error?
        do {
            _ = try await tool.execute(arguments: "{}")
            caughtError = nil
        } catch {
            caughtError = error
        }

        // Then
        XCTAssertEqual(caughtError as? MCPToolError, .argumentsDoNotMatchSchema)
        XCTAssertNil(repository.serverId)
    }

    func test_execute_configurationChanged_doesNotCallRepository() async {
        // Given
        let repository = MockMCPToolRepository()
        let tool = MCPTool(
            serverId: "srv-1",
            toolName: "GitHub-search",
            rawName: "search",
            description: "Search",
            parameters: ToolParameters(type: "object", properties: [:], required: []),
            repository: repository,
            isConfigurationCurrent: { false }
        )

        // When
        let caughtError: Error?
        do {
            _ = try await tool.execute(arguments: "{}")
            caughtError = nil
        } catch {
            caughtError = error
        }

        // Then
        XCTAssertEqual(caughtError as? MCPToolError, .configurationChanged)
        XCTAssertNil(repository.serverId)
    }

    func test_execute_askPermissionWithoutPermit_doesNotCallRepository() async {
        // Given
        let repository = MockMCPToolRepository()
        let tool = MCPTool(
            serverId: "srv-1",
            toolName: "GitHub-search",
            rawName: "search",
            description: "Search",
            parameters: ToolParameters(type: "object", properties: [:], required: []),
            repository: repository
        )

        // When
        let caughtError: Error?
        do {
            _ = try await tool.execute(arguments: "{}")
            caughtError = nil
        } catch {
            caughtError = error
        }

        // Then
        XCTAssertEqual(caughtError as? MCPToolError, .authorizationChanged)
        XCTAssertNil(repository.serverId)
    }

    func test_execute_additionalPropertyDisallowed_doesNotCallRepository() async {
        // Given
        let schema = MCPJSONSchema(
            type: nil,
            properties: ["query": MCPJSONSchema(
                type: "string",
                properties: nil,
                required: nil,
                description: nil,
                items: nil,
                enum: nil
            )],
            required: ["query"],
            description: nil,
            items: nil,
            enum: nil,
            additionalProperties: .allowed(false)
        )
        let repository = MockMCPToolRepository()
        let tool = MCPTool(
            serverId: "srv-1",
            toolName: "GitHub-search",
            rawName: "search",
            description: "Search",
            parameters: MCPTool.toolParameters(from: schema),
            repository: repository,
            inputSchema: schema,
            permission: .alwaysAllow
        )

        // When
        let caughtError: Error?
        do {
            _ = try await tool.execute(arguments: #"{"query":"Swift","unexpected":true}"#)
            caughtError = nil
        } catch {
            caughtError = error
        }

        // Then
        XCTAssertEqual(caughtError as? MCPToolError, .argumentsDoNotMatchSchema)
        XCTAssertNil(repository.serverId)
    }

    func test_toolParameters_additionalPropertiesFalse_encodesConstraint() throws {
        // Given
        let schema = MCPJSONSchema(
            type: "object",
            properties: [:],
            required: [],
            description: nil,
            items: nil,
            enum: nil,
            additionalProperties: .allowed(false)
        )

        // When
        let data = try JSONEncoder().encode(MCPTool.toolParameters(from: schema))
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))

        // Then
        XCTAssertTrue(json.contains("\"additionalProperties\":false"))
    }

    func test_authorizationMetadata_untrustedControlCharacters_sanitizesDisplayText() {
        // Given
        let tool = MCPTool(
            serverId: "server-id",
            toolName: "Server-tool",
            rawName: "safe\u{202E}evil\nnext",
            description: "Do\u{0000}thing",
            parameters: ToolParameters(type: "object", properties: [:], required: []),
            serverName: "Git\nHub"
        )

        // When
        let metadata = tool.authorizationMetadata

        // Then
        XCTAssertEqual(metadata.displayName, "safeevil next")
        XCTAssertEqual(metadata.serverName, "Git Hub")
        XCTAssertEqual(metadata.toolDescription, "Do thing")
    }

    func test_execute_omittedTypeEnumReceivesNumber_rejectsArguments() async {
        // Given
        let schema = MCPJSONSchema(
            type: "object",
            properties: ["mode": MCPJSONSchema(
                type: nil,
                properties: nil,
                required: nil,
                description: nil,
                items: nil,
                enum: ["read"]
            )],
            required: ["mode"],
            description: nil,
            items: nil,
            enum: nil
        )
        let tool = MCPTool(
            serverId: "server",
            toolName: "tool",
            rawName: "tool",
            description: "Tool",
            parameters: MCPTool.toolParameters(from: schema),
            inputSchema: schema,
            permission: .alwaysAllow
        )

        // When
        let caughtError: Error?
        do {
            _ = try await tool.execute(arguments: #"{"mode":1}"#)
            caughtError = nil
        } catch {
            caughtError = error
        }

        // Then
        XCTAssertEqual(caughtError as? MCPToolError, .argumentsDoNotMatchSchema)
    }

    func test_toolParameters_nestedObjectWithoutType_infersObjectType() {
        // Given
        let nestedSchema = MCPJSONSchema(
            type: nil,
            properties: [:],
            required: [],
            description: nil,
            items: nil,
            enum: nil
        )
        let schema = MCPJSONSchema(
            type: "object",
            properties: ["configuration": nestedSchema],
            required: [],
            description: nil,
            items: nil,
            enum: nil
        )

        // When
        let parameters = MCPTool.toolParameters(from: schema)

        // Then
        XCTAssertEqual(parameters.properties["configuration"]?.type, "object")
    }
}

// Safety: Only used within serialized @MainActor test methods.
private final class MockMCPToolRepository: MCPRepositoryProtocol, @unchecked Sendable {
    private(set) var serverId: String?
    private(set) var toolName: String?
    private(set) var arguments: String?

    func fetchServers() async throws -> [MCPServerInfo] { [] }
    func fetchTools(serverId: String) async throws -> [MCPToolInfo] { [] }

    func executeTool(serverId: String, toolName: String, arguments: String) async throws -> String {
        self.serverId = serverId
        self.toolName = toolName
        self.arguments = arguments
        return "ok"
    }
}
