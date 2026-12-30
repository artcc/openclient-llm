//
//  ManageChatDraftsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol ManageChatDraftsUseCaseProtocol {
    func record(for id: UUID) throws -> ChatDraftRecord?
    func save(text: String, for id: UUID, parentRevision: Date, replacingSubmittedRevision: Date?) throws
    func clearSubmitted(for id: UUID, parentRevision: Date, matchingRevision: Date) throws
    func changes() -> any AsyncSequence<UUID?, Never>
}

struct ManageChatDraftsUseCase: ManageChatDraftsUseCaseProtocol {
    private let store: ChatDraftStoreProtocol

    init(store: ChatDraftStoreProtocol = ChatDraftStore.shared) {
        self.store = store
    }

    func record(for id: UUID) throws -> ChatDraftRecord? { try store.record(for: id) }

    func save(text: String, for id: UUID, parentRevision: Date, replacingSubmittedRevision: Date?) throws {
        try store.save(
            text: text, for: id, parentRevision: parentRevision,
            matchingRevision: nil, replacingSubmittedRevision: replacingSubmittedRevision
        )
    }

    func clearSubmitted(for id: UUID, parentRevision: Date, matchingRevision: Date) throws {
        try store.save(
            text: "", for: id, parentRevision: parentRevision,
            matchingRevision: matchingRevision, replacingSubmittedRevision: nil
        )
    }

    func changes() -> any AsyncSequence<UUID?, Never> { store.changes() }
}
