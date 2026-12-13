//
//  ChatCompletionStreamResponse.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated struct ChatCompletionStreamResponse: Decodable, Sendable {
    let id: String
    let choices: [Choice]
    let usage: Usage?
    /// Files produced by the LiteLLM skills sandbox (`_litellm_generated_files`), when present.
    let litellmGeneratedFiles: [SkillGeneratedFile]?

    init(id: String, choices: [Choice], usage: Usage?, litellmGeneratedFiles: [SkillGeneratedFile]? = nil) {
        self.id = id
        self.choices = choices
        self.usage = usage
        self.litellmGeneratedFiles = litellmGeneratedFiles
    }

    enum CodingKeys: String, CodingKey {
        case id
        case choices
        case usage
        case litellmGeneratedFiles = "_litellmGeneratedFiles"
    }

    struct Choice: Decodable, Sendable {
        let index: Int?
        let delta: Delta
        let finishReason: String?
    }

    struct Delta: Decodable, Sendable {
        let role: String?
        let content: String?
        let reasoningContent: String?
        let images: [ChatCompletionResponse.ImageItem]?
        let toolCalls: [ToolCallDelta]?
    }

    struct ToolCallDelta: Decodable, Sendable {
        let index: Int
        let id: String?
        let type: String?
        let function: FunctionDelta?
    }

    struct FunctionDelta: Decodable, Sendable {
        let name: String?
        let arguments: String?
    }

    struct Usage: Decodable, Sendable {
        let promptTokens: Int?
        let completionTokens: Int?
        let totalTokens: Int?
    }
}
