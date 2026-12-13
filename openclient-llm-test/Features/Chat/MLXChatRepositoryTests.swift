//
//  MLXChatRepositoryTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import MLXLMCommon
import XCTest
@testable import openclient_llm

@MainActor
final class MLXChatRepositoryTests: XCTestCase {
    func test_streamMessage_textAndReasoning_emitsDeltasAndRealUsageWithoutReplay() async throws {
        let repository = makeRepository([.reasoning("Think"), .chunk("Hel"), .chunk("lo"), info()])
        var text: [String] = []
        var reasoning: [String] = []
        var usage: [TokenUsage] = []

        for try await chunk in repository.streamMessage(messages: messages, model: "local", parameters: .default) {
            switch chunk {
            case .token(let token): text.append(token)
            case .reasoning(let token): reasoning.append(token)
            case .usage(let value): usage.append(value)
            case .image: XCTFail("Unexpected image")
            }
        }

        XCTAssertEqual(text, ["Hel", "lo"])
        XCTAssertEqual(reasoning, ["Think"])
        XCTAssertEqual(usage, [TokenUsage(promptTokens: 10, completionTokens: 3, totalTokens: 13)])
    }

    func test_sendMessage_summary_omitsReasoningAndReturnsUsage() async throws {
        let repository = makeRepository([.reasoning("Think"), .chunk("Summary"), info()])
        let response = try await repository.sendMessage(messages: messages, model: "local", parameters: .default)
        XCTAssertEqual(response.0, "Summary")
        XCTAssertEqual(response.1?.totalTokens, 13)
    }

    func test_streamAgentCompletion_forcedFinal_treatsOrdinaryJSONAsTextAndCompletesOnce() async throws {
        let literal = #"{"name":"lookup","arguments":{}}"#
        let repository = makeRepository([.chunk(literal), info()])
        var events: [AgentCompletionEvent] = []
        for try await event in repository.streamAgentCompletion(
            messages: messages, model: "local", parameters: .default, tools: nil
        ) {
            events.append(event)
        }
        XCTAssertEqual(events.count, 2)
        guard case .token(let delta) = events.first, case .completed(let response) = events.last else {
            return XCTFail("Expected one delta and a terminal completion")
        }
        XCTAssertEqual(delta, literal)
        XCTAssertEqual(response.choices.first?.message.content, literal)
        XCTAssertNil(response.choices.first?.message.toolCalls)
    }

    func test_streamAgentCompletion_multipleCalls_discardsProvisionalOutputAndPreservesOrderedHistory() async throws {
        // Given
        let repository = makeRepository([
            .chunk("Provisional"), call(city: "Madrid"), .reasoning("Hidden"), .chunk("Hidden"),
            call(city: "Lima", id: "provided"), info()
        ])
        var events: [AgentCompletionEvent] = []

        // When
        for try await event in agentStream(repository) { events.append(event) }

        // Then
        XCTAssertEqual(events.count, 3)
        guard events.count == 3, case .token("Provisional") = events[0], case .toolCallsDetected = events[1],
              case .completed(let response) = events[2] else { return XCTFail("Unexpected agent events") }
        let message = try XCTUnwrap(response.choices.first?.message)
        XCTAssertNil(message.content)
        XCTAssertNil(message.reasoningContent)
        let calls = try XCTUnwrap(message.toolCalls)
        let first = try XCTUnwrap(calls.first)
        XCTAssertFalse(first.id.isEmpty)
        XCTAssertNotEqual(first.id, "provided")
        XCTAssertEqual(calls.map(\.id), [first.id, "provided"])
        let history = messages + [ChatMessage(role: .assistant, content: "", toolCalls: calls)] + calls.map {
            ChatMessage(role: .tool, content: "Result", toolCallId: $0.id, toolName: $0.function.name)
        }
        let next = MLXChatRequest(messages: history, parameters: .default, mode: .agent([]))
        let template = try next.templateMessages()
        XCTAssertEqual(template.compactMap { $0["role"] as? String }, ["system", "user", "assistant", "tool", "tool"])
        let projected = try XCTUnwrap(template[2]["tool_calls"] as? [[String: Any]])
        XCTAssertEqual(projected.compactMap { $0["id"] as? String }, calls.map(\.id))
        XCTAssertEqual(template.compactMap { $0["tool_call_id"] as? String }, calls.map(\.id))
        let functions = projected.compactMap { $0["function"] as? [String: Any] }
        XCTAssertEqual(functions.compactMap { ($0["arguments"] as? [String: String])?["city"] }, ["Madrid", "Lima"])
        XCTAssertTrue(try next.templateTools().isEmpty)
    }

    func test_streamAgentCompletion_invalidCalls_invalidatesProgressWithoutCompleting() async {
        let first = call(city: "Madrid", id: "same")
        let rejection = RejectedToolCall(reason: .incompleteOutput, format: .xmlFunction, rawText: "")
        let cases: [[Generation]] = [
            [first], [first, info(.length)], [first, first, info()], [.rejectedToolCall(rejection), info()],
            [first, .rejectedToolCall(rejection), info()]
        ]
        for input in cases {
            var detections = 0
            do {
                for try await event in agentStream(makeRepository([.chunk("Draft")] + input)) {
                    switch event {
                    case .token("Draft"): break
                    case .toolCallsDetected: detections += 1
                    default: XCTFail("Unexpected output from an invalid round")
                    }
                }
                XCTFail("Expected an invalid round")
            } catch {
                XCTAssertEqual(detections, 1)
            }
        }
    }

    // MARK: - Fixtures

    private let messages = [
        ChatMessage(role: .system, content: "Instructions"),
        ChatMessage(role: .user, content: "Hi")
    ]

    private func agentStream(_ repository: MLXChatRepository) -> AsyncThrowingStream<AgentCompletionEvent, Error> {
        let definition = ToolDefinition(type: "function", function: .init(
            name: "lookup", description: "Look up a city",
            parameters: .init(
                type: "object", properties: ["city": .init(type: "string", description: "City")], required: ["city"]
            )
        ))
        return repository.streamAgentCompletion(
            messages: messages, model: "local", parameters: .default, tools: [definition]
        )
    }

    private func makeRepository(_ events: [Generation]) -> MLXChatRepository {
        let runtime = MLXChatRuntime(clearCache: {}, load: { _ in SyntheticModel(events: events) })
        return MLXChatRepository(directory: URL.temporaryDirectory, contextWindow: 4_096, runtime: runtime)
    }

    private func call(city: String, id: String? = nil) -> Generation {
        let arguments: [String: any Sendable] = ["city": city]
        return .toolCall(.init(function: .init(name: "lookup", arguments: arguments), id: id))
    }

    private func info(_ reason: GenerateStopReason = .stop) -> Generation {
        .info(.init(
            promptTokenCount: 10, generationTokenCount: 3, promptTime: 0, generationTime: 0, stopReason: reason
        ))
    }

    private nonisolated struct SyntheticModel: MLXChatModel {
        let events: [Generation]

        func generate(
            _ request: MLXChatRequest,
            contextWindow: Int,
            emit: @escaping @Sendable (AgentCompletionEvent) -> Void
        ) async throws -> ChatCompletionResponse {
            var round = MLXChatRound(request: request)
            for event in events { try round.append(event, emit: emit) }
            return try round.completedResponse()
        }
    }
}
