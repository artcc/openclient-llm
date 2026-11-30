//
//  ConversationStorage+DraftReconciliation.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ConversationStorage {
    func planDraftSynchronization(
        output: inout ConversationCloudSyncOutput,
        context: MergeContext
    ) throws -> (local: ChatDraftStore.Snapshot, removal: ChatDraftStore.Removal?) {
        let local = try draftStore.snapshot()
        let tombstones = output.tombstones
        let marker = output.deleteAllMarker
        func acceptsParent(_ parent: Conversation?) -> Bool {
            parent.map { shouldKeep($0, tombstones: tombstones, marker: marker) } ?? true
        }
        let liveParents = Set(output.conversations.map(\.id))
        output.drafts = try reconcileDrafts(
            local: local.filter { id, _ in
                acceptsParent(context.pendingMutationBases[id] ?? context.local.values[id])
            },
            cloud: context.snapshot.drafts.filter { id, _ in acceptsParent(context.snapshot.conversations[id]) },
            liveParents: liveParents,
            tombstones: tombstones, barrier: marker?.deletedAt
        )
        let localParents = Set(context.local.values.keys)
        let removed = draftsToRemove(from: local, output: output, existingLocalParents: localParents)
        var deletedParents = Dictionary(
            tombstones.filter { !liveParents.contains($0.conversationId) }.map { ($0.conversationId, $0.deletedAt) },
            uniquingKeysWith: max
        )
        if let barrier = marker?.deletedAt {
            for id in localParents.subtracting(liveParents) {
                deletedParents[id] = max(deletedParents[id] ?? barrier, barrier)
            }
        }
        return (local, try draftStore.pendingRemoval(
            matching: removed, deletedParents: deletedParents, purgeThrough: marker?.deletedAt
        ))
    }

    private func reconcileDrafts(
        local: ChatDraftStore.Snapshot,
        cloud: ChatDraftStore.Snapshot,
        liveParents: Set<UUID>,
        tombstones: [ConversationTombstone],
        barrier: Date?
    ) throws -> ChatDraftStore.Snapshot {
        let deletions = Dictionary(tombstones.map { ($0.conversationId, $0.deletedAt) }, uniquingKeysWith: max)
        let eligible = (Array(local.values) + Array(cloud.values)).filter { draft in
            liveParents.contains(draft.conversationId)
                && (barrier.map { draft.updatedAt > $0 } ?? true)
                && (deletions[draft.conversationId].map { draft.updatedAt > $0 } ?? true)
        }
        let records = try mergeRevisionedRecords(
            eligible, id: \.conversationId, date: \.updatedAt, recovery: CloudSyncManager.draftsDirectory
        )
        return Dictionary(uniqueKeysWithValues: records.map { ($0.conversationId, $0) })
    }

    private func draftsToRemove(
        from local: ChatDraftStore.Snapshot,
        output: ConversationCloudSyncOutput,
        existingLocalParents: Set<UUID>
    ) -> ChatDraftStore.Snapshot {
        let deletedParents = Set(output.tombstones.map(\.conversationId))
        return local.filter { id, draft in
            guard output.drafts[id] == nil else { return false }
            // A new composer can have a local draft before its first conversation is persisted.
            return existingLocalParents.contains(id) || deletedParents.contains(id)
                || (output.deleteAllMarker.map { draft.updatedAt <= $0.deletedAt } ?? false)
        }
    }

    func commitDrafts(_ plan: SynchronizationPlan, commitConversations: () throws -> Void) throws {
        let staged = plan.stagedDrafts
        guard try draftStore.replace(staged, ifUnchangedFrom: plan.localDrafts) else {
            throw CloudSyncError.cloudContentChanged
        }
        do {
            try commitConversations()
        } catch {
            if staged != plan.localDrafts {
                try draftStore.rollback(staged: staged, to: plan.localDrafts)
            }
            throw error
        }
        if plan.draftRemoval != nil {
            // Removal intent was committed with the parent's durable deletion metadata.
            try finishDraftRemoval()
        }
        if !plan.output.tombstones.isEmpty || plan.output.deleteAllMarker != nil {
            let deletions = Dictionary(plan.output.tombstones.map { ($0.conversationId, $0.deletedAt) },
                                       uniquingKeysWith: max)
            let parents = Set(plan.output.conversations.map(\.id))
            try manageDraftRecovery { draft in
                if let barrier = plan.output.deleteAllMarker?.deletedAt, draft.updatedAt <= barrier { return true }
                guard let date = deletions[draft.conversationId] else { return false }
                return !parents.contains(draft.conversationId) || draft.updatedAt <= date
            }
        }
        if staged != plan.localDrafts || plan.draftRemoval != nil {
            NotificationCenter.default.post(name: .chatDraftsDidChange, object: nil)
        }
    }

    func manageDraftRecovery(removing shouldRemove: (ChatDraftRecord) -> Bool) throws {
        let root = recoveryDirectoryURL.appendingPathComponent(CloudSyncManager.draftsDirectory, isDirectory: true)
        guard fileManager.fileExists(atPath: root.path) else { return }
        let urls = try fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        for url in urls where url.pathExtension == "json" {
            let record = try makeDecoder().decode(ChatDraftRecord.self, from: Data(contentsOf: url))
            if shouldRemove(record) { try fileManager.removeItem(at: url) }
        }
    }
}
