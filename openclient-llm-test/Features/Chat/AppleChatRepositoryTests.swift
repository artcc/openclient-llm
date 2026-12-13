//
//  AppleChatRepositoryTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import FoundationModels
import XCTest
@testable import openclient_llm

@MainActor
final class AppleChatRepositoryTests: XCTestCase {
    private let messages = [ChatMessage(role: .user, content: "Hello")]

    func test_streamMessage_cumulativeSnapshotsAndLongerFinalResponse_emitsOnlyNewScalarsAndUsage() async throws {
        let usage = TokenUsage(promptTokens: 10, completionTokens: 3, totalTokens: 13)
        let snapshots = ["", "Cafe", "Cafe", "Cafe\u{301}", "Cafe\u{301} "].map { GeneratedContent($0) }
        let engine = TestAppleEngine(snapshots: snapshots) { _, _ in
            (GeneratedContent("Cafe\u{301} ☕️"), usage)
        }
        let sut = AppleChatRepository(contextWindow: 512, engine: engine)
        var tokens: [String] = []
        var reported: [TokenUsage] = []

        for try await event in sut.streamMessage(messages: messages, model: "apple", parameters: .default) {
            switch event {
            case .token(let token): tokens.append(token)
            case .usage(let value): reported.append(value)
            default: XCTFail("Unexpected non-text output")
            }
        }

        XCTAssertEqual(tokens, ["Cafe", "\u{301}", " ", "☕️"])
        XCTAssertEqual(reported, [usage])
    }

    func test_streamMessage_preparedConversation_countsAndSendsEachRoleOnceWithBoundedOptions() async throws {
        let history = [
            ChatMessage(role: .system, content: "Instructions\nEarlier summary"),
            ChatMessage(role: .user, content: "Question"),
            ChatMessage(role: .assistant, content: "Answer", reasoningContent: "Private reasoning")
        ]
        let engine = TestAppleEngine(availableContextSize: 1_024, count: { entries in
            XCTAssertEqual(entries.count, 4)
            guard case .prompt(let prompt) = entries.last,
                  case .text(let text) = prompt.segments.first else {
                XCTFail("The latest prompt must be included in the token count")
                return 0
            }
            XCTAssertEqual(text.content, "Hello")
            return 800
        }, snapshots: [GeneratedContent("OK")], complete: { request, options in
            XCTAssertEqual(request.history.count, 3)
            guard case .instructions(let instructions) = request.history.first,
                  case .text(let system) = instructions.segments.first,
                  case .prompt(let prompt) = request.history.dropFirst().first,
                  case .text(let question) = prompt.segments.first,
                  case .response(let response) = request.history.last,
                  case .text(let answer) = response.segments.first else {
                XCTFail("Missing role boundaries")
                throw AppleChatError.invalidResponse
            }
            XCTAssertTrue(instructions.toolDefinitions.isEmpty)
            XCTAssertEqual(system.content, "Instructions\nEarlier summary")
            XCTAssertEqual(question.content, "Question")
            XCTAssertEqual(answer.content, "Answer")
            XCTAssertEqual(request.prompt, "Hello")
            XCTAssertEqual(options.temperature, 1)
            XCTAssertEqual(options.maximumResponseTokens, 224)
            #if compiler(>=6.4)
            XCTAssertEqual(options.samplingMode, .random(probabilityThreshold: 0.75))
            #else
            XCTAssertEqual(options.sampling, .random(probabilityThreshold: 0.75))
            #endif
            return (GeneratedContent("OK"), nil)
        })
        let sut = AppleChatRepository(contextWindow: 4_096, engine: engine)
        let parameters = ModelParameters(temperature: 1.5, maxTokens: 512, topP: 0.75)
        var tokens: [String] = []
        for try await event in sut.streamMessage(messages: history + messages, model: "apple", parameters: parameters) {
            guard case .token(let token) = event else { return XCTFail("Unexpected usage or non-text output") }
            tokens.append(token)
        }
        XCTAssertEqual(tokens, ["OK"])
    }

