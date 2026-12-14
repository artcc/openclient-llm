//
//  MLXChatRound.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import MLXLMCommon

nonisolated struct MLXChatRound {
    private let isAgent: Bool
    private let allowedNames: Set<String>
    private var ids: Set<String> = []
    private var calls: [ToolCall] = []
    private var text = ""
    private var reasoning = ""
    private var completion: GenerateCompletionInfo?

    init(request: MLXChatRequest) {
        isAgent = request.isAgent
        allowedNames = Set(request.tools.map(\.function.name))
    }

    mutating func append(_ event: Generation, emit: (AgentCompletionEvent) -> Void) throws {
        guard completion == nil else { throw MLXChatError.invalidResponse }
        switch event {
        case .chunk(let delta):
            guard calls.isEmpty, !delta.isEmpty else { return }
            text += delta
            emit(.token(delta))
        case .reasoning(let delta):
            guard calls.isEmpty, !delta.isEmpty else { return }
            reasoning += delta
            emit(.reasoning(delta))
        case .toolCall(let call):
            try detectTools(emit: emit)
            try append(call)
        case .rejectedToolCall:
            try detectTools(emit: emit)
            throw AgentStreamError.invalidResponse
        case .info(let info):
            guard info.rejectedToolCallCount == 0, info.recoveredToolCallCount == 0 else {
                try detectTools(emit: emit)
                throw AgentStreamError.invalidResponse
            }
            completion = info
        case .steering:
            throw MLXChatError.invalidResponse
        }
    }

    func completedResponse() throws -> ChatCompletionResponse {
        guard let completion else { throw MLXChatError.invalidResponse }
        let finish: String
        switch completion.stopReason {
        case .cancelled, .interrupted: throw CancellationError()
        case .steered: throw MLXChatError.invalidResponse
        case .length:
            guard calls.isEmpty else { throw AgentStreamError.invalidResponse }
            finish = "length"
        case .stop:
            finish = calls.isEmpty ? "stop" : "tool_calls"
        }
        guard isAgent || !text.isEmpty || !reasoning.isEmpty else { throw MLXChatError.invalidResponse }
        let message = ChatCompletionResponse.Message(
            role: "assistant",
            content: calls.isEmpty && !text.isEmpty ? text : nil,
            reasoningContent: calls.isEmpty && !reasoning.isEmpty ? reasoning : nil,
            images: nil,
            toolCalls: calls.isEmpty ? nil : calls
        )
        let prompt = completion.promptTokenCount
        let generated = completion.generationTokenCount
        return ChatCompletionResponse(
            id: UUID().uuidString,
            choices: [.init(message: message, finishReason: finish)],
            usage: .init(promptTokens: prompt, completionTokens: generated, totalTokens: prompt + generated)
        )
    }

    private func detectTools(emit: (AgentCompletionEvent) -> Void) throws {
        guard isAgent else { throw MLXChatError.invalidResponse }
        if calls.isEmpty { emit(.toolCallsDetected) }
        guard !allowedNames.isEmpty else { throw AgentStreamError.iterationLimitReached }
    }

    private mutating func append(_ call: MLXLMCommon.ToolCall) throws {
        let id = call.id ?? UUID().uuidString
        let name = call.function.name
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              ids.insert(id).inserted, !name.isEmpty, allowedNames.contains(name) else {
            throw AgentStreamError.invalidResponse
        }
        let data = try JSONEncoder().encode(call.function.arguments)
        guard data.count <= 65_536 else { throw AgentStreamError.invalidResponse }
        guard let arguments = String(data: data, encoding: .utf8) else { throw AgentStreamError.invalidResponse }
        let function = ToolCallFunction(name: name, arguments: arguments)
        calls.append(ToolCall(id: id, type: "function", function: function))
    }
}
