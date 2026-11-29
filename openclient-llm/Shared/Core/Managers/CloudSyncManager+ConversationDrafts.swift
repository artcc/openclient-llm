//
//  CloudSyncManager+ConversationDrafts.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension CloudSyncManager {
    static let draftsDirectory = "ConversationDrafts"

    func loadConversationDrafts(in documentsURL: URL) throws -> [UUID: ChatDraftRecord] {
        let records: [ChatDraftRecord] = try readConversationRecords(
            in: documentsURL, directory: Self.draftsDirectory, id: \.conversationId
        )
        // The reader verifies the canonical UUID filename, so each key occurs at most once.
        return Dictionary(uniqueKeysWithValues: records.map { ($0.conversationId, $0) })
    }

    func validateDraftTransition(
        _ output: ConversationCloudSyncOutput,
        from snapshot: ConversationCloudSyncSnapshot
    ) throws {
        let parents = Set(output.conversations.map(\.id))
        let deletions = Dictionary(
            (snapshot.tombstones + output.tombstones).map { ($0.conversationId, $0.deletedAt) },
            uniquingKeysWith: max
        )
        let barrier = [snapshot.deleteAllMarker?.deletedAt, output.deleteAllMarker?.deletedAt].compactMap { $0 }.max()
        func isDeleted(_ record: ChatDraftRecord) -> Bool {
            if let barrier, record.updatedAt <= barrier { return true }
            guard let deletion = deletions[record.conversationId] else { return false }
            return !parents.contains(record.conversationId) || record.updatedAt <= deletion
        }

        for (id, record) in output.drafts {
            guard id == record.conversationId, parents.contains(id), !isDeleted(record) else {
                throw CloudSyncError.invalidConversationData
            }
        }
        for (id, previous) in snapshot.drafts where !isDeleted(previous) {
            if let parent = snapshot.conversations[id],
               let deletedAt = [barrier, deletions[id]].compactMap({ $0 }).max(),
               parent.updatedAt <= deletedAt { continue }
            // Absence (including a parent that hasn't arrived) is not a draft deletion.
            guard let winner = output.drafts[id], winner.updatedAt >= previous.updatedAt else {
                throw CloudSyncError.invalidConversationData
            }
        }
    }

    func writeConversationDrafts(
        _ drafts: [UUID: ChatDraftRecord],
        replacing previous: [UUID: ChatDraftRecord],
        in documentsURL: URL,
        checkSession: () throws -> Void
    ) throws {
        try writeConversationRecords(
            Array(drafts.values), replacing: Array(previous.values),
            directory: documentsURL.appendingPathComponent(Self.draftsDirectory, isDirectory: true),
            id: \.conversationId, checkSession: checkSession
        )
    }
}
