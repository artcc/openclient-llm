//
//  SpotlightManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 06/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import CoreSpotlight
import Foundation
import Synchronization

nonisolated protocol ConversationIndexCleaning: Sendable {
    func remove(ids: [UUID])
    func removeAll()
}

nonisolated struct SpotlightManager: ConversationIndexCleaning {
    // MARK: - Properties

    private static let domainIdentifier = "com.artcc.openclient-llm.conversations"
    private static let pending = Mutex<Task<Void, Never>?>(nil)

    // Keep deletion behind earlier writes without blocking the chat or the storage transaction.
    private static func enqueue(_ operation: @escaping @Sendable () async throws -> Void) {
        pending.withLock { tail in
            tail = Task.detached(priority: .background) { [previous = tail] in
                await previous?.value
                do {
                    try await operation()
                } catch {
                    LogManager.warning("Spotlight update failed type=\(type(of: error))")
                }
            }
        }
    }

    // MARK: - Public

    static func index(_ conversation: Conversation) {
        let id = conversation.id.uuidString

        let title: String
        if !conversation.title.isEmpty {
            title = conversation.title
        } else if let first = conversation.messages.first(where: { $0.role == .user }) {
            let preview = first.content.prefix(60)
            title = preview.count < first.content.count ? "\(preview)..." : String(preview)
        } else {
            title = String(localized: "New Chat")
        }

        let snippet: String?
        if let last = conversation.messages.last(where: { $0.role != .system }),
           !last.content.isEmpty {
            let truncated = last.content.prefix(160)
            snippet = truncated.count < last.content.count ? "\(truncated)..." : String(truncated)
        } else {
            snippet = nil
        }

        enqueue {
            let attributeSet = CSSearchableItemAttributeSet(contentType: .text)
            attributeSet.title = title
            attributeSet.contentDescription = snippet
            let item = CSSearchableItem(
                uniqueIdentifier: id,
                domainIdentifier: domainIdentifier,
                attributeSet: attributeSet
            )
            try await CSSearchableIndex.default().indexSearchableItems([item])
        }
    }

    func remove(ids: [UUID]) {
        guard !ids.isEmpty else { return }
        Self.enqueue {
            try await CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: ids.map(\.uuidString))
        }
    }

    func removeAll() {
        Self.enqueue {
            try await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.domainIdentifier])
        }
    }
}
