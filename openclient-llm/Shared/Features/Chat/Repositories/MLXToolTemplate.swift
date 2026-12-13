//
//  MLXToolTemplate.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import MLXLMCommon

nonisolated enum MLXToolTemplate: Sendable {
    case framedJSON
    case xmlFunction

    // The store verifies the installation, including file digests, before either caller inspects it.
    static func resolve(in directory: URL) -> Self? {
        guard directory.isFileURL,
              let data = read("tokenizer_config.json", in: directory, limit: 2_000_000),
              let config = try? JSONDecoder().decode(MLXTokenizerConfiguration.self, from: data) else { return nil }
        let template: String
        if FileManager.default.fileExists(atPath: directory.appending(component: "chat_template.jinja").path) {
            // swift-transformers prefers the sidecar, while MLX infers from the embedded template first.
            guard let data = read("chat_template.jinja", in: directory, limit: 512_000),
                  let sidecar = String(data: data, encoding: .utf8) else { return nil }
            template = sidecar
        } else if let embedded = config.chatTemplate {
            template = embedded
        } else {
            return nil
        }

        guard let format = ToolCallFormat.inferred(fromChatTemplate: template),
              let dialect = Self(template: template, format: format) else { return nil }
        if let parser = config.toolParserType {
            guard ToolCallFormat(toolParserType: parser) == format else { return nil }
        } else if let embedded = config.chatTemplate,
                  ToolCallFormat.inferred(fromChatTemplate: embedded) != format {
            return nil
        }
        return dialect
    }

    func accepts(_ format: ToolCallFormat?) -> Bool {
        switch self {
        case .framedJSON: format == .json || format == .qwen35
        case .xmlFunction: format == .xmlFunction || format == .qwen35
        }
    }

    // MLX 3.33's .json also promotes unframed JSON, even with recovery disabled. The .qwen35
    // decoder requires tags; the handler additionally checks the dialect and original call ID.
    var decoderFormat: ToolCallFormat {
        switch self {
        case .framedJSON: .qwen35
        case .xmlFunction: .xmlFunction
        }
    }

    func matches(_ call: MLXLMCommon.ToolCall, source: String) -> Bool {
        let close = "</tool_call>"
        let source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard source.hasSuffix(close),
              let start = source.range(of: "<tool_call>", options: .backwards) else { return false }
        let body = source[start.upperBound...].dropLast(close.count).trimmingCharacters(in: .whitespacesAndNewlines)
        switch self {
        case .framedJSON:
            // The SDK silently replaces duplicate or blank IDs, accepts stringified arguments and
            // normalizes values. Require an exact match to the template's original JSON object.
            let data = Data(body.utf8)
            guard let object = try? JSONDecoder().decode([String: MLXLMCommon.JSONValue].self, from: data),
                  object["name"] == .string(call.function.name),
                  object["arguments"] == .object(call.function.arguments),
                  let canonical = try? JSONEncoder().encode(object),
                  Self.separatorCount(data) == Self.separatorCount(canonical) else { return false }
            if let id = object["id"] {
                guard let supplied = call.id else { return false }
                return object.count == 3 && id == .string(supplied)
            }
            return object.count == 2
        case .xmlFunction:
            // The canonical SDK parser checks structure but collapses repeated parameter names.
            return body.hasPrefix("<function=\(call.function.name)>") && body.hasSuffix("</function>")
                && body.ranges(of: "<parameter=").count == call.function.arguments.count
        }
    }

    // Foundation can silently discard duplicate keys and trailing commas. Both remove structural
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

    private init?(template: String, format: ToolCallFormat) {
        // A parser hint alone doesn't establish that the template renders definitions, calls and results.
        let markers = [
            "in tools", "tojson", "message.tool_calls", "message.content",
            "tool_call.function", "tool_call.name", "tool_call.arguments",
            "<tool_call>", "</tool_call>", "<tool_response>", "</tool_response>"
        ]
        guard markers.allSatisfy({ template.contains($0) }),
              template.contains(/message\.role\s*==\s*["']tool["']/) else { return nil }
        switch format {
        case .json where !template.contains("<function="):
            self = .framedJSON
        case .xmlFunction where template.contains("<parameter=") && template.contains("</parameter>")
            && template.contains("</function>"):
            self = .xmlFunction
        default:
            return nil
        }
    }

    private static func read(_ name: String, in directory: URL, limit: Int) -> Data? {
        let url = directory.appending(component: name)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, (1...limit).contains(size.intValue) else { return nil }
        return try? Data(contentsOf: url)
    }
}

private nonisolated struct MLXTokenizerConfiguration: Decodable {
    let chatTemplate: String?
    let toolParserType: String?

    enum CodingKeys: String, CodingKey {
        case chatTemplate = "chat_template"
        case toolParserType = "tool_parser_type"
    }
}
