//
//  ChatTool.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 05/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - ToolExecutionResult

nonisolated struct ToolExecutionResult: Sendable {
    // MARK: - Properties

    let text: String

    /// Non-nil when the tool performed a web search — used to display sources in the UI.
    let searchResults: [LiteLLMSearchResult]?

    let images: [GeneratedImage]

    // Internal candidates only. Neither model output nor a restored transcript can populate this list.
    let mcpMatches: [String]

    // MARK: - Init

    init(
        text: String, searchResults: [LiteLLMSearchResult]? = nil,
        images: [GeneratedImage] = [], mcpMatches: [String] = []
    ) {
        self.text = text
        self.searchResults = searchResults
        self.images = images
        self.mcpMatches = mcpMatches
    }

    func withText(_ text: String) -> Self {
        Self(text: text, searchResults: searchResults, images: images, mcpMatches: mcpMatches)
    }
}

// MARK: - ChatToolProtocol

protocol ChatToolProtocol: Sendable {
    var definition: ToolDefinition { get }
    var isAvailableForAdvertisement: Bool { get }
    func execute(arguments: String) async throws -> ToolExecutionResult
}

extension ChatToolProtocol {
    var isAvailableForAdvertisement: Bool { true }
}
