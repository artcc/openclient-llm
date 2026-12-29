//
//  ManageConversationFoldersUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

protocol ManageConversationFoldersUseCaseProtocol: Sendable {
    func load() async throws -> ConversationFolderSnapshot
    func create(name: String) async throws -> ConversationFolder
    func rename(_ id: UUID, name: String) async throws
    func delete(_ id: UUID) async throws
    func move(_ conversationIDs: [UUID], to folderID: UUID?) async throws
}

struct ManageConversationFoldersUseCase: ManageConversationFoldersUseCaseProtocol {
    private let repository: ConversationFolderRepositoryProtocol

    init(repository: ConversationFolderRepositoryProtocol = ConversationFolderRepository()) {
        self.repository = repository
    }

    func load() async throws -> ConversationFolderSnapshot {
        try await repository.load()
    }

    func create(name: String) async throws -> ConversationFolder {
        try await repository.create(name: name)
    }

    func rename(_ id: UUID, name: String) async throws {
        try await repository.rename(id, name: name)
    }

    func delete(_ id: UUID) async throws {
        try await repository.delete(id)
    }

    func move(_ conversationIDs: [UUID], to folderID: UUID?) async throws {
        try await repository.move(conversationIDs, to: folderID)
    }
}
