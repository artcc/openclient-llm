//
//  ManageMemoryUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol ManageMemoryUseCaseProtocol: Sendable {
    func load() -> [MemoryItem]
    func externalChanges() -> any AsyncSequence<Void, Never>
    func synchronize() async throws
    func add(_ item: MemoryItem) async throws
    func update(_ item: MemoryItem, ifUnchangedFrom original: MemoryItem?) async throws
    func delete(id: UUID) async throws
    func delete(matching query: String) async throws -> MemoryItem?
}

extension ManageMemoryUseCaseProtocol {
    func update(_ item: MemoryItem) async throws {
        try await update(item, ifUnchangedFrom: nil)
    }
}

@MainActor
struct ManageMemoryUseCase: ManageMemoryUseCaseProtocol {
    private let manager: MemoryManagerProtocol
    private let notificationCenter: NotificationCenter

    init(
        manager: MemoryManagerProtocol = MemoryManager(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.manager = manager
        self.notificationCenter = notificationCenter
    }

    func load() -> [MemoryItem] {
        manager.getItems().sorted { $0.createdAt > $1.createdAt }
    }

    func externalChanges() -> any AsyncSequence<Void, Never> {
        notificationCenter.notifications(named: MemoryManager.memoryDidChangeExternallyNotification)
            .map { _ in () }
    }

    func synchronize() async throws {
        try await manager.synchronize()
    }

    func add(_ item: MemoryItem) async throws {
        try await manager.add(item)
        if item.source == .model { notifyExternalChange() }
    }

    func update(_ item: MemoryItem, ifUnchangedFrom original: MemoryItem?) async throws {
        try await manager.update(item, ifUnchangedFrom: original)
    }

    func delete(id: UUID) async throws {
        try await manager.delete(id: id)
    }

    func delete(matching query: String) async throws -> MemoryItem? {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return nil }
        // Keep storage order for ambiguous matches, independently of the editor's display order.
        let items = manager.getItems()
        let match = items.first { $0.content.lowercased() == query }
            ?? items.first { $0.content.lowercased().contains(query) }
        guard let match else { return nil }
        try await manager.delete(id: match.id)
        notifyExternalChange()
        return match
    }

    private func notifyExternalChange() {
        notificationCenter.post(name: MemoryManager.memoryDidChangeExternallyNotification, object: nil)
    }
}
