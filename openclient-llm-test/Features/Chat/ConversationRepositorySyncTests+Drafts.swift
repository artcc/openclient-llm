//
//  ConversationRepositorySyncTests+Drafts.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension ConversationRepositorySyncTests {
    func test_synchronize_localDraftEditedAfterPlanning_retriesWithNewText() async throws {
        // Given
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let chat = Conversation(modelId: "model")
        cloudSyncManager.cloudConversations = [chat]
        cloudSyncManager.cloudDrafts[chat.id] = ChatDraftRecord(
            conversationId: chat.id, text: "Downloaded", updatedAt: Date(timeIntervalSince1970: 10)
        )
        cloudSyncManager.validateConversationHandler = {
            try store.save(text: "Typed during reconciliation", for: chat.id)
        }

        // When
        let result = await sut.synchronize()

        // Then
        XCTAssertEqual(result, .synchronized)
        let saved = try XCTUnwrap(store.record(for: chat.id))
        XCTAssertEqual(saved.text, "Typed during reconciliation")
        XCTAssertEqual(cloudSyncManager.cloudDrafts[chat.id], saved)
    }

    func test_synchronize_deletedBaseOfPendingMutation_recreatedChatDoesNotInheritOfflineDraft() async throws {
        // Given
        let date = Date(timeIntervalSince1970: 1_000)
        let base = Conversation(modelId: "model", createdAt: date, updatedAt: date)
        cloudSyncManager.cloudConversations = [base]
        let initial = await sut.synchronize()
        XCTAssertEqual(initial, .synchronized)
        cloudSyncManager.cloudAvailable = false
        var offline = base
        offline.title = "Offline edit"
        let saved = try await sut.save(offline, expectedBase: base)
        let deletion = ConversationTombstone(conversationId: base.id, deletedAt: date.addingTimeInterval(1))
        XCTAssertGreaterThan(saved.updatedAt, deletion.deletedAt)
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        try store.save(text: "For the deleted chat", for: base.id)
        var recreated = base
        recreated.title = "Recreated"
        recreated.updatedAt = deletion.deletedAt.addingTimeInterval(1)
        cloudSyncManager.cloudTombstones = [deletion]
        cloudSyncManager.cloudConversations = [recreated]
        cloudSyncManager.cloudAvailable = true

        // When
        let result = await sut.synchronize()

        // Then
        XCTAssertEqual(result, .synchronized)
        let chats = try await sut.loadLocal()
        XCTAssertEqual(chats, [recreated])
        XCTAssertNil(try store.record(for: base.id))
        XCTAssertNil(cloudSyncManager.cloudDrafts[base.id])
    }

    func test_synchronize_uploadFailsDuringAnotherEdit_revertsOnlyUneditedStagedDrafts() async throws {
        // Given
        let store = ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
        let chat = Conversation(modelId: "model")
        let other = Conversation(modelId: "model")
        let local = ChatDraftRecord(conversationId: chat.id, text: "Local", updatedAt: Date(timeIntervalSince1970: 10))
        XCTAssertTrue(try store.replace([chat.id: local], ifUnchangedFrom: [:]))
        cloudSyncManager.cloudConversations = [chat, other]
        cloudSyncManager.cloudDrafts[chat.id] = ChatDraftRecord(
            conversationId: chat.id, text: "", updatedAt: local.updatedAt.addingTimeInterval(1)
        )
        cloudSyncManager.cloudDrafts[other.id] = ChatDraftRecord(
            conversationId: other.id, text: "Downloaded", updatedAt: local.updatedAt
        )
        cloudSyncManager.applyConversationHandler = {
            try store.save(text: "Typed after the download", for: other.id)
            throw CocoaError(.fileWriteOutOfSpace)
        }

        // When
        let result = await sut.synchronize()

        // Then
        XCTAssertEqual(result, .failed)
        XCTAssertEqual(try store.record(for: chat.id), local)
        XCTAssertEqual(try store.record(for: other.id)?.text, "Typed after the download")
    }
}
