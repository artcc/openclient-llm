//
//  AppleChatRound.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import FoundationModels

nonisolated struct AppleChatRound {
    private let decision: AppleChatDecision?
    private var text = ""
    private var toolName: String?

    init(decision: AppleChatDecision?) {
        self.decision = decision
    }

    mutating func receive(_ snapshot: GeneratedContent, emit: (AgentCompletionEvent) throws -> Void) throws {
        try Task.checkCancellation()
        guard decision != nil else {
            guard case .string(let value) = snapshot.kind else { throw AppleChatError.invalidResponse }
            try append(value, emit: emit)
            return
        }
        // Partial snapshots may not have a value for the selected property yet.
        guard case .structure(let fields, let keys) = snapshot.kind else { return }
        if let name = keys.first(where: { $0 != AppleChatDecision.answer }) {
            if toolName == nil {
                toolName = name
                try emit(.toolCallsDetected)
            }
            guard keys.count == 1, toolName == name else { throw AppleChatError.invalidResponse }
        } else if let answer = fields[AppleChatDecision.answer], case .string(let value) = answer.kind {
            guard toolName == nil else { throw AppleChatError.invalidResponse }
            try append(value, emit: emit)
        }
    }

    // Called only after stream.collect() succeeds. Snapshots can never authorize or complete a call.
    mutating func completion(
        _ final: GeneratedContent,
        usage: TokenUsage?,
        emit: (AgentCompletionEvent) throws -> Void
    ) throws -> ChatCompletionResponse {
        try receive(final, emit: emit)
        var call: ToolCall?
        if let decision {
            guard final.isComplete, case .structure(let fields, let keys) = final.kind,
                  keys.count == 1, fields.count == 1, let key = keys.first, let value = fields[key] else {
                throw AppleChatError.invalidResponse
            }
            if let toolName {
                guard key == toolName else { throw AppleChatError.invalidResponse }
                call = try decision.call(name: toolName, arguments: value)
            } else {
                guard key == AppleChatDecision.answer, case .string = value.kind else {
                    throw AppleChatError.invalidResponse
                }
            }
        }
        let message = ChatCompletionResponse.Message(
            role: "assistant", content: call == nil ? text : nil,
            reasoningContent: nil, images: nil, toolCalls: call.map { [$0] }
        )
        return ChatCompletionResponse(
            id: UUID().uuidString,
            choices: [.init(message: message, finishReason: call == nil ? "stop" : "tool_calls")],
            usage: usage.map {
                .init(promptTokens: $0.promptTokens, completionTokens: $0.completionTokens, totalTokens: $0.totalTokens)
            }
        )
    }

    private mutating func append(_ snapshot: String, emit: (AgentCompletionEvent) throws -> Void) throws {
        // A new scalar can extend the last visible grapheme, so compare UTF-8 rather than Characters.
        guard snapshot.utf8.starts(with: text.utf8) else { throw AppleChatError.invalidResponse }
        let suffix = snapshot.utf8.dropFirst(text.utf8.count)
        guard !suffix.isEmpty else { return }
        guard let delta = String(bytes: suffix, encoding: .utf8) else { throw AppleChatError.invalidResponse }
        text = snapshot
        try emit(.token(delta))
    }
}
