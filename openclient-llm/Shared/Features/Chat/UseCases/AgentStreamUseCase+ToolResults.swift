//
//  AgentStreamUseCase+ToolResults.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension AgentStreamUseCase {
    private static let maximumToolResultCharacters = 12_000

    func toolRoundBudget(
        requestMessages: [ChatMessage], promptTokens: Int?, contextWindowTokens: Int?, tools: [ToolDefinition]
    ) -> Int? {
        guard let contextWindowTokens, contextWindowTokens > 0 else { return nil }
        let systemPrompt = requestMessages.first(where: { $0.role == .system })?.content ?? ""
        let messages = requestMessages.filter { $0.role != .system }
        let builder = ContextWindowBuilder()
        var input = builder.estimatedInputTokens(messages: messages, systemPrompt: systemPrompt)
        if repository.checksTokenizedPrompt, let promptTokens, promptTokens > 0 {
            // Replace the previous round's schemas (including deferred MCP) with the next set below.
            let advertised = builder.estimatedInputTokens(messages: [], systemPrompt: "", tools: tools)
            input = max(0, promptTokens - advertised)
        }
        return builder.usableInputTokens(for: contextWindowTokens) - input
    }

    func toolResultCharacterLimit(
        budget: Int?, transcript: [ChatMessage], tools: [ToolDefinition], resultCount: Int
    ) throws -> Int {
        guard let budget else { return Self.maximumToolResultCharacters }
        let remaining = budget - ContextWindowBuilder().estimatedInputTokens(
            messages: transcript, systemPrompt: "", tools: tools
        )
        guard remaining >= 0 else { throw ChatContextError.latestTurnExceedsContextWindow }
        let tokensPerResult = remaining / max(1, resultCount)
        return min(tokensPerResult, Self.maximumToolResultCharacters / 3) * 3
    }

    func selectMCPTools(
        _ results: [ToolCallResult], previous: [String], context: AgentLoopContext,
        transcript: [ChatMessage], budget: Int?
    ) -> [String] {
        let searches = results.map(\.executionResult.mcpMatches).filter { !$0.isEmpty }
        // Interleave parallel searches so one broad query cannot consume all available slots.
        var candidates: [String] = []
        for rank in 0..<(searches.map(\.count).max() ?? 0) {
            for matches in searches where rank < matches.count { candidates.append(matches[rank]) }
        }
        let builder = ContextWindowBuilder()
        let available = budget.map { $0 - builder.estimatedInputTokens(messages: transcript, systemPrompt: "") }
        var definitions = context.toolRegistry.definitions
        var selected: [String] = []
        var seen = Set<String>()
        for name in candidates + previous where seen.insert(name).inserted {
            guard let tool = context.toolRegistry.mcpDefinition(named: name) else { continue }
            if let available, builder.estimatedInputTokens(
                messages: [], systemPrompt: "", tools: definitions + [tool]
            ) > available { continue }
            definitions.append(tool)
            selected.append(name)
            if selected.count == Self.maxToolCallsPerIteration { break }
        }
        return selected
    }

    func updateSearchResults(
        in transcript: inout [ChatMessage], results: [ToolCallResult], loaded: [String], maximumBytes: Int
    ) {
        let names = Set(loaded)
        for (index, result) in results.enumerated() where !result.executionResult.mcpMatches.isEmpty {
            if names.isDisjoint(with: result.executionResult.mcpMatches) {
                transcript[index + 1].content = utf8Prefix("No matches fit this request.", maximumBytes: maximumBytes)
            }
        }
    }

    func boundedToolResult(_ result: ToolCallResult, maximumCharacters: Int) -> ToolCallResult {
        let text = result.executionResult.text
        let bounded: String
        if result.toolName.hasPrefix("mcp_") || result.toolName == "analyze_images" {
            bounded = MCPDisplayText.wrappedToolResultForModel(text, maximumBytes: maximumCharacters)
        } else if SkillTool.Operation(rawValue: result.toolName) != nil, text.utf8.count > maximumCharacters {
            // Typed skill payloads are rendered later. Only short errors or denials pass through here.
            bounded = utf8Prefix(maximumCharacters >= 5 ? "Error" : "Err", maximumBytes: maximumCharacters)
        } else {
            guard text.utf8.count > maximumCharacters else { return result }
            let marker = "\n[Tool result truncated]"
            let suffix = maximumCharacters >= marker.utf8.count ? marker : ""
            bounded = utf8Prefix(text, maximumBytes: max(0, maximumCharacters) - marker.utf8.count) + suffix
        }
        return ToolCallResult(
            toolCallId: result.toolCallId,
            toolName: result.toolName,
            executionResult: result.executionResult.withText(bounded)
        )
    }

    func utf8Prefix(_ text: String, maximumBytes: Int) -> String {
        var result = ""
        var byteCount = 0
        for character in text {
            let bytes = String(character).utf8.count
            guard byteCount + bytes <= maximumBytes else { break }
            result.append(character)
            byteCount += bytes
        }
        return result
    }
}
