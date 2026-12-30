//
//  ChatDraftStore.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated protocol ChatDraftStoreProtocol: Sendable {
    func record(for conversationId: UUID) throws -> ChatDraftRecord?
    func save(
        text: String, for conversationId: UUID, parentRevision: Date,
        matchingRevision: Date?, replacingSubmittedRevision: Date?
    ) throws
    func changes() -> any AsyncSequence<UUID?, Never>
}

nonisolated struct ChatDraftStore: ChatDraftStoreProtocol {
    typealias Snapshot = [UUID: ChatDraftRecord]

    struct Removal: Codable, Equatable, Sendable {
        let matchingRevisions: [UUID: Date]
        let deletedParents: [UUID: Date]
        let purgeThrough: Date?
        let reset: Bool
    }

    private struct State: Codable, Equatable, Sendable {
        var records: Snapshot = [:]
        var deletedParents: [UUID: Date] = [:]
        var purgeThrough: Date?
        var resetAt: Date?
    }

    private struct StoredParentRevision: Decodable, Sendable {
        let id: UUID
        let updatedAt: Date
    }

    static let shared = ChatDraftStore(baseDirectory: URL.documentsDirectory)
    private static let fileLock = NSLock()
    private let fileURL: URL
    private let notificationCenter: NotificationCenter

    init(baseDirectory: URL, notificationCenter: NotificationCenter = .default) {
        fileURL = baseDirectory.appendingPathComponent("ChatDrafts.json")
        self.notificationCenter = notificationCenter
    }

    func record(for conversationId: UUID) throws -> ChatDraftRecord? {
        try snapshot()[conversationId]
    }

    func changes() -> any AsyncSequence<UUID?, Never> {
        notificationCenter.notifications(named: .chatDraftsDidChange).map { $0.object as? UUID }
    }

    func save(
        text: String, for conversationId: UUID, parentRevision: Date = .distantPast,
        matchingRevision: Date? = nil, replacingSubmittedRevision: Date? = nil
    ) throws {
        let didWrite = try updateState { state in
            if let deletedAt = state.deletedParents[conversationId], parentRevision <= deletedAt { return }
            if let purgeThrough = state.purgeThrough, parentRevision <= purgeThrough { return }
            if let resetAt = state.resetAt, parentRevision <= resetAt {
                guard try isRestoredParent(conversationId, revision: parentRevision, resetAt: resetAt) else { return }
            }
            let previous = state.records[conversationId]
            if let matchingRevision, previous?.updatedAt != matchingRevision { return }
            // An explicit clear must supersede drafts not yet downloaded to this device.
            // Retyping the submitted text starts a distinct draft even when the bytes are identical.
            guard text.isEmpty || previous?.text != text || previous?.updatedAt == replacingSubmittedRevision else {
                return
            }
            // Keep local edits newer even if the previous revision came from a clock ahead of ours.
            let base = max(parentRevision, previous?.updatedAt ?? .distantPast)
            let date = max(Date(), base.addingTimeInterval(0.001))
            let revision = try SyncJSONCoding.makeDecoder().decode(
                Date.self, from: SyncJSONCoding.makeEncoder().encode(date)
            )
            state.records[conversationId] = ChatDraftRecord(
                conversationId: conversationId, text: text, updatedAt: revision
            )
        }
        if didWrite {
            notificationCenter.post(name: .chatDraftDidChangeLocally, object: conversationId)
            notificationCenter.post(name: .chatDraftsDidChange, object: conversationId)
        }
    }

    func snapshot() throws -> Snapshot {
        try Self.fileLock.withLock { try read().records }
    }

    func latestDeletionBarrier() throws -> Date? {
        try Self.fileLock.withLock {
            let state = try read()
            return [state.deletedParents.values.max(), state.purgeThrough, state.resetAt].compactMap { $0 }.max()
        }
    }

    func pendingRemoval(
        matching records: Snapshot,
        deletedParents: [UUID: Date],
        purgeThrough: Date?
    ) throws -> Removal? {
        guard !records.isEmpty || !deletedParents.isEmpty || purgeThrough != nil else { return nil }
        return try Self.fileLock.withLock {
            let state = try read()
            let parents = deletedParents.filter { id, date in state.deletedParents[id].map { date > $0 } ?? true }
            let purge: Date? = purgeThrough.flatMap { date in
                (state.purgeThrough.map { date > $0 } ?? true) ? date : nil
            }
            guard !records.isEmpty || !parents.isEmpty || purge != nil else { return nil }
            return Removal(matchingRevisions: records.mapValues(\.updatedAt), deletedParents: parents,
                           purgeThrough: purge, reset: false)
        }
    }

    /// A stale reconciliation must restart from a fresh snapshot, even when its proposed output is unchanged.
    func replace(_ records: Snapshot, ifUnchangedFrom expected: Snapshot) throws -> Bool {
        try Self.fileLock.withLock {
            var state = try read()
            guard state.records == expected else { return false }
            guard records.allSatisfy({ $0.key == $0.value.conversationId }) else {
                throw CloudSyncError.invalidConversationData
            }
            if records != expected {
                state.records = records
                try write(state)
            }
            return true
        }
    }

    func apply(_ removal: Removal) throws {
        try updateState { state in
            if let date = removal.purgeThrough {
                if removal.reset {
                    if state.resetAt.map({ date > $0 }) ?? true {
                        state.records.removeAll()
                        state.deletedParents = state.deletedParents.filter { $0.value > date }
                        state.resetAt = date
                    }
                } else {
                    state.records = state.records.filter { $0.value.updatedAt > date }
                    state.purgeThrough = max(date, state.purgeThrough ?? .distantPast)
                }
            }
            for (id, date) in removal.deletedParents {
                guard state.deletedParents[id].map({ date > $0 }) ?? true else { continue }
                state.records[id] = nil
                state.deletedParents[id] = date
            }
            for (id, revision) in removal.matchingRevisions where state.records[id]?.updatedAt == revision {
                state.records[id] = nil
            }
        }
    }

    func rollback(staged: Snapshot, to original: Snapshot) throws {
        try update { records in
            // Synchronization stages upserts only; physical removal follows a committed deletion.
            for (id, stagedRecord) in staged where stagedRecord != original[id] && records[id] == stagedRecord {
                records[id] = original[id]
            }
        }
    }

    // MARK: - Private

    // A local reset does not delete the cloud parent. Its original revision can legitimately reappear.
    private func isRestoredParent(_ id: UUID, revision: Date, resetAt: Date) throws -> Bool {
        let url = fileURL.deletingLastPathComponent()
            .appendingPathComponent("Conversations", isDirectory: true)
            .appendingPathComponent("\(id.uuidString).json")
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return false
        }
        let parent = try SyncJSONCoding.makeDecoder().decode(StoredParentRevision.self, from: data)
        guard parent.id == id else { throw CloudSyncError.invalidConversationData }
        return parent.updatedAt <= resetAt && revision <= parent.updatedAt
    }

    @discardableResult
    private func update(_ mutation: (inout Snapshot) throws -> Void) throws -> Bool {
        try updateState { try mutation(&$0.records) }
    }

    @discardableResult
    private func updateState(_ mutation: (inout State) throws -> Void) throws -> Bool {
        try Self.fileLock.withLock {
            let original = try read()
            var updated = original
            try mutation(&updated)
            guard updated != original else { return false }
            try write(updated)
            return true
        }
    }

    private func read() throws -> State {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return State()
        }
        let state = try JSONDecoder().decode(State.self, from: data)
        guard state.records.allSatisfy({ $0.key == $0.value.conversationId }) else {
            throw CloudSyncError.invalidConversationData
        }
        return state
    }

    private func write(_ state: State) throws {
        if state == State() {
            try FileManager.default.removeItem(at: fileURL)
            return
        }
        // Preserve the exact Date read from the cloud: rounding it here would invalidate the next compare-and-swap.
        let data = try JSONEncoder().encode(state)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        #if os(iOS)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: fileURL, options: .atomic)
        #endif
        guard try Data(contentsOf: fileURL) == data else { throw CloudSyncError.invalidConversationData }
    }
}
