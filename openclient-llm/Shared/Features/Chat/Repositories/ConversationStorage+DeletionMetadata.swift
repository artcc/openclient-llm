//
//  ConversationStorage+DeletionMetadata.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 10/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - Deletion Metadata

extension ConversationStorage {
    func loadTombstones() throws -> [ConversationTombstone] {
        guard fileManager.fileExists(atPath: tombstonesURL.path) else { return [] }
        let data = try Data(contentsOf: tombstonesURL)
        return try SyncJSONCoding.makeDecoder().decode([ConversationTombstone].self, from: data)
    }

    func saveTombstones(_ tombstones: [ConversationTombstone]) throws {
        try writeDeletionDataIfChanged(SyncJSONCoding.makeEncoder().encode(tombstones), to: tombstonesURL)
    }

    func loadDeleteAllMarker() throws -> ConversationDeleteAllMarker? {
        guard fileManager.fileExists(atPath: deleteAllMarkerURL.path) else { return nil }
        let data = try Data(contentsOf: deleteAllMarkerURL)
        return try SyncJSONCoding.makeDecoder().decode(ConversationDeleteAllMarker.self, from: data)
    }

    func saveDeleteAllMarker(_ marker: ConversationDeleteAllMarker) throws {
        try writeDeletionDataIfChanged(SyncJSONCoding.makeEncoder().encode(marker), to: deleteAllMarkerURL)
    }

    func loadLocalResetMarker() throws -> ConversationDeleteAllMarker? {
        guard fileManager.fileExists(atPath: localResetMarkerURL.path) else { return nil }
        let data = try Data(contentsOf: localResetMarkerURL)
        return try SyncJSONCoding.makeDecoder().decode(ConversationDeleteAllMarker.self, from: data)
    }

    func saveLocalResetMarker(_ marker: ConversationDeleteAllMarker) throws {
        try writeDeletionDataIfChanged(SyncJSONCoding.makeEncoder().encode(marker), to: localResetMarkerURL)
    }

    func newestMarker(
        _ local: ConversationDeleteAllMarker?,
        _ cloud: ConversationDeleteAllMarker?
    ) -> ConversationDeleteAllMarker? {
        [local, cloud].compactMap { $0 }.max { $0.deletedAt < $1.deletedAt }
    }

    func mergedTombstones(_ adding: [ConversationTombstone]) throws -> [ConversationTombstone] {
        try mergeTombstones(loadTombstones() + adding)
    }

    func mergeTombstones(_ tombstones: [ConversationTombstone]) -> [ConversationTombstone] {
        var latest: [UUID: ConversationTombstone] = [:]
        for tombstone in tombstones {
            let existingDate = latest[tombstone.conversationId]?.deletedAt ?? .distantPast
            if existingDate < tombstone.deletedAt {
                latest[tombstone.conversationId] = tombstone
            }
        }
        return latest.values.sorted {
            $0.conversationId.uuidString < $1.conversationId.uuidString
        }
    }
}

// MARK: - Private

extension ConversationStorage {
    private func writeDeletionDataIfChanged(_ data: Data, to url: URL) throws {
        if (try? Data(contentsOf: url)) != data {
            try data.write(to: url, options: .atomic)
        }
        guard try Data(contentsOf: url) == data else {
            throw CloudSyncError.invalidConversationData
        }
    }

    func applyLocalDelete(_ conversationId: UUID) throws {
        let conversationDate = try loadLocalConversation(id: conversationId)?.updatedAt
        let draft = try draftStore.record(for: conversationId)
        let existingTombstoneDate = try loadTombstones()
            .first(where: { $0.conversationId == conversationId })?.deletedAt
        let newestRevision = [conversationDate, draft?.updatedAt].compactMap { $0 }.max()
        let hasNewerConversation = newestRevision.map { $0 > existingTombstoneDate ?? .distantPast } == true
        let deletedAt: Date
        if let existingTombstoneDate, !hasNewerConversation {
            deletedAt = existingTombstoneDate
        } else {
            let barrier = [newestRevision, existingTombstoneDate].compactMap { $0 }.max()
            deletedAt = try nextLocalDeletionDate(after: barrier)
            let tombstone = ConversationTombstone(conversationId: conversationId, deletedAt: deletedAt)
            try saveTombstones(try mergedTombstones([tombstone]))
        }
        try stageDraftRemoval([:], deletedParents: [conversationId: deletedAt])
        var state = try readFolderState()
        state.memberships.removeAll { $0.conversationId == conversationId }
        state.discardUnassignedCreationPlacements()
        try writeFolderState(state)
        try removeLocalFileIfPresent(conversationFileURL(for: conversationId))
        try removePendingMutation(conversationId: conversationId)
        try removePendingDeletion(conversationId: conversationId)
        try attachmentRepository.deleteAll(forConversationId: conversationId)
    }

    func delete(
        _ conversationId: UUID,
        using snapshot: ConversationCloudSyncSnapshot
    ) throws {
        try Task.checkCancellation()
        try ensureDirectoryExists()
        try savePendingDeletion(conversationId: conversationId)
        try synchronize(with: snapshot)
        try removeRecoveryData(conversationId: conversationId)
    }

