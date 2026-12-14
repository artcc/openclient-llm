//
//  MLXChatRequest.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import MLXLMCommon

nonisolated struct MLXChatRequest: Sendable {
    enum Mode: Sendable {
        case text
        case summary
        case agent([ToolDefinition])
    }

    let messages: [ChatMessage]
    let parameters: ModelParameters
    let mode: Mode

    var tools: [ToolDefinition] {
        if case .agent(let definitions) = mode { return definitions }
        return []
    }

    var isAgent: Bool {
        if case .agent = mode { return true }
        return false
    }

    var isSummary: Bool {
        if case .summary = mode { return true }
        return false
    }

    func generationParameters(
        inputTokens: Int, window: Int,
        defaults: MLXGenerationDefaults = .init(),
        sampling: GenerationConfigFile? = nil
    ) throws -> GenerateParameters {
        guard window > 0, inputTokens > 0, inputTokens <= ContextWindowBuilder().usableInputTokens(for: window) else {
            throw MLXChatError.contextExceeded
        }
        let requested = parameters.maxTokens ?? defaults.outputTokens(inputTokens: inputTokens)
        let output = min(requested ?? window, defaults.outputLimit ?? window, window - inputTokens)
        guard output > 0 else { throw MLXChatError.contextExceeded }
        var result = defaults.samplingParameters(sampling)
        result.maxTokens = output
        result.toolCallPolicy = .init(recovery: .disabled, validation: .strict)
        if let temperature = parameters.temperature {
            guard temperature.isFinite else { throw MLXChatError.invalidResponse }
            result.temperature = Float(min(2, max(0, temperature)))
        }
        if let topP = parameters.topP {
            guard topP.isFinite else { throw MLXChatError.invalidResponse }
            result.topP = Float(min(1, max(0, topP)))
        }
        return result
    }

    func templateTools() throws -> [MLXLMCommon.ToolSpec] {
        var names = Set<String>()
        return try tools.map { tool in
            try Task.checkCancellation()
            let name = tool.function.name
            guard tool.type == "function", !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  names.insert(name).inserted, tool.function.parameters.type == "object",
                  name == Self.escaped(name) else { throw MLXChatError.unsupportedTools }
            return try Self.object(JSONEncoder().encode(tool))
        }
    }

    func templateMessages() throws -> [MLXLMCommon.Message] {
        guard let last = messages.last else { throw MLXChatError.invalidResponse }
        if !isSummary, last.role == .user, last.attachments.contains(where: { $0.type == .image }) {
            throw MLXChatError.unsupportedImage
        }
        let history = isAgent ? try validatedTranscript() : messages
        return try history.map { message in
            try Task.checkCancellation()
            var result: MLXLMCommon.Message = [
                "role": message.role.rawValue,
                "content": try Self.content(message)
            ]
            if message.role == .assistant, let calls = message.toolCalls, !calls.isEmpty {
                result["tool_calls"] = try calls.map(Self.historicalCall)
            }
            if message.role == .tool {
                result["tool_call_id"] = message.toolCallId.map(Self.escaped)
                result["name"] = message.toolName.map(Self.escaped)
            }
            return result
        }
    }
}

