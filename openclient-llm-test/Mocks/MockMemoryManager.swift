//
//  MockMemoryManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 16/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
@testable import openclient_llm

@MainActor
final class MockMemoryManager: MemoryManagerProtocol {
    // MARK: - Properties

    var items: [MemoryItem] = []
    var addedItem: MemoryItem?
    var updatedItem: MemoryItem?
    var beforeUpdate: (@MainActor (MockMemoryManager) -> Void)?
    var deletedId: UUID?
    var deleteAllCalled: Bool = false
    var synchronizeCalled: Bool { synchronizeCallCount > 0 }
    private(set) var synchronizeCallCount = 0
    var synchronizeGate: TestAsyncGate?
    var deleteAllError: Error?
    var synchronizeError: Error?
    var mutationError: Error?
    var deleteLocalDataCalled = false

    // MARK: - MemoryManagerProtocol

    func getItems() -> [MemoryItem] {
        items
    }

    func synchronize() async throws {
        synchronizeCallCount += 1
        await synchronizeGate?.wait()
        if let synchronizeError { throw synchronizeError }
    }

    func add(_ item: MemoryItem) async throws {
        if let mutationError { throw mutationError }
        addedItem = item
        items.append(item)
    }

    func update(_ item: MemoryItem, ifUnchangedFrom original: MemoryItem?) async throws {
        if let mutationError { throw mutationError }
        beforeUpdate?(self)
        if let original, items.first(where: { $0.id == item.id }) != original {
            throw MemoryUpdateError.conflict
        }
        updatedItem = item
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        }
    }

    func delete(id: UUID) async throws {
        if let mutationError { throw mutationError }
        deletedId = id
        items.removeAll { $0.id == id }
    }

    func deleteSynchronized(id: UUID) async throws {
        try await delete(id: id)
    }

    func deleteAll() async throws {
        if let deleteAllError { throw deleteAllError }
        deleteAllCalled = true
        items.removeAll()
    }

    func deleteLocalData() throws {
        if let mutationError { throw mutationError }
        deleteLocalDataCalled = true
        items.removeAll()
    }

    func purgeLocalData(through marker: CloudPurgeMarker) throws {
        if let mutationError { throw mutationError }
        deleteLocalDataCalled = true
        items.removeAll { $0.updatedAt <= marker.deletedAt }
    }

    func validateLocalReset() throws {
        if let deleteAllError { throw deleteAllError }
        if let mutationError { throw mutationError }
    }
}