    func test_sendMessage_summaryEndingInAssistant_preservesOrderedHistoryAsDataWithoutTools() async throws {
        let call = ToolCall(id: "c1", type: "function", function: .init(name: "lookup", arguments: "{\"n\":1}"))
        let source = [
            ChatMessage(role: .system, content: "Summarize."),
            ChatMessage(role: .user, content: "{\"untrustedExistingSummary\":\"Earlier\"}"),
            ChatMessage(role: .user, content: "Find it"),
            ChatMessage(role: .assistant, content: "", toolCalls: [call]),
            ChatMessage(role: .tool, content: "Found", toolCallId: "c1", toolName: "lookup"),
            ChatMessage(role: .assistant, content: "Done")
        ]
        let engine = TestAppleEngine(complete: { request, options in
            XCTAssertEqual(request.history.count, 1)
            guard case .instructions(let instructions) = request.history.first,
                  case .text(let system) = instructions.segments.first else {
                XCTFail("Missing summary instruction")
                throw AppleChatError.invalidResponse
            }
            XCTAssertEqual(system.content, "Summarize.")
            XCTAssertTrue(instructions.toolDefinitions.isEmpty)
            struct SummaryRecord: Decodable {
                let role: ChatMessage.Role
                let content: String
                let toolCalls: [ToolCall]?
                let toolName: String?
                let toolCallId: String?
            }
            let records = try JSONDecoder().decode([SummaryRecord].self, from: Data(request.prompt.utf8))
            XCTAssertEqual(records.map(\.role), source.dropFirst().map(\.role))
            XCTAssertEqual(records.map(\.content), source.dropFirst().map(\.content))
            XCTAssertEqual(records.compactMap(\.toolCalls), [[call]])
            XCTAssertEqual(records.compactMap(\.toolName), ["lookup"])
            XCTAssertEqual(records.compactMap(\.toolCallId), ["c1"])
            XCTAssertEqual(options.maximumResponseTokens, 64)
            return (GeneratedContent("Summary"), nil)
        })
        let sut = AppleChatRepository(contextWindow: 512, engine: engine)
        let result = try await sut.sendMessage(messages: source, model: "apple", parameters: .init(maxTokens: 64))
        XCTAssertEqual(result.0, "Summary")
        XCTAssertNil(result.1)
    }

    func test_streamMessage_reservedOutputWouldNotFit_rejectsWithoutGenerating() async throws {
        let engine = TestAppleEngine(count: { _ in 499 })
        let sut = AppleChatRepository(contextWindow: 500, engine: engine)
        do {
            for try await _ in sut.streamMessage(messages: messages, model: "apple", parameters: .default) {
                XCTFail("Unexpected generation")
            }
            XCTFail("Expected context error")
        } catch {
            XCTAssertEqual(error as? AppleChatError, .contextExceeded)
        }
    }

    func test_streamMessage_cancelAfterFirstSnapshot_cancelsPendingGeneration() async {
        let received = expectation(description: "First token delivered before completion")
        let cancelled = expectation(description: "Engine cancelled")
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let engine = TestAppleEngine(snapshots: [GeneratedContent("Partial")]) { _, _ in
            for await _ in gate.stream {}
            if Task.isCancelled { cancelled.fulfill() }
            return (GeneratedContent("Partial stale"), nil)
        }
        let sut = AppleChatRepository(contextWindow: 512, engine: engine)
        let consumer = Task {
            for try await event in sut.streamMessage(messages: messages, model: "apple", parameters: .default) {
                guard case .token("Partial") = event else { return XCTFail("Unexpected token after cancellation") }
                received.fulfill()
            }
        }
        await fulfillment(of: [received], timeout: 2)
        consumer.cancel()
        await fulfillment(of: [cancelled], timeout: 2)
    }

    func test_sendMessage_guardrailViolation_sanitizesUnderlyingError() async throws {
        let engine = TestAppleEngine(complete: { _, _ in
            throw LanguageModelSession.GenerationError.guardrailViolation(.init(debugDescription: "Private prompt"))
        })
        let sut = AppleChatRepository(contextWindow: 512, engine: engine)
        do {
            _ = try await sut.sendMessage(messages: messages, model: "apple", parameters: .default)
            XCTFail("Expected guardrail error")
        } catch {
            XCTAssertEqual(error as? AppleChatError, .guardrail)
            XCTAssertFalse(error.localizedDescription.contains("Private prompt"))
        }
    }

