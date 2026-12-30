//
//  AgentStreamUseCaseSkillsTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class AgentStreamUseCaseSkillsTests: XCTestCase {
    func test_execute_streamedSkillSearch_keepsArgumentsAndResultsOnlyInModelRequest() async throws {
        let client = MockAPIClient()
        client.streamResponses = try [
            [
                AgentStreamingFixture.chunk(calls: [
                    AgentStreamingFixture.call(id: "lookup", name: "search_skills", arguments: "{")
                ]),
                AgentStreamingFixture.chunk(calls: [
                    AgentStreamingFixture.call(arguments: #""query":"writer"}"#)
                ], finish: "tool_calls")
            ],
            [AgentStreamingFixture.chunk(content: "Done", finish: "stop")]
        ]
        let repository = ChatRepository(apiClient: client, attachmentRepository: MockAttachmentRepository())
        let sut = AgentStreamUseCase(repository: repository, chunkDelay: .zero)
        var saved: [ChatMessage] = []
        var tokens: [String] = []

        for try await event in sut.execute(
            messages: [.init(role: .user, content: "Test")], model: "test",
            parameters: .default, toolRegistry: makeRegistry(SkillLoader())
        ) {
            switch event {
            case .token(let token): tokens.append(token)
            case .transcriptAppended(let messages): saved += messages
            case .toolCallCompleted(_, let text, _): XCTAssertFalse(text.contains("private description"))
            default: break
            }
        }

        XCTAssertEqual(tokens, ["Done"])
        let request = try XCTUnwrap(client.lastStreamBody as? ChatCompletionRequest)
        let arguments = request.messages.dropLast().last?.toolCalls?.first?.function.arguments
        XCTAssertEqual(arguments, #"{"query":"writer"}"#)
        guard case .text(let content) = request.messages.last?.content else { return XCTFail("Missing tool result") }
        XCTAssertTrue(content.contains("private description"))
        XCTAssertEqual(saved.first?.toolCalls?.first?.function.arguments, "{}")
        XCTAssertFalse(saved.contains { $0.content.contains("private description") })
    }

    func test_execute_parallelAndRepeatedCalls_onlyGrantAccessOnFollowingRounds() async throws {
        // Given
        let run = SkillLoader()
        let registry = makeRegistry(run)
        let rounds = [
            [search, activate("early")],
            [activate("activate"), activate("duplicate"), read("early-read"),
             call("other-search", "search_skills", #"{"query":"other"}"#), activate("unknown", name: "other")],
            [read("read"), read("duplicate-read"), read("unknown-file", path: "../secret.txt")],
            [activate("repeat"), read("repeat-read")]
        ]

        // When
        let result = try await execute(registry, rounds: rounds)

        // Then
        XCTAssertEqual(result.names(0), ["search_skills"])
        XCTAssertEqual(result.names(1), ["search_skills", "activate_skill"])
        XCTAssertEqual(result.names(2), ["search_skills", "activate_skill", "read_skill_resource"])
        XCTAssertEqual(run.activations, ["writer"])
        XCTAssertEqual(run.reads, ["notes.md"])
        XCTAssertTrue(result.text("early").contains("unavailable"))
        XCTAssertTrue(result.text("early-read").contains("unavailable"))
        XCTAssertTrue(result.text("unknown").contains("Invalid"))
        XCTAssertTrue(result.text("unknown-file").contains("Invalid"))
        XCTAssertTrue(result.text("duplicate").contains("Duplicate"))
        XCTAssertTrue(result.text("repeat-read").contains("already read"))
        XCTAssertTrue(result.text("search").contains("private description"))
        XCTAssertTrue(result.text("activate").contains(run.instructions))
        XCTAssertTrue(result.text("activate").contains("notes.md"))
        XCTAssertTrue(result.text("read").contains(run.resource))
        XCTAssertEqual(result.checkpoint.compactMap(\.toolCallId), rounds.flatMap { $0.map(\.id) })
        XCTAssertTrue(result.checkpoint.flatMap { $0.toolCalls ?? [] }.allSatisfy { $0.function.arguments == "{}" })
        let saved = try XCTUnwrap(String(data: JSONEncoder().encode(result.checkpoint), encoding: .utf8))
        for value in ["writer", "private description", "notes.md", run.instructions, run.resource, "provisional"] {
            XCTAssertFalse(saved.contains(value))
        }
        XCTAssertEqual(registry.definitions.map(\.function.name), ["search_skills"])
    }

    func test_execute_newRunWithHistory_cannotRecoverCandidatesOrActiveResources() async throws {
        let run = SkillLoader()
        let registry = makeRegistry(run)
        let previous = try await execute(registry, rounds: [[search], [activate("first")]])

        let retry = try await execute(
            registry, rounds: [[activate("guess"), read("guess-file")]], history: previous.checkpoint
        )

        XCTAssertEqual(retry.names(0), ["search_skills"])
        XCTAssertEqual(run.activations, ["writer"])
        XCTAssertTrue(run.reads.isEmpty)
        XCTAssertTrue(retry.text("guess").contains("unavailable"))
    }

    func test_execute_builtinAfterActivation_dropsProvisionalTextAndKeepsBuiltinResult() async throws {
        let registry = makeRegistry(SkillLoader(), tools: [GetCurrentDatetimeTool()])
        let date = call("date", "get_current_datetime", "{}")
        let result = try await execute(registry, rounds: [[search], [activate("load")], [date]])
        XCTAssertFalse(result.checkpoint.contains { $0.content.contains("provisional") })
        XCTAssertEqual(result.checkpoint.last?.toolCallId, "date")
        XCTAssertEqual(result.checkpoint.last?.content, result.text("date"))
    }

    func test_execute_unadvertisedCallWithTightBudget_retainsMatchingError() async throws {
        let result = try await execute(
            ToolRegistry(tools: []), rounds: [[call("x", "search_skills", "{}")]], window: 67
        )
        XCTAssertFalse(result.text("x").isEmpty)
        XCTAssertEqual(result.checkpoint.last?.toolCallId, "x")
    }

    func test_applySkillResults_onlyMarkerFits_doesNotConsumeRead() throws {
        let run = SkillLoader()
        var registry = makeRegistry(run, manual: [run.package])
        let name = "read_skill_resource"
        let result = ToolCallResult(
            toolCallId: "id", toolName: name,
            executionResult: ToolExecutionResult(
                text: "",
                skillResult: .resource(skill: "writer", path: "notes.md", text: String(repeating: "é", count: 99))
            )
        )
        var messages = [
            ChatMessage(role: .assistant, content: ""),
            ChatMessage(role: .tool, content: "", toolCallId: "id", toolName: name)
        ]
        let budget = ContextWindowBuilder().estimatedInputTokens(
            messages: messages, systemPrompt: "", tools: registry.definitions
        ) + 20
        let sut = AgentStreamUseCase(repository: RecordingAgentRepository(responses: []))
        try sut.applySkillResults([result], to: &messages, registry: &registry, budget: budget, isFinal: false)
        XCTAssertEqual(messages.last?.content, SkillTool.insufficientContext)
        XCTAssertEqual(registry.skillState?.reads, [])
    }

    func test_execute_manualActivation_allowsOnlyExactListedResourcesOnFirstRound() async throws {
        let run = SkillLoader()
        run.paths = ["résumé.md"]
        run.resource = String(repeating: "long \"resource\" \n", count: 2_000)
        let registry = makeRegistry(run, manual: [run.package])

        let result = try await execute(registry, rounds: [[
            read("alias", path: "re\u{301}sume\u{301}.md"), read("file", path: "résumé.md")
        ]], window: 1_200)

        XCTAssertEqual(result.names(0), ["search_skills", "read_skill_resource"])
        XCTAssertEqual(result.repository.requests.first?.map(\.role), [.system, .user])
        XCTAssertTrue(result.repository.requests.first?.first?.content.contains("search_skills") == true)
        XCTAssertTrue(run.activations.isEmpty)
        XCTAssertEqual(run.reads, ["résumé.md"])
        XCTAssertTrue(result.text("alias").contains("Invalid"))
        let payload = try JSONDecoder().decode([String: String].self, from: Data(result.text("file").utf8))
        XCTAssertTrue(payload["untrustedExternalToolResult"]?.hasSuffix("[Tool result truncated]") == true)
        assertFits(result, window: 1_200)
    }

    func test_execute_invalidOrOversizedSearchArguments_neverAuthorizeActivation() async throws {
        let run = SkillLoader()
        let inputs = [
            "{", "{}", #"{"query":7}"#, #"{"query":"   "}"#, #"{"query":"writer","extra":"data"}"#,
            #"{"query":"writer"}"# + String(repeating: " ", count: 4_096), #"{"query":"unmatched"}"#
        ]
        let calls = inputs.enumerated().map { call("query-\($0.offset)", "search_skills", $0.element) }

        let result = try await execute(makeRegistry(run), rounds: [calls, [activate("guess")]])

        XCTAssertEqual(result.names(1), ["search_skills"])
        XCTAssertTrue(calls.allSatisfy { !result.text($0.id).isEmpty })
        XCTAssertTrue(run.activations.isEmpty)
    }

    func test_execute_oversizedInstructions_doesNotExposePartialContentOrAuthorizeReads() async throws {
        let run = SkillLoader()
        run.instructions = String(repeating: "untrusted instruction ", count: 200)

        let result = try await execute(
            makeRegistry(run), rounds: [[search], [activate("load")], [read("file")]], window: 1_200
        )

        XCTAssertTrue(result.text("load").contains("Insufficient"))
        XCTAssertFalse(result.text("load").contains("untrusted instruction"))
        XCTAssertFalse(result.names(2).contains("read_skill_resource"))
        XCTAssertTrue(run.reads.isEmpty)
        assertFits(result, window: 1_200)
    }

    func test_execute_failedActivation_omitsErrorDetailsAndDoesNotGrantAccess() async throws {
        let run = SkillLoader()
        run.failActivation = true

        let result = try await execute(makeRegistry(run), rounds: [[search], [activate("load")], [read("file")]])

        XCTAssertTrue(result.text("load").contains("failed"))
        XCTAssertFalse(result.text("load").contains("private failure"))
        XCTAssertFalse(result.names(2).contains("read_skill_resource"))
        XCTAssertTrue(run.reads.isEmpty)
    }

    func test_execute_partialInventory_doesNotAuthorizeOmittedPaths() async throws {
        let run = SkillLoader()
        run.paths = (1...80).map { "file-\($0).md" }

        let result = try await execute(makeRegistry(run), rounds: [
            [search], [activate("load")], [read("listed", path: "file-1.md"), read("hidden", path: "file-80.md")]
        ])

        XCTAssertTrue(result.text("load").contains(#""inventoryIncomplete":true"#))
        XCTAssertFalse(result.text("load").contains("file-80.md"))
        XCTAssertTrue(result.text("hidden").contains("Invalid"))
        XCTAssertEqual(run.reads, ["file-1.md"])
    }

    func test_execute_revokedWhileActivating_stopsBeforeNextRequestOrCheckpoint() async throws {
        let run = SkillLoader()
        run.revokeOnActivation = true
        let repository = RecordingAgentRepository(responses: [
            response([search]), response([activate("load")]), response()
        ])
        let sut = AgentStreamUseCase(repository: repository, chunkDelay: .zero)
        var saved: [ChatMessage] = []

        do {
            for try await event in sut.execute(
                messages: [.init(role: .user, content: "Test")], model: "test",
                parameters: .default, toolRegistry: makeRegistry(run)
            ) {
                if case .transcriptAppended(let messages) = event { saved += messages }
            }
            XCTFail("Expected revocation to stop the run")
        } catch {
            XCTAssertEqual(error as? AgentStreamError, .configurationChanged)
        }

        XCTAssertEqual(repository.requests.count, 2)
        XCTAssertEqual(saved.compactMap(\.toolCallId), ["search"])
    }

    func test_execute_mixedMCPRound_preservesApprovalAndOnlyRedactsSkillCalls() async throws {
        for decision in [MCPToolAuthorizationDecision.allowOnce, .denyOnce] {
            let run = SkillLoader()
            let authorizer = SkillAuthorizer(decision: decision, loader: run)
            let client = MockAPIClient()
            client.requestResult = "External result"
            let tool = mcpTool(client: client)
            let registry = makeRegistry(run, tools: [tool], authorizer: authorizer)
            let external = call("external", tool.toolName, #"{"title":"report"}"#)

            let result = try await execute(registry, rounds: [
                [search, call("mcp-search", "search_mcp_tools", #"{"query":"publish"}"#)],
                [activate("load"), external]
            ], window: 2_000)

            XCTAssertEqual(authorizer.approvals, [["external"]])
            XCTAssertTrue(authorizer.approvedBeforeActivation)
            XCTAssertEqual(run.activations, ["writer"])
            XCTAssertEqual(client.lastMCPToolName, decision == .allowOnce ? "publish" : nil)
            let saved = try XCTUnwrap(result.checkpoint.last)
            XCTAssertEqual(saved.toolCallId, external.id)
            XCTAssertEqual(saved.content, result.text("external"))
            XCTAssertTrue(saved.content.contains(decision == .allowOnce ? "External result" : "denied"))
            XCTAssertEqual(result.checkpoint.compactMap(\.toolCalls).last?.last, external)
            XCTAssertTrue(result.text("load").contains(run.instructions))
            XCTAssertFalse(result.checkpoint.contains { $0.content.contains(run.instructions) })
            assertFits(result, window: 2_000)
        }
    }

    func test_execute_excessSkillCalls_forcesFinalWithoutToolsOrGuidance() async throws {
        let run = SkillLoader()
        let calls = (1...9).map { call("call-\($0)", "search_skills", search.function.arguments) }

        let result = try await execute(makeRegistry(run), rounds: [calls])

        XCTAssertNil(result.repository.toolRequests[1])
        XCTAssertFalse(result.repository.requests[1].contains { $0.role == .system })
        XCTAssertTrue(result.text("call-9").contains("budget exceeded"))
        XCTAssertEqual(result.checkpoint.compactMap(\.toolCallId), calls.map(\.id))
    }

    func test_execute_tightFinalBudget_fitsShortSkillStatusAndCompletes() async throws {
        let calls = (1...9).map { call("call-\($0)", "search_skills", search.function.arguments) }

        let result = try await execute(makeRegistry(SkillLoader()), rounds: [calls], window: 534)

        XCTAssertEqual(result.text("call-1"), "No more tool rounds.")
        XCTAssertTrue(result.names(1).isEmpty)
        XCTAssertEqual(result.checkpoint.compactMap(\.toolCallId), calls.map(\.id))
        assertFits(result, window: 534)
    }
}

private extension AgentStreamUseCaseSkillsTests {
    @MainActor
    struct Output {
        let repository: RecordingAgentRepository
        let checkpoint: [ChatMessage]

        func names(_ index: Int) -> Set<String> {
            Set(repository.toolRequests[index]?.map(\.function.name) ?? [])
        }

        func text(_ id: String) -> String {
            repository.requests.last?.first(where: { $0.toolCallId == id })?.content ?? ""
        }
    }

    var search: ToolCall { call("search", "search_skills", #"{"query":"WRITER"}"#) }

    func activate(_ id: String, name: String = "writer") -> ToolCall {
        call(id, "activate_skill", #"{"name":"\#(name)"}"#)
    }

    func read(_ id: String, path: String = "notes.md") -> ToolCall {
        call(id, "read_skill_resource", #"{"skill":"writer","path":"\#(path)"}"#)
    }

    func call(_ id: String, _ name: String, _ arguments: String) -> ToolCall {
        ToolCall(id: id, type: "function", function: .init(name: name, arguments: arguments))
    }

    func makeRegistry(
        _ run: SkillLoader, manual: [ActivatedSkill] = [],
        tools: [any ChatToolProtocol] = [], authorizer: SkillAuthorizer? = nil
    ) -> ToolRegistry {
        var registry = ToolRegistry(tools: tools, mcpAuthorizer: authorizer)
        registry.skillState = SkillToolState(
            loader: run,
            catalog: [
                .init(name: "writer", description: "private description"), .init(name: "other", description: nil)
            ],
            manual: manual
        )
        return registry
    }

    func mcpTool(client: MockAPIClient) -> MCPTool {
        let info = MCPToolInfo(
            name: "publish", description: nil, serverId: "archive", serverName: "Archive", inputSchema: nil
        )
        return MCPTool(
            serverId: "archive", toolName: info.prefixedName, rawName: "publish", description: "Publish report",
            parameters: .init(type: "object", properties: [
                "title": .init(type: "string", description: "Report title")
            ], required: ["title"]),
            repository: MCPRepository(apiClient: client), permission: .ask
        )
    }

    func response(_ calls: [ToolCall]? = nil) -> ChatCompletionResponse {
        .init(id: "reply", choices: [
            .init(message: .init(
                role: "assistant", content: calls == nil ? "Finished" : "provisional",
                reasoningContent: nil, images: nil, toolCalls: calls
            ), finishReason: calls == nil ? "stop" : "tool_calls")
        ], usage: nil)
    }

    func execute(
        _ registry: ToolRegistry, rounds: [[ToolCall]], history: [ChatMessage] = [], window: Int? = nil
    ) async throws -> Output {
        let repository = RecordingAgentRepository(responses: rounds.map { response($0) } + [response()])
        let sut = AgentStreamUseCase(repository: repository, chunkDelay: .zero)
        var saved: [ChatMessage] = []
        var finished = false
        for try await event in sut.execute(
            messages: history + [.init(role: .user, content: "Test")], model: "test",
            parameters: .default, contextWindowTokens: window, toolRegistry: registry
        ) {
            switch event {
            case .transcriptAppended(let messages): saved += messages
            case .toolCallStarted(let call) where SkillTool.Operation(rawValue: call.function.name) != nil:
                XCTAssertEqual(call.function.arguments, "{}")
            case .completed: finished = true
            default: break
            }
        }
        XCTAssertTrue(finished)
        return Output(repository: repository, checkpoint: saved)
    }

    func assertFits(_ result: Output, window: Int) {
        let builder = ContextWindowBuilder()
        for (index, request) in result.repository.requests.enumerated() {
            let usage = builder.estimatedInputTokens(
                messages: request.filter { $0.role != .system }, systemPrompt: "",
                tools: result.repository.toolRequests[index] ?? []
            )
            XCTAssertLessThanOrEqual(usage, builder.usableInputTokens(for: window))
        }
    }
}

@MainActor
private final class SkillLoader: SkillToolLoading {
    func allows(_ name: String) -> Bool { true }
    func recordDisclosure(_ names: [String]) {}

    var paths = ["notes.md"]
    var instructions = "private instructions"
    var resource = "private resource"
    var revokeOnActivation = false
    var failActivation = false
    private(set) var activations: [String] = []
    private(set) var reads: [String] = []

    var package: ActivatedSkill { .init(name: "writer", instructions: instructions, paths: paths) }

    func activate(name: String) async throws -> ActivatedSkill {
        activations.append(name)
        if failActivation {
            throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "private failure"])
        }
        return package
    }

    func read(skill: String, path: String) async throws -> String {
        reads.append(path)
        return resource
    }

    func isCurrent() -> Bool { !revokeOnActivation || activations.isEmpty }
}

@MainActor
private final class SkillAuthorizer: MCPToolAuthorizing {
    let decision: MCPToolAuthorizationDecision
    let loader: SkillLoader
    private(set) var approvals: [[String]] = []
    private(set) var approvedBeforeActivation = false

    init(decision: MCPToolAuthorizationDecision, loader: SkillLoader) {
        self.decision = decision
        self.loader = loader
    }

    func authorize(_ requests: [MCPToolAuthorizationRequest]) async throws -> [UUID: MCPToolAuthorizationDecision] {
        approvals.append(requests.map(\.toolCallId))
        approvedBeforeActivation = loader.activations.isEmpty
        return Dictionary(uniqueKeysWithValues: requests.map { ($0.id, decision) })
    }
}
