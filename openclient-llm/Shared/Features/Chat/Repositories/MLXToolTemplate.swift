//
//  MLXToolTemplate.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import Hub
import MLXLMCommon

nonisolated struct MLXToolTemplate: Sendable {
    let format: ToolCallFormat

    static let openingTags = Set(ToolCallFormat.allCases.compactMap { $0.createParser().startTag })

    // The store verifies the installation, including file digests, before either caller inspects it.
    static func resolve(in directory: URL) -> Self? {
        guard directory.isFileURL else { return nil }
        let config: Config
        if FileManager.default.fileExists(atPath: directory.appending(component: "tokenizer_config.json").path) {
            guard let data = read("tokenizer_config.json", in: directory, limit: 2_000_000),
                  let decoded = try? JSONDecoder().decode(Config.self, from: data), decoded.dictionary() != nil,
                  decoded.chatTemplate.isNull() || DeviceModelTokenizer.hasTemplate(decoded) else { return nil }
            config = decoded
        } else {
            config = [:]
        }
        let embedded = selectedTemplate(config)
        let template: String
        if FileManager.default.fileExists(atPath: directory.appending(component: "chat_template.jinja").path) {
            guard let data = read("chat_template.jinja", in: directory, limit: 512_000),
                  let sidecar = String(data: data, encoding: .utf8) else { return nil }
            template = sidecar
        } else if FileManager.default.fileExists(atPath: directory.appending(component: "chat_template.json").path) {
            guard let data = read("chat_template.json", in: directory, limit: 512_000),
                  let sidecar = try? JSONDecoder().decode(Config.self, from: data),
                  let text = sidecar.chatTemplate.string() else { return nil }
            template = text
        } else if let embedded {
            template = embedded
        } else {
            return nil
        }

        // Transformers prefers sidecars. MLX 3.33 consults the embedded template first and ignores JSON sidecars.
        // LFM2.5 can render the call markers without the older list marker used by SDK inference.
        let inferred = ToolCallFormat.inferred(fromChatTemplate: template)
            ?? (template.contains("<|tool_call_start|>") ? .lfm2 : nil)
        let declared = config.toolParserType.string().flatMap { ToolCallFormat(toolParserType: $0) }
        guard config.toolParserType.isNull() || declared != nil,
              let format = inferred ?? declared,
              declared == nil || declared == format,
              Self.supports(template, format: format) else { return nil }
        if let embedded, embedded != template,
           let other = ToolCallFormat.inferred(fromChatTemplate: embedded), other != format { return nil }
        return Self(format: format)
    }

    private static func selectedTemplate(_ config: Config) -> String? {
        guard let list = config.chatTemplate.array() else { return config.chatTemplate.string() }
        return list.first { $0["name"].string() == "tool_use" }?["template"].string()
            ?? list.first { $0["name"].string() == "default" }?["template"].string()
    }

    func runtimeFormat(_ configured: ToolCallFormat?) throws -> ToolCallFormat {
        if configured == .qwen35, format == .xmlFunction || format == .json { return .qwen35 }
        // A verified template can supply the format when MLX has no hint (JSON sidecars or LFM2.5).
        guard configured == nil || configured == format else { throw MLXChatError.unsupportedTools }
        return format
    }

    // Parser hints and model identities alone do not establish support for definitions, history and results.
    private static func supports(_ template: String, format: ToolCallFormat) -> Bool {
        let text = template.replacing(/\[['"](\w+)['"]\]/) { ".\($0.1)" }
            .replacing(/\.get\(['"](\w+)['"]\)/) { ".\($0.1)" }
        guard text.contains(/\btools\b/), text.contains(".tool_calls"), text.contains(".content"),
              text.contains(".function"), text.contains(".arguments"), text.contains(".role"),
              text.contains(".name") || format == .kimiK2 else { return false }
        let markers = requiredMarkers(format, in: text)
        let parser = format.createParser()
        guard let start = parser.startTag, text.contains(start), !markers.isEmpty,
              !openingTags.contains(where: { $0 != start && text.contains($0) }),
              markers.allSatisfy({ text.contains($0) }) else { return false }
        return parser.endTag.map { text.contains($0) } ?? (format == .mistral)
    }

    private static func requiredMarkers(_ format: ToolCallFormat, in text: String) -> [String] {
        switch format {
        case .json, .xmlFunction, .glm4, .miniCPM5:
            return xmlMarkers(format, in: text)
        case .gemma:
            return ["<start_function_declaration>", "<end_function_declaration>", "<escape>", "call:",
                    "<start_function_response>", "<end_function_response>"]
        case .gemma4:
            return ["<|tool>", "<tool|>", "<|\"|>", "call:", "<|tool_response>", "<tool_response|>"]
        case .lfm2:
            if text.contains("<|tool_list_start|>") {
                return ["tojson", "<|tool_list_end|>", "<|tool_response_start|>", "<|tool_response_end|>"]
            }
            guard text.contains(/<\|im_start\|>["']\s*[+~]\s*\w+\.role/) else { return [] }
            return ["in tools", "tojson", "<|im_end|>"]
        case .kimiK2:
            return ["tojson", ".id", ".tool_call_id", "<|tool_call_begin|>", "<|tool_call_argument_begin|>",
                    "<|tool_call_end|>"]
        case .mistral:
            return ["tojson", "[AVAILABLE_TOOLS]", "[/AVAILABLE_TOOLS]", "[ARGS]",
                    "[TOOL_RESULTS]", "[/TOOL_RESULTS]"]
        default:
            return []
        }
    }

    private static func xmlMarkers(_ format: ToolCallFormat, in text: String) -> [String] {
        guard text.contains("in tools"), text.contains("tojson"), text.contains(/\.role\s*==\s*["']tool["']/),
              text.contains("<tool_response>"), text.contains("</tool_response>") else { return [] }
        switch format {
        case .json where !text.contains("<function=") && !text.contains("<arg_key>"):
            return ["<tool_call>", "</tool_call>"]
        case .xmlFunction where !text.contains("<arg_key>"):
            return ["<function=", "</function>", "<parameter=", "</parameter>"]
        case .glm4 where !text.contains("<function="):
            return ["<arg_key>", "</arg_key>", "<arg_value>", "</arg_value>"]
        case .miniCPM5 where !text.contains("<tool_call>"):
            return ["<param name=\"", "</param>"]
        default:
            return []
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
