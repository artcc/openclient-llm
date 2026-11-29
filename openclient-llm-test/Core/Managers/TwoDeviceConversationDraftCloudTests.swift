//
//  TwoDeviceConversationDraftCloudTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class TwoDeviceConversationDraftCloudTests: XCTestCase {
    func test_synchronize_clearedDraftWinsOverOfflineCopy_withoutChangingConversation() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let chat = makeConversation()
        try harness.deviceA.writeConversation(chat)
        try harness.deviceA.drafts.save(text: "  First line\nSecond line  ", for: chat.id)
        await synchronize(harness.deviceA, harness.deviceB)
        let original = try XCTUnwrap(harness.deviceA.drafts.record(for: chat.id))
        XCTAssertEqual(try harness.deviceB.drafts.record(for: chat.id), original)

        // When
        try harness.deviceB.drafts.save(text: "", for: chat.id)
        await synchronize(harness.deviceB, harness.deviceA)

        // Then
        let cleared = try XCTUnwrap(harness.deviceA.drafts.record(for: chat.id))
        XCTAssertEqual(cleared.text, "")
        XCTAssertGreaterThan(cleared.updatedAt, original.updatedAt)
        XCTAssertEqual(try harness.deviceB.cloud.loadConversationSyncSnapshot().drafts[chat.id], cleared)
        let chats = try await harness.deviceA.conversations.loadLocal()
        XCTAssertEqual(chats, [chat])
        let cloud = try harness.cloudBytes()
        await synchronize(harness.deviceA, harness.deviceB)
        XCTAssertEqual(try harness.cloudBytes(), cloud)
    }

    func test_deleteConversation_offlineDraft_doesNotReturnWhenParentIsRecreated() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        var chat = makeConversation()
        try harness.deviceA.writeConversation(chat)
        try harness.deviceA.drafts.save(text: "Old draft", for: chat.id)
        await synchronize(harness.deviceA, harness.deviceB)

        // When
        try await harness.deviceA.cloudDataManagement.deleteConversation(id: chat.id)
        let deleted = try harness.deviceA.cloud.loadConversationSyncSnapshot()
        let tombstone = try XCTUnwrap(deleted.tombstones.first { $0.conversationId == chat.id })
        XCTAssertNil(deleted.drafts[chat.id])
        // B still has the deleted parent and types before it hears about A's recreation.
        let late = ChatDraftRecord(
            conversationId: chat.id, text: "Offline edit", updatedAt: tombstone.deletedAt.addingTimeInterval(10)
        )
        let stale = try harness.deviceB.drafts.snapshot()
        XCTAssertTrue(try harness.deviceB.drafts.replace([chat.id: late], ifUnchangedFrom: stale))
        chat.updatedAt = tombstone.deletedAt.addingTimeInterval(1)
        try harness.deviceA.writeConversation(chat)
        await synchronize(harness.deviceA, harness.deviceB)

        // Then
        let chats = try await harness.deviceB.conversations.loadLocal()
        XCTAssertEqual(chats, [chat])
        XCTAssertNil(try harness.deviceB.drafts.record(for: chat.id))
        XCTAssertNil(try harness.deviceB.cloud.loadConversationSyncSnapshot().drafts[chat.id])
    }

    func test_synchronize_equalRevisionConflict_keepsCanonicalWinnerAndRecoversLoserLocally() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let chat = makeConversation()
        try harness.deviceA.writeConversation(chat)
        await synchronize(harness.deviceA, harness.deviceB)
        let date = chat.updatedAt.addingTimeInterval(10)
        let first = ChatDraftRecord(conversationId: chat.id, text: "A", updatedAt: date)
        let second = ChatDraftRecord(conversationId: chat.id, text: "Z", updatedAt: date)
        XCTAssertTrue(try harness.deviceA.drafts.replace([chat.id: first], ifUnchangedFrom: [:]))
        XCTAssertTrue(try harness.deviceB.drafts.replace([chat.id: second], ifUnchangedFrom: [:]))

        // When
        await synchronize(harness.deviceA, harness.deviceB, harness.deviceA)

        // Then
        XCTAssertEqual(try harness.deviceA.drafts.record(for: chat.id), second)
        XCTAssertEqual(try harness.deviceB.drafts.record(for: chat.id), second)
        let recoveryURL = harness.deviceB.documentsURL.appendingPathComponent("ConversationRecovery/ConversationDrafts")
        let files = try harness.bytes(in: recoveryURL)
        XCTAssertEqual(try files.values.map { try SyncJSONCoding.makeDecoder().decode(ChatDraftRecord.self, from: $0) },
                       [first])
        await synchronize(harness.deviceB)
        XCTAssertEqual(try harness.bytes(in: recoveryURL), files)
    }

    func test_synchronize_unsavedComposerDraft_keepsLocalDraftWithoutCreatingCloudChat() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let unsavedID = UUID()
        try harness.deviceA.drafts.save(text: "New chat", for: unsavedID)

        // When
        await synchronize(harness.deviceA, harness.deviceB)

        // Then
        XCTAssertEqual(try harness.deviceA.drafts.record(for: unsavedID)?.text, "New chat")
        XCTAssertNil(try harness.deviceB.drafts.record(for: unsavedID))
        let snapshot = try harness.deviceA.cloud.loadConversationSyncSnapshot()
        XCTAssertTrue(snapshot.conversations.isEmpty)
        XCTAssertTrue(snapshot.drafts.isEmpty)
    }

    func test_applyConversationSyncOutput_cloudDraftChangedAfterSnapshot_rejectsStaleWriter() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let chat = makeConversation()
        try harness.deviceA.writeConversation(chat)
        try harness.deviceA.drafts.save(text: "First", for: chat.id)
        await synchronize(harness.deviceA, harness.deviceB)
        let snapshot = try harness.deviceA.cloud.loadConversationSyncSnapshot()
        let stale = ConversationCloudSyncOutput(
            conversations: [chat],
            conversationData: snapshot.conversationData,
            tombstones: [],
            deleteAllMarker: nil,
            attachments: [:],
            drafts: snapshot.drafts
        )
        try harness.deviceB.drafts.save(text: "Later", for: chat.id)
        await synchronize(harness.deviceB)

        // When / Then
        XCTAssertThrowsError(try harness.deviceA.cloud.applyConversationSyncOutput(stale, basedOn: snapshot)) { error in
            XCTAssertEqual(error as? CloudSyncError, .cloudContentChanged)
        }
        XCTAssertEqual(try harness.deviceA.cloud.loadConversationSyncSnapshot().drafts[chat.id]?.text, "Later")
    }

    func test_deleteAll_draftFromFastClock_includesDraftInPurgeBarrier() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let chat = makeConversation()
        let ahead = ChatDraftRecord(
            conversationId: chat.id, text: "Future revision", updatedAt: Date(timeIntervalSince1970: 4_000_000_000)
        )
        try harness.deviceA.writeConversation(chat)
        XCTAssertTrue(try harness.deviceA.drafts.replace([chat.id: ahead], ifUnchangedFrom: [:]))
        await synchronize(harness.deviceA, harness.deviceB)
        XCTAssertEqual(try harness.deviceB.drafts.record(for: chat.id), ahead)

        // When
        let result = try await harness.deviceA.cloudDataManagement.deleteAll()
        await synchronize(harness.deviceB, harness.deviceA)

        // Then
        XCTAssertTrue(result.failedCategories.isEmpty)
        XCTAssertGreaterThan(result.marker.deletedAt, ahead.updatedAt)
        XCTAssertNil(try harness.deviceA.drafts.record(for: chat.id))
        XCTAssertNil(try harness.deviceB.drafts.record(for: chat.id))
        XCTAssertTrue(try harness.deviceA.cloud.loadConversationSyncSnapshot().drafts.isEmpty)
    }

    func test_synchronize_pendingThenCorruptDraft_preservesLocalEditUntilCloudInputIsReady() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let chat = makeConversation()
        try harness.deviceA.writeConversation(chat)
        try harness.deviceA.drafts.save(text: "First", for: chat.id)
        await synchronize(harness.deviceA, harness.deviceB)
        try harness.deviceB.drafts.save(text: "Offline edit", for: chat.id)
        let draftURL = harness.cloudDocumentsURL.appendingPathComponent("ConversationDrafts/\(chat.id.uuidString).json")
        let original = try Data(contentsOf: draftURL)
        let placeholder = draftURL.deletingLastPathComponent()
            .appendingPathComponent(".\(draftURL.lastPathComponent).icloud")
        try FileManager.default.moveItem(at: draftURL, to: placeholder)

        // When / Then
        let pending = await harness.deviceB.conversations.synchronize()
        XCTAssertEqual(pending, .pendingDownload)
        XCTAssertEqual(try Data(contentsOf: placeholder), original)
        try FileManager.default.moveItem(at: placeholder, to: draftURL)
        let corrupt = Data("invalid draft".utf8)
        try corrupt.write(to: draftURL, options: .atomic)
        let failed = await harness.deviceB.conversations.synchronize()
        XCTAssertEqual(failed, .failed)
        XCTAssertEqual(try Data(contentsOf: draftURL), corrupt)
        XCTAssertEqual(try harness.deviceB.drafts.record(for: chat.id)?.text, "Offline edit")
        try original.write(to: draftURL, options: .atomic)
        await synchronize(harness.deviceB, harness.deviceA)
        XCTAssertEqual(try harness.deviceA.drafts.record(for: chat.id)?.text, "Offline edit")
    }

    func test_synchronize_remotePurgeWithoutLocalDraft_blocksStaleSaveAndKeepsBarrierIdempotent() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let priorChat = makeConversation()
        let purge = try await harness.deviceA.cloudDataManagement.deleteAll()

        // When
        await synchronize(harness.deviceB)
        try harness.deviceB.drafts.save(text: "Stale", for: priorChat.id, parentRevision: priorChat.updatedAt)

        // Then
        XCTAssertNil(try harness.deviceB.drafts.record(for: priorChat.id))
        XCTAssertNil(try harness.deviceB.drafts.pendingRemoval(
            matching: [:], deletedParents: [:], purgeThrough: purge.marker.deletedAt
        ))
        await synchronize(harness.deviceB)
        try harness.deviceB.drafts.save(
            text: "Later", for: priorChat.id, parentRevision: purge.marker.deletedAt.addingTimeInterval(1)
        )
        XCTAssertEqual(try harness.deviceB.drafts.record(for: priorChat.id)?.text, "Later")
    }
}

private extension TwoDeviceConversationDraftCloudTests {
    func makeConversation() -> Conversation {
        let date = Date(timeIntervalSince1970: 1_000)
        return Conversation(modelId: "model", createdAt: date, updatedAt: date)
    }

    func synchronize(
        _ devices: TwoDeviceCloudHarness.Device...,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for device in devices {
            let result = await device.conversations.synchronize()
            XCTAssertEqual(result, .synchronized, file: file, line: line)
        }
    }
}

private extension TwoDeviceCloudHarness.Device {
    var drafts: ChatDraftStore { ChatDraftStore(baseDirectory: documentsURL) }
}