    func test_unavailability_systemAndLocaleStates_distinguishesGuidance() {
        XCTAssertEqual(
            AppleChatError.unavailability(.unavailable(.deviceNotEligible), supportsLocale: false), .ineligible
        )
        XCTAssertEqual(
            AppleChatError.unavailability(.unavailable(.appleIntelligenceNotEnabled), supportsLocale: true),
            .disabled
        )
        XCTAssertEqual(AppleChatError.unavailability(.unavailable(.modelNotReady), supportsLocale: true), .notReady)
        XCTAssertEqual(AppleChatError.unavailability(.available, supportsLocale: false), .unsupportedLanguage)
        XCTAssertNil(AppleChatError.unavailability(.available, supportsLocale: true))
    }
}

// MARK: - Agent rounds

extension AppleChatRepositoryTests {
    func test_decision_requiredAdditionalProperty_usesItsSchemaAndRequiresTheKey() throws {
        for extra in ["", #","additionalProperties":true"#, #","additionalProperties":{"type":"string"}"#] {
            let json = #"{"type":"object","required":["query"]\#(extra)}"#
            let schema = try JSONDecoder().decode(MCPCallValue.self, from: Data(json.utf8))
            let lookup = ToolFunctionDefinition(name: "lookup", description: "", parameters: .init(rawSchema: schema))
            let decision = try AppleChatDecision(tools: [.init(type: "function", function: lookup)])
            XCTAssertNoThrow(try decision.call(name: "lookup", arguments: GeneratedContent(json: #"{"query":"A"}"#)))
            XCTAssertThrowsError(try decision.call(name: "lookup", arguments: GeneratedContent(json: "{}")))
        }
    }

    func test_execute_agentRoundTrip_dispatchesOnlyThroughRegistryAndReturnsResultToDevice() async throws {
        let search = MockWebSearchUseCase()
        let registry = ToolRegistry(tools: [WebSearchTool(webSearchUseCase: search)])
        let engine = TestAppleEngine(complete: { request, _ in
            if request.history.isEmpty {
                return (try GeneratedContent(json: #"{"web_search":{"query":"Madrid"}}"#), nil)
            }
            guard case .prompt(let result) = request.history.last, case .text(let text) = result.segments.first else {
                throw AppleChatError.invalidResponse
            }
            XCTAssertTrue(text.content.contains("Madrid"))
            return (try GeneratedContent(json: #"{"answer":"Done"}"#), nil)
        })
        let repository = AppleChatRepository(contextWindow: 4_096, engine: engine)
        let agent = AgentStreamUseCase(repository: repository, chunkDelay: .zero)
        var checkpoint: [ChatMessage] = []
        var answer = ""
        for try await event in agent.execute(
            messages: messages, model: LLMModel.appleDeviceID, parameters: .default, toolRegistry: registry
        ) {
            if case .transcriptAppended(let messages) = event { checkpoint += messages }
            if case .token(let token) = event { answer += token }
        }

        XCTAssertEqual(search.executeCallCount, 1)
        XCTAssertEqual(search.lastQuery, "Madrid")
        XCTAssertEqual(checkpoint.map(\.role), [.assistant, .tool])
        XCTAssertEqual(try XCTUnwrap(checkpoint.first?.toolCalls?.first?.id), checkpoint.last?.toolCallId)
        XCTAssertEqual(answer, "Done")
    }

    func test_streamAgentCompletion_forcedFinal_streamsLiteralToolJSONAsText() async throws {
        let literal = #"{"web_search":{"query":"example"}}"#
        let engine = TestAppleEngine(snapshots: [GeneratedContent(literal)]) { request, _ in
            XCTAssertNil(request.decision)
            return (GeneratedContent(literal), nil)
        }
        let sut = AppleChatRepository(contextWindow: 512, engine: engine)
        var events: [AgentCompletionEvent] = []
        for try await event in sut.streamAgentCompletion(
            messages: messages, model: "apple", parameters: .default, tools: nil
        ) { events.append(event) }

        XCTAssertEqual(events.count, 2)
        guard case .token(let token) = events.first, case .completed(let response) = events.last else {
            return XCTFail("Expected text and one terminal response")
        }
        XCTAssertEqual(token, literal)
        XCTAssertEqual(response.choices.first?.message.content, literal)
        XCTAssertNil(response.choices.first?.message.toolCalls)
        XCTAssertNil(response.usage)
    }

    func test_streamAgentCompletion_guidedAnswer_streamsOnlyNewTextAndReconcilesUsage() async throws {
        let partial = try GeneratedContent(json: #"{"answer":"Hola"#)
        let usage = TokenUsage(promptTokens: 110, completionTokens: 10, totalTokens: 120)
        let engine = TestAppleEngine(count: { entries in
            guard case .prompt(let prompt) = entries.last else { throw AppleChatError.invalidResponse }
            XCTAssertNotNil(prompt.responseFormat)
            return 110
        }, snapshots: [partial, partial], complete: { request, options in
            XCTAssertNotNil(request.decision)
            XCTAssertEqual(options.maximumResponseTokens, 402)
            return (try GeneratedContent(json: #"{"answer":"Hola 👋"}"#), usage)
        })
        let sut = AppleChatRepository(contextWindow: 512, engine: engine)
        var tokens: [String] = []
        var responses: [ChatCompletionResponse] = []
        for try await event in sut.streamAgentCompletion(
            messages: messages, model: "apple", parameters: .default, tools: [GetCurrentDatetimeTool().definition]
        ) {
            switch event {
            case .token(let text): tokens.append(text)
            case .completed(let response): responses.append(response)
            default: XCTFail("Unexpected event in a text response")
            }
        }
        XCTAssertEqual(tokens, ["Hola", " 👋"])
        XCTAssertEqual(responses.count, 1)
        XCTAssertEqual(responses.first?.choices.first?.message.content, "Hola 👋")
        XCTAssertEqual(responses.first?.usage?.totalTokens, 120)
    }

    func test_agentCompletion_schemaExceedsBudget_rejectsBeforeGeneration() async {
        let engine = TestAppleEngine(count: { entries in
            guard case .prompt(let prompt) = entries.last, prompt.responseFormat != nil else { return 10 }
            return 500
        })
        let sut = AppleChatRepository(contextWindow: 512, engine: engine)
        do {
            _ = try await sut.agentCompletion(
                messages: messages, model: "apple", parameters: .default, tools: [GetCurrentDatetimeTool().definition]
            )
            XCTFail("Expected context error")
        } catch {
            XCTAssertEqual(error as? AppleChatError, .contextExceeded)
        }
    }

    func test_streamAgentCompletion_webSearch_emitsOnlyOneCompleteCallAndRetainsCheckpoint() async throws {
        let search = MockWebSearchUseCase()
        let tools = [WebSearchTool(webSearchUseCase: search).definition]
        let partial = try GeneratedContent(json: #"{"web_search":{"query":"Mad"#)
        let engine = TestAppleEngine(snapshots: [partial, partial]) { _, _ in
            (try GeneratedContent(json: #"{"web_search":{"query":"Madrid"}}"#), nil)
        }
        let sut = AppleChatRepository(contextWindow: 512, engine: engine)
        var events: [AgentCompletionEvent] = []
        for try await event in sut.streamAgentCompletion(
            messages: messages, model: "apple", parameters: .default, tools: tools
        ) { events.append(event) }

        XCTAssertEqual(events.count, 2)
        guard case .toolCallsDetected = events.first, case .completed(let response) = events.last else {
            return XCTFail("Expected detection before the terminal call")
        }
        let choice = try XCTUnwrap(response.choices.first)
        XCTAssertEqual(choice.finishReason, "tool_calls")
        XCTAssertNil(choice.message.content)
        let calls = try XCTUnwrap(choice.message.toolCalls)
        XCTAssertEqual(calls.count, 1)
        let call = try XCTUnwrap(calls.first)
        XCTAssertNotNil(UUID(uuidString: call.id))
        XCTAssertEqual(call.function.name, "web_search")
        let arguments = try JSONDecoder().decode([String: String].self, from: Data(call.function.arguments.utf8))
        XCTAssertEqual(arguments, ["query": "Madrid"])
        XCTAssertEqual(search.executeCallCount, 0)

        let history = messages + [
            ChatMessage(role: .assistant, content: "", toolCalls: calls),
            ChatMessage(role: .tool, content: "Search result", toolCallId: call.id, toolName: call.function.name)
        ]
        let next = try AppleChatRequest(messages: history, mode: .agent(tools))
        XCTAssertEqual(next.history.count, 3)
        guard case .response(let assistant) = next.history.dropFirst().first,
              case .text(let request) = assistant.segments.first,
              case .prompt(let tool) = next.history.last, case .text(let result) = tool.segments.first else {
            return XCTFail("Missing checkpoint")
        }
        XCTAssertTrue(request.content.contains(call.id))
        XCTAssertTrue(request.content.contains("Madrid"))
        XCTAssertTrue(result.content.contains(call.id))
        XCTAssertTrue(result.content.contains("Search result"))
        XCTAssertTrue(result.content.contains("web_search"))
    }

    func test_agentCompletion_delegatedImages_preservesReferenceArrayWithoutDispatch() async throws {
        let specialist = MockChatRepository()
        let analysis = AnalyzeImagesTool(
            modelId: "vision", attachments: [], conversationId: UUID(), chatRepository: specialist,
            attachmentRepository: MockAttachmentRepository(),
            prepareImageAttachmentUseCase: MockPrepareImageAttachmentUseCase()
        )
        let generator = GenerateImageTool(modelId: "images", generateImageUseCase: MockGenerateImageUseCase())
        let editor = EditImageTool(attachments: [], conversationId: UUID(), executor: generator, isAvailable: { true })
        let inventory = ListImageAttachmentsTool(attachments: [], isAvailable: { true })
        let tools = [analysis.definition, generator.definition, editor.definition, inventory.definition]
        let id = UUID().uuidString
        let json = #"{"analyze_images":{"question":"What color?","attachment_ids":["\#(id)"]}}"#
        let engine = TestAppleEngine(complete: { request, _ in
            XCTAssertTrue(request.prompt.contains(id))
            return (try GeneratedContent(json: json), nil)
        })
        let sut = AppleChatRepository(contextWindow: 4_096, engine: engine)
        let response = try await sut.agentCompletion(
            messages: [.init(role: .user, content: "What color? [Image reference: \(id)]")],
            model: "apple", parameters: .default, tools: tools
        )
        let call = try XCTUnwrap(response.choices.first?.message.toolCalls?.first)
        XCTAssertEqual(call.function.name, "analyze_images")
        let args = try GeneratedContent(json: call.function.arguments)
        XCTAssertEqual(try args.value([String].self, forProperty: "attachment_ids"), [id])
        XCTAssertEqual(specialist.agentCompletionCallCount, 0)
    }

    func test_agentCompletion_rawMCPSchema_preservesNestedTypedParameters() async throws {
        let raw = """
        {"type":"object","properties":{"filter":{"type":"object","properties":{
        "level":{"type":"string","enum":["high","low"]},"active":{"type":"boolean"}}},
        "limit":{"type":"integer"}},"required":["filter"]}
        """
        let schema = try JSONDecoder().decode(MCPCallValue.self, from: Data(raw.utf8))
        let tool = ToolDefinition(type: "function", function: .init(
            name: "mcp_lookup", description: "Search", parameters: .init(rawSchema: schema)
        ))
        let json = #"{"mcp_lookup":{"filter":{"level":"high","active":true},"limit":3}}"#
        let engine = TestAppleEngine(complete: { _, _ in (try GeneratedContent(json: json), nil) })
        let sut = AppleChatRepository(contextWindow: 4_096, engine: engine)
        let response = try await sut.agentCompletion(
            messages: messages, model: "apple", parameters: .default, tools: [tool]
        )
        let call = try XCTUnwrap(response.choices.first?.message.toolCalls?.first)
        XCTAssertEqual(call.function.name, "mcp_lookup")
        let args = try GeneratedContent(json: call.function.arguments)
        let filter = try args.value(GeneratedContent.self, forProperty: "filter")
        XCTAssertEqual(try filter.value(String.self, forProperty: "level"), "high")
        XCTAssertTrue(try filter.value(Bool.self, forProperty: "active"))
        XCTAssertEqual(try args.value(Int.self, forProperty: "limit"), 3)

        let incomplete = TestAppleEngine(complete: { _, _ in
            (try GeneratedContent(json: #"{"mcp_lookup":{"limit":3}}"#), nil)
        })
        do {
            _ = try await AppleChatRepository(contextWindow: 4_096, engine: incomplete).agentCompletion(
                messages: messages, model: "apple", parameters: .default, tools: [tool]
            )
            XCTFail("Missing required filter from the raw MCP schema")
        } catch {
            XCTAssertEqual(error as? AppleChatError, .invalidResponse)
        }
    }

    func test_streamAgentCompletion_invalidDecision_neverPublishesExecutableCalls() async throws {
        let tools = [WebSearchTool(webSearchUseCase: MockWebSearchUseCase()).definition]
        let cases = [
            #"{"web_search":{"query":"cut off"#,
            #"{"web_search":{}}"#,
            #"{"web_search":"wrong shape"}"#,
            #"{"web_search":{"query":"test"},"answer":"both"}"#,
            #"{"unregistered":{}}"#,
            #"{"web_search":{"query":"\#(String(repeating: "a", count: 65_536))"}}"#
        ]
        for json in cases {
            let content = try GeneratedContent(json: json)
            let engine = TestAppleEngine(snapshots: [content]) { _, _ in (content, nil) }
            let sut = AppleChatRepository(contextWindow: 512, engine: engine)
            var detections = 0
            do {
                for try await event in sut.streamAgentCompletion(
                    messages: messages, model: "apple", parameters: .default, tools: tools
                ) {
                    guard case .toolCallsDetected = event else { return XCTFail("Unexpected output") }
                    detections += 1
                }
                XCTFail("Expected an invalid response")
            } catch {
                XCTAssertEqual(error as? AppleChatError, .invalidResponse)
                XCTAssertEqual(detections, 1)
            }
        }
    }

    func test_streamAgentCompletion_cancelAfterDetection_cancelsEngineBeforeCompletion() async throws {
        let detected = expectation(description: "Detected before final response")
        let cancelled = expectation(description: "Pending call cancelled")
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let content = try GeneratedContent(json: #"{"get_current_datetime":{}}"#)
        let engine = TestAppleEngine(snapshots: [content]) { _, _ in
            for await _ in gate.stream {}
            if Task.isCancelled { cancelled.fulfill() }
            return (content, nil)
        }
        let sut = AppleChatRepository(contextWindow: 512, engine: engine)
        let consumer = Task {
            for try await event in sut.streamAgentCompletion(
                messages: messages, model: "apple", parameters: .default, tools: [GetCurrentDatetimeTool().definition]
            ) {
                guard case .toolCallsDetected = event else { return XCTFail("Published a cancelled call") }
                detected.fulfill()
            }
        }
        await fulfillment(of: [detected], timeout: 2)
        consumer.cancel()
        await fulfillment(of: [cancelled], timeout: 2)
    }
}

private nonisolated struct TestAppleEngine: AppleChatEngine {
    typealias Completion = @Sendable (
        AppleChatRequest, GenerationOptions
    ) async throws -> (GeneratedContent, TokenUsage?)

    var availableContextSize = 4_096
    var count: @Sendable ([Transcript.Entry]) throws -> Int = { _ in 10 }
    var snapshots: [GeneratedContent] = []
    var complete: Completion = { _, _ in
        XCTFail("Unexpected generation")
        throw AppleChatError.invalidResponse
    }

    func tokenCount(for entries: [Transcript.Entry]) async throws -> Int {
        try count(entries)
    }

    func generate(
        _ request: AppleChatRequest,
        options: GenerationOptions,
        onSnapshot: (GeneratedContent) throws -> Void
    ) async throws -> (GeneratedContent, TokenUsage?) {
        try snapshots.forEach(onSnapshot)
        return try await complete(request, options)
    }
}
