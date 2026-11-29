//
//  ChatDraftStoreTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ChatDraftStoreTests: XCTestCase {
    func test_save_onlyRealEditsPublishAndAdvanceRevision_preservesExactTextAcrossStores() throws {
        // Given
        let directory = try makeDirectory()
        let center = NotificationCenter()
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: center)
        let reopened = ChatDraftStore(baseDirectory: directory, notificationCenter: center)
        let id = UUID()
        let text = "  First line\n\nSecond line  "
        let notifications: [Notification.Name] = [.chatDraftDidChangeLocally, .chatDraftsDidChange]
        let observers = notifications.map { name in
            let changes = expectation(description: name.rawValue)
            changes.expectedFulfillmentCount = 4
            changes.assertForOverFulfill = true
            return center.addObserver(forName: name, object: nil, queue: nil) {
                XCTAssertEqual($0.object as? UUID, id)
                changes.fulfill()
            }
        }
        defer { observers.forEach { center.removeObserver($0) } }

        // When
        XCTAssertNil(try reopened.record(for: id))
        try store.save(text: "", for: id)
        let explicitClear = try XCTUnwrap(reopened.record(for: id))
        XCTAssertEqual(explicitClear.text, "")
        try store.save(text: text, for: id)
        let first = try XCTUnwrap(reopened.record(for: id))
        try store.save(text: text, for: id)
        XCTAssertEqual(try reopened.record(for: id), first)
        try store.save(text: "", for: id)
        let previousClear = try XCTUnwrap(reopened.record(for: id))
        try store.save(text: "", for: id)

        // Then
        let cleared = try XCTUnwrap(reopened.record(for: id))
        XCTAssertEqual(first.text, text)
        XCTAssertGreaterThan(first.updatedAt, explicitClear.updatedAt)
        XCTAssertEqual(cleared.text, "")
        XCTAssertGreaterThan(previousClear.updatedAt, first.updatedAt)
        XCTAssertGreaterThan(cleared.updatedAt, previousClear.updatedAt)
        waitForExpectations(timeout: 1)
    }

    func test_replace_localEditAfterSnapshot_rejectsStaleMergeWithoutLosingEitherDraft() throws {
        let directory = try makeDirectory()
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let editor = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let first = UUID()
        let second = UUID()
        let future = ChatDraftRecord(
            conversationId: first, text: "Remote", updatedAt: Date(timeIntervalSince1970: 4_000_000_000.123456)
        )
        XCTAssertTrue(try store.replace([first: future], ifUnchangedFrom: [:]))
        let initial = try store.snapshot()
        XCTAssertEqual(initial[first], future)

        try editor.save(text: "Local edit", for: first)
        try editor.save(text: "Independent", for: second)
        XCTAssertFalse(try store.replace([:], ifUnchangedFrom: initial))

        let current = try store.snapshot()
        let edited = try XCTUnwrap(current[first])
        XCTAssertEqual(edited.text, "Local edit")
        XCTAssertGreaterThan(edited.updatedAt, future.updatedAt)
        XCTAssertEqual(current[second]?.text, "Independent")
        let remaining = try XCTUnwrap(current[second])
        XCTAssertTrue(try store.replace([second: remaining], ifUnchangedFrom: current))
        XCTAssertNil(try editor.record(for: first))
    }

    func test_save_corruptFile_reportsErrorAndPreservesBytes() throws {
        let directory = try makeDirectory()
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let url = directory.appendingPathComponent("ChatDrafts.json")
        let bytes = Data("invalid".utf8)
        try bytes.write(to: url)

        XCTAssertThrowsError(try store.save(text: "Edit", for: UUID()))
        XCTAssertThrowsError(try store.replace([:], ifUnchangedFrom: [:]))
        XCTAssertEqual(try Data(contentsOf: url), bytes)
    }

    func test_delete_localConversationThenReset_removesOnlyIntendedDrafts() async throws {
        let directory = try makeDirectory()
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let storage = ConversationStorage(cloudSyncManager: MockCloudSyncManager(), baseDirectory: directory)
        let first = Conversation(modelId: "first")
        let second = Conversation(modelId: "second")
        try await storage.save(first)
        try await storage.save(second)
        try store.save(text: "First", for: first.id)
        try store.save(text: "Second", for: second.id)

        try await storage.delete(first.id, synchronize: false)
        XCTAssertNil(try store.record(for: first.id))
        try store.save(text: "Flushed after deletion", for: first.id, parentRevision: first.updatedAt)
        XCTAssertNil(try store.record(for: first.id))
        XCTAssertEqual(try store.record(for: second.id)?.text, "Second")
        try store.save(text: "", for: second.id)
        try await storage.deleteAll(synchronize: false)
        try store.save(text: "Flushed after reset", for: second.id, parentRevision: second.updatedAt)
        XCTAssertTrue(try store.snapshot().isEmpty)
    }

    func test_purge_staleParentOrDraft_removesBothAndRetainsNewerPair() async throws {
        let directory = try makeDirectory()
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let storage = ConversationStorage(cloudSyncManager: MockCloudSyncManager(), baseDirectory: directory)
        let barrier = Date(timeIntervalSince1970: 1_800_000_000)
        let later = barrier.addingTimeInterval(60)
        let staleParent = Conversation(modelId: "stale", updatedAt: barrier)
        let staleDraft = Conversation(modelId: "current", updatedAt: later)
        let retained = Conversation(modelId: "current", updatedAt: later)
        for parent in [staleParent, staleDraft, retained] {
            try await storage.save(parent)
        }
        let keep = ChatDraftRecord(conversationId: retained.id, text: "Keep", updatedAt: later)
        let records = [
            staleParent.id: ChatDraftRecord(conversationId: staleParent.id, text: "Removed parent", updatedAt: later),
            staleDraft.id: ChatDraftRecord(conversationId: staleDraft.id, text: "", updatedAt: barrier),
            retained.id: keep
        ]
        XCTAssertTrue(try store.replace(records, ifUnchangedFrom: [:]))

        try await storage.purgeLocalData(through: CloudPurgeMarker(id: UUID(), deletedAt: barrier))

        XCTAssertEqual(try store.snapshot(), [retained.id: keep])
        try store.save(text: "Late clear", for: staleParent.id, parentRevision: barrier)
        XCTAssertNil(try store.record(for: staleParent.id))
        try store.save(text: "New revision", for: staleDraft.id, parentRevision: later)
        let newer = try XCTUnwrap(store.record(for: staleDraft.id))
        XCTAssertGreaterThan(newer.updatedAt, later)
    }

    func test_delete_attachmentCleanupFails_preservesConversationAndDraftAfterReopening() async throws {
        let directory = try makeDirectory()
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let attachments = MockAttachmentRepository()
        attachments.deleteAllError = CocoaError(.fileWriteNoPermission)
        let storage = ConversationStorage(
            cloudSyncManager: MockCloudSyncManager(), attachmentRepository: attachments, baseDirectory: directory
        )
        let parent = Conversation(modelId: "model")
        try await storage.save(parent)
        try store.save(text: "Do not lose", for: parent.id)

        do {
            try await storage.delete(parent.id, synchronize: false)
            XCTFail("Expected attachment cleanup failure")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileWriteNoPermission)
        }

        let reopened = ConversationStorage(cloudSyncManager: MockCloudSyncManager(), baseDirectory: directory)
        let conversations = try await reopened.loadLocal()
        XCTAssertEqual(conversations.map(\.id), [parent.id])
        XCTAssertEqual(try store.record(for: parent.id)?.text, "Do not lose")
        try store.save(text: "Still editable", for: parent.id, parentRevision: parent.updatedAt)
        XCTAssertEqual(try store.record(for: parent.id)?.text, "Still editable")
    }

    func test_remove_retriedAfterNewEdit_keepsNewerRevision() throws {
        let store = ChatDraftStore(baseDirectory: try makeDirectory(), notificationCenter: NotificationCenter())
        let id = UUID()
        try store.save(text: "Old", for: id)
        let planned = try store.snapshot().mapValues(\.updatedAt)
        try store.save(text: "New", for: id)

        try store.apply(.init(matchingRevisions: planned, deletedParents: [:], purgeThrough: nil, reset: false))

        XCTAssertEqual(try store.record(for: id)?.text, "New")
    }

    func test_delete_parentHadNoDraftAtPreflight_lateEditIsRemovedAndRecreatedParentCanWrite() async throws {
        let directory = try makeDirectory()
        let storage = ConversationStorage(cloudSyncManager: MockCloudSyncManager(), baseDirectory: directory)
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let id = UUID()
        let barrier = Date(timeIntervalSince1970: 4_000_000_000)
        try await storage.stageDraftRemoval([:], deletedParents: [id: barrier])
        try store.save(text: "Raced deletion", for: id, parentRevision: barrier)
        XCTAssertEqual(try store.record(for: id)?.text, "Raced deletion")

        try await storage.finishDraftRemoval()
        let reopened = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        try reopened.save(text: "", for: id, parentRevision: barrier)
        XCTAssertNil(try reopened.record(for: id))

        // The first save of the recreated chat can still be in flight on a device with a slower clock.
        let recreated = barrier.addingTimeInterval(1)
        try reopened.save(text: "From new parent", for: id, parentRevision: recreated)
        let fresh = try XCTUnwrap(reopened.record(for: id))
        XCTAssertGreaterThan(fresh.updatedAt, recreated)
        try reopened.save(text: "From obsolete window", for: id, parentRevision: barrier)
        XCTAssertEqual(try reopened.record(for: id), fresh)
    }

    func test_reset_firstDraftArrivesAfterPreflight_clearsItAndReplayPreservesNewChat() async throws {
        let directory = try makeDirectory()
        let storage = ConversationStorage(cloudSyncManager: MockCloudSyncManager(), baseDirectory: directory)
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let barrier = Date(timeIntervalSince1970: 4_000_000_000)
        let id = UUID()
        try await storage.stageDraftRemoval([:], purgeThrough: barrier, reset: true)
        try store.save(text: "Flushed during reset", for: id, parentRevision: barrier)
        try await storage.finishDraftRemoval()

        try store.save(text: "From old window", for: id, parentRevision: barrier)
        XCTAssertNil(try store.record(for: id))
        let newID = UUID()
        try store.save(text: "Fresh", for: newID, parentRevision: barrier.addingTimeInterval(1))
        try await storage.stageDraftRemoval([:], purgeThrough: barrier, reset: true)
        try await storage.finishDraftRemoval()
        XCTAssertEqual(try store.record(for: newID)?.text, "Fresh")
    }

    func test_save_syncEnabledAfterLocalReset_acceptsCloudParentWithItsOriginalRevision() async throws {
        let harness = try TwoDeviceCloudHarness()
        let device = harness.deviceA
        let store = ChatDraftStore(baseDirectory: device.documentsURL, notificationCenter: NotificationCenter())
        let originalRevision = Date(timeIntervalSince1970: 1_700_000_000)
        let parent = Conversation(modelId: "model", createdAt: originalRevision, updatedAt: originalRevision)
        try device.writeConversation(parent)
        let uploaded = await device.conversations.synchronize()
        XCTAssertEqual(uploaded, .synchronized)

        device.settings.setIsCloudSyncEnabled(false)
        try await device.conversations.cancelSynchronizationAndDeleteAll()
        try store.save(text: "From old window", for: parent.id, parentRevision: originalRevision)
        XCTAssertNil(try store.record(for: parent.id))

        device.settings.setIsCloudSyncEnabled(true)
        let downloaded = await device.conversations.synchronize()
        XCTAssertEqual(downloaded, .synchronized)
        let restored = try await device.conversations.loadLocal()
        XCTAssertEqual(restored, [parent])
        try store.save(text: "After restoring iCloud", for: parent.id, parentRevision: originalRevision)
        XCTAssertEqual(try store.record(for: parent.id)?.text, "After restoring iCloud")
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }
}
