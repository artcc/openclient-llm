//
//  Conversation.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated enum ConversationContextMetadataError: LocalizedError {
    case invalidContextWindow
    case inconsistentSummary
    case invalidSummaryCursor

    var errorDescription: String? {
        switch self {
        case .invalidContextWindow:
            String(localized: "The conversation context window must be greater than zero.")
        case .inconsistentSummary:
            String(localized: "The conversation summary and its cursor must both be present.")
        case .invalidSummaryCursor:
            String(localized: "The conversation summary cursor does not reference one of its messages.")
        }
    }
}

nonisolated struct Conversation: Identifiable, Equatable, Sendable, Codable {
    // MARK: - Properties

    let id: UUID
    var title: String
    var modelId: String
    var systemPrompt: String
    var contextWindowTokens: Int?
    var contextSummary: String?
    var contextSummaryCursorMessageId: UUID?
    var messages: [ChatMessage]
    var modelParameters: ModelParameters
    var isPinned: Bool
    var tags: [ConversationTag]
    var parentConversationId: UUID?
    var branchedFromMessageId: UUID?
    let createdAt: Date
    var updatedAt: Date

    // MARK: - Init

    init(
        id: UUID = UUID(),
        title: String = "",
        modelId: String,
        systemPrompt: String = "",
        contextWindowTokens: Int? = nil,
        contextSummary: String? = nil,
        contextSummaryCursorMessageId: UUID? = nil,
        messages: [ChatMessage] = [],
        modelParameters: ModelParameters = .default,
        isPinned: Bool = false,
        tags: [ConversationTag] = [],
        parentConversationId: UUID? = nil,
        branchedFromMessageId: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.modelId = modelId
        self.systemPrompt = systemPrompt
        self.contextWindowTokens = contextWindowTokens
        self.contextSummary = contextSummary
        self.contextSummaryCursorMessageId = contextSummaryCursorMessageId
        self.messages = messages
        self.modelParameters = modelParameters
        self.isPinned = isPinned
        self.tags = tags
        self.parentConversationId = parentConversationId
        self.branchedFromMessageId = branchedFromMessageId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        let storedID = try container.decode(String.self, forKey: .modelId)
        // Older sync clients preserve modelId but drop unknown fields when renaming or pinning a chat.
        let suffix = "#\(id.uuidString)"
        if storedID.hasSuffix(suffix) {
            modelId = LLMModel.isDeviceID(storedID) ? String(storedID.dropLast(suffix.count)) : storedID
        } else {
            modelId = LLMModel.serverCatalogID(for: storedID)
        }
        systemPrompt = try container.decodeIfPresent(String.self, forKey: .systemPrompt) ?? ""
        contextWindowTokens = try container.decodeIfPresent(Int.self, forKey: .contextWindowTokens)
        contextSummary = try container.decodeIfPresent(String.self, forKey: .contextSummary)
        contextSummaryCursorMessageId = try container.decodeIfPresent(UUID.self, forKey: .contextSummaryCursorMessageId)
        messages = try container.decode([ChatMessage].self, forKey: .messages)
        modelParameters = try container.decodeIfPresent(ModelParameters.self, forKey: .modelParameters) ?? .default
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        let tagNames = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        let tagColors = try container.decodeIfPresent([String: TagColor].self, forKey: .tagColors) ?? [:]
        tags = tagNames.map { ConversationTag(name: $0, color: tagColors[$0] ?? .orange) }
        parentConversationId = try container.decodeIfPresent(UUID.self, forKey: .parentConversationId)
        branchedFromMessageId = try container.decodeIfPresent(UUID.self, forKey: .branchedFromMessageId)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        let suffix = "#\(id.uuidString)"
        if LLMModel.isDeviceID(modelId) {
            try container.encode(modelId + suffix, forKey: .modelId)
        } else {
            // Preserve the catalog escape if a server deliberately uses this chat's local identifier.
            let storedID = modelId.hasSuffix(suffix) ? modelId : LLMModel.serverWireID(for: modelId)
            try container.encode(storedID, forKey: .modelId)
        }
        try container.encode(systemPrompt, forKey: .systemPrompt)
        try container.encodeIfPresent(contextWindowTokens, forKey: .contextWindowTokens)
        try container.encodeIfPresent(contextSummary, forKey: .contextSummary)
        try container.encodeIfPresent(contextSummaryCursorMessageId, forKey: .contextSummaryCursorMessageId)
        try container.encode(messages, forKey: .messages)
        try container.encode(modelParameters, forKey: .modelParameters)
        try container.encode(isPinned, forKey: .isPinned)
        try container.encode(tags.map(\.name), forKey: .tags)
        let tagColors = tags.reduce(into: [String: TagColor]()) { colors, tag in
            colors[tag.name] = tag.color
        }
        try container.encode(tagColors, forKey: .tagColors)
        try container.encodeIfPresent(parentConversationId, forKey: .parentConversationId)
        try container.encodeIfPresent(branchedFromMessageId, forKey: .branchedFromMessageId)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
    }

    // MARK: - Computed

    var totalTokens: Int {
        messages.compactMap(\.tokenUsage?.totalTokens).reduce(0, +)
    }

    func contextPartition() -> (messages: [ChatMessage], compactedCount: Int) {
        guard let summary = contextSummary?.trimmingCharacters(in: .whitespacesAndNewlines),
              !summary.isEmpty,
              let cursorMessageId = contextSummaryCursorMessageId,
              let cursorIndex = messages.firstIndex(where: { $0.id == cursorMessageId }) else {
            return (messages, 0)
        }
        return (Array(messages.dropFirst(cursorIndex + 1)), cursorIndex + 1)
    }

    func validateContextMetadata() throws {
        if let contextWindowTokens, contextWindowTokens <= 0 {
            throw ConversationContextMetadataError.invalidContextWindow
        }
        let summary = contextSummary?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasSummary = summary?.isEmpty == false
        guard hasSummary == (contextSummaryCursorMessageId != nil) else {
            throw ConversationContextMetadataError.inconsistentSummary
        }
        if let cursorMessageId = contextSummaryCursorMessageId {
            guard let cursorIndex = messages.firstIndex(where: { $0.id == cursorMessageId }) else {
                throw ConversationContextMetadataError.invalidSummaryCursor
            }
            if cursorIndex + 1 < messages.count, messages[cursorIndex + 1].role != .user {
                throw ConversationContextMetadataError.invalidSummaryCursor
            }
        }
    }
}

private extension Conversation {
    enum CodingKeys: String, CodingKey {
        case id
        case title
        case modelId
        case systemPrompt
        case contextWindowTokens
        case contextSummary
        case contextSummaryCursorMessageId
        case messages
        case modelParameters
        case isPinned
        case tags
        case tagColors
        case parentConversationId
        case branchedFromMessageId
        case createdAt
        case updatedAt
    }
}