    func deleteAll(using snapshot: ConversationCloudSyncSnapshot) throws {
        try Task.checkCancellation()
        try ensureDirectoryExists()
        let marker = try deletionMarker(snapshot: snapshot)
        let plan = try makeSynchronizationPlan(
            snapshot: snapshot,
            conversationId: nil,
            deleteAllMarkerOverride: marker,
            mutation: nil
        )
        try Task.checkCancellation()
        try commitSynchronization(plan: plan, snapshot: snapshot)
        if fileManager.fileExists(atPath: recoveryDirectoryURL.path) {
            try fileManager.removeItem(at: recoveryDirectoryURL)
        }
        try ensureDirectoryExists()
    }

    func applyLocalDeleteAll(createCloudMarker: Bool) throws {
        let drafts = try draftStore.snapshot()
        let newestRevision = try (loadLocalConversations().map(\.updatedAt) + drafts.values.map(\.updatedAt)).max()
        let deletedAt: Date
        if createCloudMarker {
            let existingMarkerDate = try loadDeleteAllMarker()?.deletedAt
            let hasNewerConversation = newestRevision.map {
                $0 > existingMarkerDate ?? .distantPast
            } == true
            if let existingMarkerDate, !hasNewerConversation {
                deletedAt = existingMarkerDate
            } else {
                let barrier = [newestRevision, existingMarkerDate].compactMap { $0 }.max()
                deletedAt = try nextLocalDeletionDate(after: barrier)
                try saveDeleteAllMarker(ConversationDeleteAllMarker(deletedAt: deletedAt))
            }
        } else {
            let existingResetDate = try loadLocalResetMarker()?.deletedAt
            let draftBarrier = try draftStore.latestDeletionBarrier()
            let barrier = [newestRevision, existingResetDate, draftBarrier].compactMap { $0 }.max()
            deletedAt = try nextLocalDeletionDate(after: barrier)
            try saveLocalResetMarker(ConversationDeleteAllMarker(deletedAt: deletedAt))
            try removeLocalFileIfPresent(tombstonesURL)
            try removeLocalFileIfPresent(deleteAllMarkerURL)
        }
        try stageDraftRemoval([:], purgeThrough: deletedAt, reset: true)
        try removeAllPendingMutations()
        try removeAllPendingDeletions()
        try removeLocalFileIfPresent(documentsURL.appendingPathComponent(ConversationFolderState.fileName))
        try removeLocalFileIfPresent(directoryURL)
        try attachmentRepository.deleteAll()
    }

    private func nextLocalDeletionDate(after barrier: Date?) throws -> Date {
        let next = max(Date(), barrier?.addingTimeInterval(0.001) ?? .distantPast)
        return try makeDecoder().decode(Date.self, from: makeEncoder().encode(next))
    }

    func deletionTombstone(
        for conversationId: UUID,
        snapshot: ConversationCloudSyncSnapshot
    ) throws -> ConversationTombstone {
        let existingTombstone = mergeTombstones(try loadTombstones() + snapshot.tombstones)
            .first { $0.conversationId == conversationId }
        let newestRevision = [
            try loadLocalConversation(id: conversationId)?.updatedAt,
            snapshot.conversations[conversationId]?.updatedAt,
            try draftStore.record(for: conversationId)?.updatedAt,
            snapshot.drafts[conversationId]?.updatedAt
        ].compactMap { $0 }.max()
        if let existingTombstone,
           newestRevision.map({ $0 < existingTombstone.deletedAt }) ?? true {
            return existingTombstone
        }
        let barrier = [
            newestRevision,
            existingTombstone?.deletedAt,
            try loadDeleteAllMarker()?.deletedAt,
            snapshot.deleteAllMarker?.deletedAt
        ].compactMap { $0 }.max()
        return ConversationTombstone(
            conversationId: conversationId,
            deletedAt: nextModificationDate(after: barrier)
        )
    }

    private func deletionMarker(
        snapshot: ConversationCloudSyncSnapshot
    ) throws -> ConversationDeleteAllMarker {
        let existingMarker = newestMarker(try loadDeleteAllMarker(), snapshot.deleteAllMarker)
        let chatRevisions = try loadLocalConversations().map(\.updatedAt)
            + snapshot.conversations.values.map(\.updatedAt)
        let folderRevisions = try readFolderState().revisions + snapshot.folderState.revisions
        let draftRevisions = try draftStore.snapshot().values.map(\.updatedAt) + snapshot.drafts.values.map(\.updatedAt)
        let newestRevision = (chatRevisions + folderRevisions + draftRevisions).max()
        if let existingMarker,
           newestRevision.map({ $0 < existingMarker.deletedAt }) ?? true {
            return existingMarker
        }
        return ConversationDeleteAllMarker(deletedAt: nextModificationDate(after: [
            newestRevision,
            existingMarker?.deletedAt
        ].compactMap { $0 }.max()))
    }

    func removeRecoveryData(conversationId: UUID) throws {
        guard fileManager.fileExists(atPath: recoveryDirectoryURL.path) else { return }
        try manageDraftRecovery { $0.conversationId == conversationId }
        let urls = try fileManager.contentsOfDirectory(at: recoveryDirectoryURL, includingPropertiesForKeys: nil)
        for url in urls where url.lastPathComponent.hasPrefix(conversationId.uuidString) {
            try fileManager.removeItem(at: url)
        }
        let attachmentURL = recoveryDirectoryURL
            .appendingPathComponent("Attachments", isDirectory: true)
            .appendingPathComponent(conversationId.uuidString, isDirectory: true)
        try removeLocalFileIfPresent(attachmentURL)
    }

    func removeLocalFileIfPresent(_ url: URL) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
    }
}