private nonisolated extension MLXChatRequest {
    // These templates associate results by position, even when OpenClient carries explicit call IDs.
    func validatedTranscript() throws -> [ChatMessage] {
        var history = messages
        var pending: ArraySlice<ToolCall> = []
        for (index, message) in messages.enumerated() {
            try Task.checkCancellation()
            let calls = message.toolCalls ?? []
            if message.role == .tool {
                guard calls.isEmpty, let expected = pending.popFirst(), message.toolCallId == expected.id,
                      message.toolName == nil || message.toolName == expected.function.name else {
                    throw AgentStreamError.invalidResponse
                }
                if message.toolName == nil { history[index].toolName = expected.function.name }
            } else {
                guard pending.isEmpty else { throw AgentStreamError.invalidResponse }
                if calls.isEmpty { continue }
                guard message.role == .assistant, Set(calls.map(\.id)).count == calls.count,
                      calls.allSatisfy({ call in
                          call.type == "function" && !call.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              && !call.function.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      }) else { throw AgentStreamError.invalidResponse }
                pending = calls[...]
            }
        }
        guard pending.isEmpty else { throw AgentStreamError.invalidResponse }
        return history
    }

    static func content(_ message: ChatMessage) throws -> String {
        var parts = [message.content]
        for attachment in message.attachments {
            try Task.checkCancellation()
            switch attachment.type {
            case .image:
                parts.append("[Image reference only, pixels unavailable: \(attachment.id.uuidString)]")
            case .pdf:
                guard let data = attachment.transientData ?? (try? AttachmentRepository().load(attachment: attachment))
                else { throw MLXChatError.unreadableDocument }
                let text = PDFTextExtractor.extract(from: data)
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw MLXChatError.unreadableDocument
                }
                parts.append("[Document: \(attachment.fileName)]\n\(text)")
            }
        }
        return escaped(parts.joined(separator: "\n\n"))
    }

    static func historicalCall(_ call: ToolCall) throws -> MLXLMCommon.Message {
        let raw = call.function.arguments
        let arguments: any Sendable
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            arguments = [String: any Sendable]()
        } else {
            do {
                arguments = try object(Data(raw.utf8), escapeKeys: true)
            } catch is DecodingError {
                // A server transcript can include a rejected call and its validation error. Keep it as data.
                arguments = escaped(raw)
            }
        }
        let function: MLXLMCommon.Message = [
            "name": escaped(call.function.name),
            "arguments": arguments
        ]
        return ["type": "function", "id": escaped(call.id), "function": function]
    }

    // Templates can interpolate documents, historical arguments and untrusted tool results verbatim.
    static func escaped(_ text: String) -> String {
        guard text.contains("<") || text.contains("[") else { return text }
        let tags = [
            "<|", "<tool_call>", "</tool_call>", "<tool_response>", "</tool_response>",
            "<function=", "<function name=", "</function>", "<parameter=", "</parameter>", "<param name=", "</param>",
            "<arg_key>", "</arg_key>", "<arg_value>", "</arg_value>", "<tool_sep>", "<tool_def_sep>",
            "<start_function_", "<end_function_", "<escape>", "<start_of_turn>", "<end_of_turn>",
            "<tool_call|>", "<tool_response|>", "<tool|>", "<turn|>", "<channel|>"
        ]
        var result = text
        if text.contains("<") {
            for tag in tags where result.contains(tag) {
                result = result.replacingOccurrences(of: tag, with: "\\u003c" + tag.dropFirst())
            }
        }
        guard result.contains("[") else { return result }
        let control = #/\[(/?AVAILABLE_TOOLS|TOOL_CALLS|ARGS|CALL_ID|/?TOOL_RESULTS|/?INST|/?SYSTEM_PROMPT)\]/#
        return result.replacing(control) { "\\u005b\($0.1)]" }
    }

    static func object(_ data: Data, escapeKeys: Bool = false) throws -> [String: any Sendable] {
        let fields = try JSONDecoder().decode([String: MCPCallValue].self, from: data)
        return try templateObject(fields, escapeKeys: escapeKeys)
    }

    static func templateObject(_ fields: [String: MCPCallValue], escapeKeys: Bool) throws -> [String: any Sendable] {
        var result: [String: any Sendable] = [:]
        for (key, value) in fields {
            let name = escapeKeys ? escaped(key) : key
            guard !result.keys.contains(name), escapeKeys || escaped(key) == key else {
                throw AgentStreamError.invalidResponse
            }
            result[name] = try templateValue(value, escapeKeys: escapeKeys)
        }
        return result
    }

    // Jinja expects native scalars and containers, including nested MCP schemas and call arguments.
    static func templateValue(_ value: MCPCallValue, escapeKeys: Bool) throws -> any Sendable {
        switch value {
        case .string(let text): escaped(text)
        case .bool(let flag): flag
        case .int(let number): number
        case .decimal(let number): NSDecimalNumber(decimal: number).doubleValue
        case .array(let array): try array.map { try templateValue($0, escapeKeys: escapeKeys) }
        case .object(let dictionary): try templateObject(dictionary, escapeKeys: escapeKeys)
        case .null: Optional<String>.none as any Sendable
        }
    }
}
