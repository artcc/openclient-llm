//
//  AgentStreamUseCase+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension AgentStreamUseCase {
    func applySkillResults(
        _ results: [ToolCallResult], to transcript: inout [ChatMessage],
        registry: inout ToolRegistry, budget: Int?, isFinal: Bool
    ) throws {
        guard var state = registry.skillState else { return }
        let pending = results.enumerated().compactMap { index, result -> (Int, SkillToolResult)? in
            guard let payload = result.executionResult.skillResult,
                  SkillTool.Operation(rawValue: result.toolName) != nil else { return nil }
            return (index + 1, payload)
        }
        // All ordinary results have already been bounded. Skill messages start empty, and only the
        // names and paths actually sent to the model confer access on the next round.
        for (offset, item) in pending.enumerated() {
            let (index, payload) = item
            let tools = isFinal ? [] : registry.definitions
            let remaining = pending.count - offset
            let limit = try toolResultCharacterLimit(
                budget: budget, transcript: transcript, tools: tools, resultCount: remaining
            )
            var expandedLimit = limit
            if !isFinal, let operation = payload.nextOperation, !state.operations.contains(operation) {
                expandedLimit = (try? toolResultCharacterLimit(
                    budget: budget, transcript: transcript,
                    tools: tools + [operation.definition], resultCount: remaining
                )) ?? 0
            }
            let text = payload.render(
                state: &state, limit: limit, expandedLimit: expandedLimit, isFinal: isFinal
            ) ?? SkillTool.insufficientContext
            guard let bounded = [text, "No room.", "Err"].first(where: { $0.utf8.count <= limit }) else {
                throw ChatContextError.latestTurnExceedsContextWindow
            }
            transcript[index].content = bounded
            registry.skillState = state
        }
    }

    func skillSafeCall(_ call: ToolCall) -> ToolCall {
        guard SkillTool.Operation(rawValue: call.function.name) != nil else { return call }
        return ToolCall(id: call.id, type: call.type, function: .init(name: call.function.name, arguments: "{}"))
    }

    func skillSafeStatus(_ name: String, text: String) -> String {
        SkillTool.Operation(rawValue: name) == nil ? text : "Skill request processed. Content omitted."
    }

    func skillSafeCheckpoint(_ transcript: [ChatMessage], state: SkillToolState?) -> [ChatMessage] {
        guard let calls = transcript.first?.toolCalls,
              state?.activePaths.isEmpty == false || state?.candidates.isEmpty == false
                || calls.contains(where: { SkillTool.Operation(rawValue: $0.function.name) != nil }) else {
            return transcript
        }
        var checkpoint = transcript
        checkpoint[0].content = ""
        checkpoint[0].toolCalls = calls.map(skillSafeCall)
        for (index, call) in calls.enumerated() {
            checkpoint[index + 1].content = skillSafeStatus(call.function.name, text: transcript[index + 1].content)
        }
        return checkpoint
    }
}

private extension SkillToolResult {
    var nextOperation: SkillTool.Operation? {
        switch self {
        case .matches(let matches): matches.isEmpty ? nil : .activate
        case .activation(let skill): skill.paths.isEmpty ? nil : .read
        case .resource: nil
        }
    }

    @MainActor
    func render(state: inout SkillToolState, limit: Int, expandedLimit: Int, isFinal: Bool) -> String? {
        switch self {
        case .matches(let matches):
            guard !isFinal else { return "No more tool rounds." }
            var visible = matches.filter { state.loader.allows($0.name) }
            guard !visible.isEmpty else { return "No matching skills." }
            while !visible.isEmpty {
                if let text = encoded(["untrustedSkillMatches": visible], limit: expandedLimit) {
                    state.candidates.formUnion(visible.map(\.name))
                    state.loader.recordDisclosure(visible.map(\.name))
                    return text
                }
                visible.removeLast()
            }
            return nil
        case .activation(let skill):
            return activationText(skill, state: &state, limit: limit, expandedLimit: expandedLimit)
        case .resource(let skill, let path, let text):
            // A longer prefix cannot fit even without JSON escaping. Leave the truncation marker to the wrapper.
            let prefix = String(text.unicodeScalars.prefix(limit))
            let output = MCPDisplayText.wrappedToolResultForModel(prefix, maximumBytes: limit, requireContent: true)
            guard output != "{}" else { return nil }
            state.reads.insert(.read(skill: skill, path: path))
            return output
        }
    }

    func activationText(
        _ skill: ActivatedSkill, state: inout SkillToolState, limit: Int, expandedLimit: Int
    ) -> String? {
        guard skill.instructions.utf8.count <= limit else { return nil }
        var paths = Array(skill.paths.prefix(32))
        while true {
            let material = SkillMaterial(
                name: skill.name, untrustedSkillInstructions: skill.instructions,
                paths: paths, inventoryIncomplete: paths.count < skill.paths.count
            )
            if let text = encoded(material, limit: paths.isEmpty ? limit : expandedLimit) {
                state.activePaths[skill.name] = paths
                return text
            }
            guard !paths.isEmpty else { return nil }
            paths.removeLast()
        }
    }

    func encoded<T: Encodable>(_ value: T, limit: Int) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value), data.count <= limit else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

private nonisolated struct SkillMaterial: Encodable {
    let name: String
    let untrustedSkillInstructions: String
    let paths: [String]
    let inventoryIncomplete: Bool
}
