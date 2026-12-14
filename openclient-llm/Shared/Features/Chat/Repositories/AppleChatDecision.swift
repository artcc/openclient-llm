//
//  AppleChatDecision.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import FoundationModels

/// One constrained choice per round: {"answer": "..."} or {"tool_name": { ...arguments }}.
nonisolated struct AppleChatDecision: Sendable {
    static let answer = "answer"
    let schema: GenerationSchema
    private let requiredKeys: [String: Set<String>]

    init(tools: [ToolDefinition]) throws {
        var choices = [
            DynamicGenerationSchema(name: "Answer", properties: [
                .init(name: Self.answer, description: "Reply directly to the user.", schema: .init(type: String.self))
            ])
        ]
        var required: [String: Set<String>] = [:]
        for (index, tool) in tools.enumerated() {
            try Task.checkCancellation()
            let function = tool.function
            let name = function.name
            guard tool.type == "function", !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  name != Self.answer, required[name] == nil else { throw AppleChatError.unsupportedTools }
            // MCP parameters encode their original schema, not the empty typed properties of the wrapper.
            let data = try JSONEncoder().encode(function.parameters)
            let parameters = try JSONDecoder().decode(MCPJSONSchema.self, from: data)
            guard Self.type(of: parameters) == "object" else { throw AppleChatError.unsupportedTools }
            let arguments = try Self.schema(for: parameters, name: "Arguments\(index)", depth: 0)
            required[name] = Set(parameters.required ?? [])
            choices.append(.init(name: "Call\(index)", properties: [
                .init(name: name, description: function.description, schema: arguments)
            ]))
        }
        let root = DynamicGenerationSchema(
            name: "NextAction",
            description: "Answer or request one necessary tool. Never repeat a completed or denied call.",
            anyOf: choices
        )
        schema = try GenerationSchema(root: root, dependencies: [])
        requiredKeys = required
    }

    func call(name: String, arguments: GeneratedContent) throws -> ToolCall {
        guard let required = requiredKeys[name], arguments.isComplete,
              case .structure(let fields, _) = arguments.kind,
              required.isSubset(of: fields.keys) else { throw AppleChatError.invalidResponse }
        let json = arguments.jsonString
        guard json.utf8.count <= 65_536 else { throw AppleChatError.invalidResponse }
        return ToolCall(id: UUID().uuidString, type: "function", function: .init(name: name, arguments: json))
    }
}

private nonisolated extension AppleChatDecision {
    static func type(of input: MCPJSONSchema) -> String {
        if let type = input.type { return type }
        if input.properties != nil || input.required != nil || input.additionalProperties != nil { return "object" }
        return input.items == nil ? "string" : "array"
    }

    static func schema(for input: MCPJSONSchema, name: String, depth: Int) throws -> DynamicGenerationSchema {
        try Task.checkCancellation()
        guard depth <= 10 else { throw AppleChatError.unsupportedTools }
        if let choices = alternatives(for: input) {
            return try choiceSchema(choices, name: name, depth: depth)
        }
        switch type(of: input) {
        case "object": return try objectSchema(for: input, name: name, depth: depth)
        case "array":
            let element = try input.items.map { try schema(for: $0, name: "\(name)Item", depth: depth + 1) }
            return .init(arrayOf: element ?? .init(type: String.self))
        case "string": return try stringSchema(allowed: input.stringChoices)
        case "integer": return .init(type: Int.self)
        case "number": return .init(type: Double.self)
        case "boolean": return .init(type: Bool.self)
        case "null": return .null
        default: throw AppleChatError.unsupportedTools
        }
    }

    static func alternatives(for input: MCPJSONSchema) -> [MCPJSONSchema]? {
        guard let choices = input.anyOf else { return nil }
        guard type(of: input) == "object" else { return input.type == nil ? choices : nil }
        // JSON Schema applies sibling constraints to every alternative.
        return choices.compactMap { choice in
            guard choice.type == nil || choice.type == "object" else { return nil }
            return MCPJSONSchema(
                type: "object",
                properties: (input.properties ?? [:]).merging(choice.properties ?? [:]) { _, branch in branch },
                required: (input.required ?? []) + (choice.required ?? []),
                description: choice.description, items: nil, enum: nil,
                additionalProperties: choice.additionalProperties ?? input.additionalProperties,
                anyOf: choice.anyOf
            )
        }
    }

    static func choiceSchema(_ choices: [MCPJSONSchema], name: String, depth: Int) throws -> DynamicGenerationSchema {
        guard !choices.isEmpty else { throw AppleChatError.unsupportedTools }
        let alternatives = try choices.enumerated().map { index, choice in
            try schema(for: choice, name: "\(name)Choice\(index)", depth: depth + 1)
        }
        return .init(name: name, anyOf: alternatives)
    }

    static func stringSchema(allowed: [String]?) throws -> DynamicGenerationSchema {
        guard let allowed else { return .init(type: String.self) }
        guard !allowed.isEmpty else { throw AppleChatError.unsupportedTools }
        return .init(type: String.self, guides: [.anyOf(allowed)])
    }

    static func objectSchema(for input: MCPJSONSchema, name: String, depth: Int) throws -> DynamicGenerationSchema {
        let properties = input.properties ?? [:]
        let required = Set(input.required ?? [])
        var fields: [DynamicGenerationSchema.Property] = []
        let additional = required.subtracting(properties.keys)
        if !additional.isEmpty {
            // Build the shared schema once, even when it contains more required properties.
            let value: DynamicGenerationSchema
            switch input.additionalProperties {
            case .allowed(false): throw AppleChatError.unsupportedTools
            case .schema(let schema): value = try self.schema(for: schema, name: "\(name)Extra", depth: depth + 1)
            case .allowed(true), nil: value = .init(type: String.self)
            }
            for key in additional.sorted() {
                guard !key.isEmpty else { throw AppleChatError.unsupportedTools }
                fields.append(.init(name: key, schema: value))
            }
        }
        for (index, key) in properties.keys.sorted().enumerated() {
            guard let property = properties[key], !key.isEmpty else { throw AppleChatError.unsupportedTools }
            fields.append(.init(
                name: key,
                description: property.description,
                schema: try schema(for: property, name: "\(name)_\(index)", depth: depth + 1),
                isOptional: !required.contains(key)
            ))
        }
        return .init(name: name, representNilExplicitlyInGeneratedContent: false, properties: fields)
    }
}
