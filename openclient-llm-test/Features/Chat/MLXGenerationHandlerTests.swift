//
//  MLXGenerationHandlerTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import MLXLMCommon
import XCTest
@testable import openclient_llm

@MainActor
final class MLXGenerationHandlerTests: XCTestCase {
    func test_onToken_framedJSON_preservesSuppliedIDAndAssignsMissingIDsInOrder() throws {
        let first = #"<tool_call>{"id":"one","name":"lookup","arguments":{"city":"León"}}</tool_call>"#
        let second = "<tool_call>\n\(json)\n</tool_call>"
        let response = try complete("Draft\n\(first)\n\(second)\n\(second)", template: .framedJSON)

        let choice = try XCTUnwrap(response.choices.first)
        let calls = try XCTUnwrap(choice.message.toolCalls)
        XCTAssertEqual(choice.finishReason, "tool_calls")
        XCTAssertNil(choice.message.content)
        XCTAssertEqual(calls.first?.id, "one")
        XCTAssertEqual(Set(calls.map(\.id)).count, 3)
        XCTAssertEqual(try calls.map { call in
            try JSONDecoder().decode([String: String].self, from: Data(call.function.arguments.utf8))["city"]
        }, ["León", "Madrid", "Madrid"])
    }

    func test_onToken_framedXML_preservesCanonicalParameters() throws {
        let response = try complete("<tool_call>\n\(xml)\n</tool_call>", template: .xmlFunction)
        let call = try XCTUnwrap(response.choices.first?.message.toolCalls?.first)
        XCTAssertEqual(call.function.name, "lookup")
        XCTAssertEqual(call.function.arguments, #"{"city":"Madrid"}"#)
    }

    func test_onToken_unframedJSON_remainsTextWithAndWithoutTools() throws {
        for mode in [MLXChatRequest.Mode.text, .summary, .agent([]), .agent([tool])] {
            let response = try complete(json, template: .framedJSON, mode: mode)
            XCTAssertEqual(response.choices.first?.message.content, json)
            XCTAssertNil(response.choices.first?.message.toolCalls)
        }
    }

    func test_onToken_invalidOrRepairedFrames_neverCompletesWithCalls() {
        let identified = #"<tool_call>{"id":"same","name":"lookup","arguments":{"city":"Lima"}}</tool_call>"#
        let cases: [(MLXToolTemplate, String)] = [
            (.framedJSON, identified + identified),
            (.framedJSON, identified.replacingOccurrences(of: "same", with: "")),
            (.framedJSON, "<tool_call>\(json)"),
            (.framedJSON, "<tool_call>\(xml)</tool_call>"),
            (.framedJSON, "<tool_call>\(json.replacingOccurrences(of: "lookup", with: "unknown"))</tool_call>"),
            (.framedJSON, #"<tool_call>{"name":"lookup","arguments":{}}</tool_call>"#),
            (.framedJSON, #"<tool_call>{"name":"lookup","arguments":{"city":"A","city":"A"}}</tool_call>"#),
            (.framedJSON, #"<tool_call>{"name":"lookup","arguments":{"city":"A",}}</tool_call>"#),
            (.framedJSON, #"<tool_call>{"name":"lookup","arguments":"{\"city\":\"Lima\"}"}</tool_call>"#),
            (.xmlFunction, "<tool_call>\(xml)"),
            (.xmlFunction, "<tool_call>\(json)</tool_call>"),
            (.xmlFunction, "<tool_call><function=lookup><parameter=city>A</parameter>"
                + "<parameter=city>B</parameter></function></tool_call>"),
            (.xmlFunction, "<tool_call>\(xml.replacingOccurrences(of: "</parameter>", with: ""))</tool_call>")
        ]
        for (template, input) in cases {
            XCTAssertThrowsError(try complete(input, template: template)) {
                XCTAssertEqual($0 as? AgentStreamError, .invalidResponse)
            }
        }
    }

    func test_onToken_forcedFinal_rejectsStructuredCalls() {
        XCTAssertThrowsError(try complete("<tool_call>\(json)</tool_call>", template: .framedJSON, mode: .agent([]))) {
            XCTAssertEqual($0 as? AgentStreamError, .iterationLimitReached)
        }
    }

    private let json = #"{"name":"lookup","arguments":{"city":"Madrid"}}"#
    private let xml = "<function=lookup>\n<parameter=city>\nMadrid\n</parameter>\n</function>"
    private let tool = ToolDefinition(type: "function", function: .init(
        name: "lookup", description: "Look up a city",
        parameters: .init(
            type: "object", properties: ["city": .init(type: "string", description: "City")], required: ["city"]
        )
    ))

    private func complete(
        _ output: String,
        template: MLXToolTemplate,
        mode: MLXChatRequest.Mode? = nil
    ) throws -> ChatCompletionResponse {
        let request = MLXChatRequest(messages: [], parameters: .default, mode: mode ?? .agent([tool]))
        let tokenizer = ScalarTokenizer()
        var handler = MLXGenerationHandler(
            tokenizer: tokenizer, prompt: [], stopStrings: [], reasoning: nil,
            template: request.isAgent ? template : nil, tools: try request.templateTools(),
            policy: try request.generationParameters(inputTokens: 10, window: 4_096).toolCallPolicy
        )
        var events: [Generation] = []
        let tokens = tokenizer.encode(text: output, addSpecialTokens: false)
        for token in tokens {
            _ = handler.onToken(token, logProbabilities: nil) {
                events.append($0)
                return true
            }
        }
        _ = handler.onGenerationEnd {
            events.append($0)
            return true
        }
        events.append(handler.infoEvent(.init(
            promptTokenCount: 10, generationTokenCount: tokens.count,
            promptTime: 0, generationTime: 0, stopReason: .stop
        )))
        var round = MLXChatRound(request: request)
        for event in events { try round.append(event) { _ in } }
        return try round.completedResponse()
    }

    // Split every delimiter across tokens while exercising the real MLX stream and schema decoders.
    private nonisolated struct ScalarTokenizer: MLXLMCommon.Tokenizer {
        var bosToken: String? { nil }
        var eosToken: String? { nil }
        var unknownToken: String? { nil }

        func encode(text: String, addSpecialTokens: Bool) -> [Int] {
            text.unicodeScalars.map { Int($0.value) }
        }

        func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
            String(String.UnicodeScalarView(tokenIds.compactMap { UnicodeScalar($0) }))
        }

        func convertTokenToId(_ token: String) -> Int? { nil }
        func convertIdToToken(_ id: Int) -> String? { nil }

        func applyChatTemplate(
            messages: [MLXLMCommon.Message],
            tools: [MLXLMCommon.ToolSpec]?,
            additionalContext: [String: any Sendable]?
        ) throws -> [Int] {
            throw MLXChatError.unavailable
        }
    }
}
