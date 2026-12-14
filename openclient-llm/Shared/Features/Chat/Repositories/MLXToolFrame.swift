//
//  MLXToolFrame.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import MLXLMCommon

// Verify an SDK event against its original frame. Some native parsers drop extra calls, duplicate
// fields or malformed suffixes before schema validation. Never construct a function from text.
nonisolated struct MLXToolFrame {
    private let call: MLXLMCommon.ToolCall
    private var body: Substring

    static func verified(
        _ call: MLXLMCommon.ToolCall, format: ToolCallFormat, source: String, first: Bool
    ) -> MLXLMCommon.ToolCall? {
        let parser = format.createParser()
        guard let start = parser.startTag, let range = source.range(of: start) else { return nil }
        let prefix = source[..<range.lowerBound]
        guard prefix.allSatisfy(\.isWhitespace) || (first && prefix.last?.isNewline == true
            && !prefix.contains("```") && !prefix.contains("~~~")
            && !MLXToolTemplate.openingTags.contains(where: { prefix.contains($0) })) else { return nil }
        var payload = source[range.upperBound...]
        while payload.last?.isWhitespace == true { payload = payload.dropLast() }
        if let end = parser.endTag {
            guard payload.hasSuffix(end) else { return nil }
            payload = payload.dropLast(end.count)
            guard !payload.contains(end) else { return nil }
        } else if format != .mistral {
            return nil
        }
        guard !payload.contains(start) else { return nil }
        let text = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        var frame = Self(call: call, body: text[...])
        return frame.verify(format)
    }

    private mutating func verify(_ format: ToolCallFormat) -> MLXLMCommon.ToolCall? {
        let name = call.function.name
        let matches: Bool
        switch format {
        case .json where body.first == "{", .qwen35 where body.first == "{":
            matches = matchesJSON()
        case .xmlFunction, .qwen35:
            matches = consume("<function=\(name)>")
                && parameters(open: "<parameter=", keyEnd: ">", close: "</parameter>", terminator: "</function>")
        case .miniCPM5:
            matches = consume("\(name)\">")
                && parameters(open: "<param name=\"", keyEnd: "\">", close: "</param>", terminator: "")
        case .glm4:
            matches = consume(name) && !call.function.arguments.isEmpty
                && parameters(open: "<arg_key>", keyEnd: "</arg_key>", close: "</arg_value>", terminator: "")
        case .gemma, .gemma4:
            let marker = format == .gemma ? "<escape>" : "<|\"|>"
            matches = consume("call:\(name){") && fields(marker: marker, terminator: "}")
        case .lfm2:
            matches = consume("[\(name)(") && fields(marker: nil, terminator: ")]")
        case .kimiK2:
            return kimiCall()
        case .mistral:
            matches = matchesMistral()
        default:
            return nil
        }
        return matches ? call : nil
    }

    private func matchesJSON() -> Bool {
        guard case .object(var object) = Self.json(body),
              object.removeValue(forKey: "name") == .string(call.function.name),
              object.removeValue(forKey: "arguments") == .object(call.function.arguments) else { return false }
        if let id = object.removeValue(forKey: "id") {
            guard let supplied = call.id, id == .string(supplied) else { return false }
        }
        return object.isEmpty
    }

    private mutating func matchesMistral() -> Bool {
        guard consume(call.function.name) else { return false }
        skipWhitespace()
        if consume("[CALL_ID]") {
            guard let id = call.id, !id.isEmpty, !id.contains("["), consume(id) else { return false }
            skipWhitespace()
        }
        return consume("[ARGS]") && Self.json(body) == .object(call.function.arguments)
    }

    private mutating func kimiCall() -> MLXLMCommon.ToolCall? {
        // Kimi renders the full functions.name:index as the ID on the next turn. MLX drops it.
        let prefix = "functions.\(call.function.name):"
        guard consume("<|tool_call_begin|>\(prefix)"),
              let index = field(until: "<|tool_call_argument_begin|>"),
              !index.isEmpty, index.allSatisfy({ $0.isASCII && $0.isNumber }),
              let arguments = field(until: "<|tool_call_end|>"), body.isEmpty,
              Self.json(arguments) == .object(call.function.arguments) else { return nil }
        return .init(function: call.function, id: prefix + index)
    }

    private mutating func parameters(open: String, keyEnd: String, close: String, terminator: String) -> Bool {
        var remaining = call.function.arguments
        skipWhitespace()
        while consume(open) {
            guard let key = field(until: keyEnd), !key.isEmpty, !key.contains("<"),
                  let value = remaining.removeValue(forKey: String(key)) else { return false }
            if open == "<arg_key>" {
                skipWhitespace()
                guard consume("<arg_value>") else { return false }
            }
            guard let raw = parameterValue(open: open, close: close) else { return false }
            if case .string(let string) = value {
                guard raw == string else { return false }
            } else if Self.json(raw) != value {
                return false
            }
            skipWhitespace()
        }
        return remaining.isEmpty && body == terminator
    }

    private mutating func parameterValue(open: String, close: String) -> Substring? {
        guard var raw = field(until: close), !raw.contains(open) else { return nil }
        if open == "<parameter=" {
            guard !raw.contains("<function="), !raw.contains("</function>") else { return nil }
            if raw.first == "\n" { raw = raw.dropFirst() }
            if raw.last == "\n" { raw = raw.dropLast() }
        } else if open == "<param name=\"", raw.hasPrefix("<![CDATA["), raw.hasSuffix("]]>") {
            raw = raw.dropFirst(9).dropLast(3)
            guard !raw.contains("]]>") else { return nil }
        } else {
            guard !raw.contains("<") else { return nil }
            raw = raw.drop(while: \.isWhitespace)
            while raw.last?.isWhitespace == true { raw = raw.dropLast() }
        }
        return raw
    }

    // Accept only whole, canonical fields. Python expressions, wrapper repair and multi-call lists
    // cannot be checked against the single function returned by these SDK parsers.
    private mutating func fields(marker: String?, terminator: String) -> Bool {
        var remaining = call.function.arguments
        skipWhitespace()
        while !remaining.isEmpty {
            guard let key = field(until: marker == nil ? "=" : ":"),
                  key.wholeMatch(of: /[a-zA-Z_][a-zA-Z0-9_.-]*/) != nil,
                  let value = remaining.removeValue(forKey: String(key)) else { return false }
            skipWhitespace()
            if case .string(let string) = value, let marker {
                guard !string.contains(marker), consume(marker + string + marker) else { return false }
            } else if !consumeLiteral(value, python: marker == nil) {
                return false
            }
            skipWhitespace()
            if !remaining.isEmpty {
                guard consume(",") else { return false }
                skipWhitespace()
            }
        }
        return body == terminator
    }

    private mutating func consumeLiteral(_ value: MLXLMCommon.JSONValue, python: Bool) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        guard let data = try? encoder.encode(value), let literal = String(data: data, encoding: .utf8) else {
            return false
        }
        if consume(literal) { return true }
        guard python else { return false }
        switch value {
        case .bool(let flag): return consume(flag ? "True" : "False")
        case .null: return consume("None")
        case .string(let text):
            let escaped = text.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
            return consume("'\(escaped)'")
        default: return false
        }
    }

    private mutating func consume(_ literal: String) -> Bool {
        guard body.hasPrefix(literal) else { return false }
        body = body.dropFirst(literal.count)
        return true
    }

    private mutating func field(until delimiter: String) -> Substring? {
        guard let range = body.range(of: delimiter) else { return nil }
        let result = body[..<range.lowerBound]
        body = body[range.upperBound...]
        return result
    }

    private mutating func skipWhitespace() {
        body = body.drop(while: \.isWhitespace)
    }

    private static func json(_ text: Substring) -> MLXLMCommon.JSONValue? {
        let data = Data(text.utf8)
        guard let value = try? JSONDecoder().decode(MLXLMCommon.JSONValue.self, from: data),
              let canonical = try? JSONEncoder().encode(value),
              separatorCount(data) == separatorCount(canonical) else { return nil }
        return value
    }

    // Foundation silently discards duplicate keys and trailing commas. Both remove structural
    // separators on a decode/encode round trip. Ignore punctuation inside JSON strings.
    private static func separatorCount(_ data: Data) -> Int {
        var insideString = false
        var escaped = false
        var count = 0
        for byte in data {
            if escaped {
                escaped = false
            } else if byte == UInt8(ascii: "\\") {
                escaped = true
            } else if byte == UInt8(ascii: "\"") {
                insideString.toggle()
            } else if !insideString && (byte == UInt8(ascii: ",") || byte == UInt8(ascii: ":")) {
                count += 1
            }
        }
        return count
    }
}
