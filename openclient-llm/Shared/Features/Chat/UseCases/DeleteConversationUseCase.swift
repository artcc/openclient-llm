//
//  DeleteConversationUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

protocol DeleteConversationUseCaseProtocol: Sendable {
    func execute(_ conversationId: UUID) async throws
}

struct DeleteConversationUseCase: DeleteConversationUseCaseProtocol {
    // MARK: - Properties

    private let repository: ConversationRepositoryProtocol
    private let index: ConversationIndexCleaning

    // MARK: - Init

    init(
        repository: ConversationRepositoryProtocol = ConversationRepository(),
        index: ConversationIndexCleaning = SpotlightManager()
    ) {
        self.repository = repository
        self.index = index
    }

    // MARK: - Execute

    func execute(_ conversationId: UUID) async throws {
        try await repository.delete(conversationId)
        index.remove(ids: [conversationId])
        NotificationCenter.default.post(name: .conversationDidUpdate, object: nil)
    }
}
