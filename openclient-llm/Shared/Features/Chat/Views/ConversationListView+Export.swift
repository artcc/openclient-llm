//
//  ConversationListView+Export.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/07/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI
import UniformTypeIdentifiers

nonisolated struct ConversationTransfer: Transferable {
    let filename: String
    let export: @MainActor @Sendable () throws -> Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { item in
            try await item.export()
        }
        .suggestedFileName { $0.filename }
    }
}

extension ConversationListView {
    // MARK: - Export

    func conversationTitle(_ conversation: Conversation) -> String {
        if !conversation.title.isEmpty {
            return conversation.title
        }
        if let firstUserMessage = conversation.messages.first(where: { $0.role == .user }) {
            let preview = firstUserMessage.content.prefix(50)
            return preview.count < firstUserMessage.content.count
            ? "\(preview)..."
            : String(preview)
        }
        return String(localized: "New Chat")
    }

    func transfer(for conversation: Conversation) -> ConversationTransfer {
        let raw = conversationTitle(conversation)
        let sanitized = raw
            .replacingOccurrences(of: "[\\\\/:*?\"<>|]", with: "_", options: .regularExpression)
            .prefix(50)
        return ConversationTransfer(filename: "\(sanitized).json") { [viewModel] in
            try viewModel.exportConversation(conversation)
        }
    }
}
