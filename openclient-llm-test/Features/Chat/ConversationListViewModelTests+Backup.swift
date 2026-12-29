//
//  ConversationListViewModelTests+Backup.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/07/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension ConversationListViewModelTests {
    // MARK: - Tests — Backup

    func test_exportConversation_sameTitle_exportsOnlyRequestedChatAndRejectsRemovedID() throws {
        // Given
        let first = Conversation(title: "Same", modelId: "first")
        let second = Conversation(title: "Same", modelId: "second")
        sut = makeViewModel(state: .loaded(.init(conversations: [first, second])))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // When
        let data = try sut.exportConversation(second)
        var changed = second
        changed.messages.append(.init(role: .user, content: "Later private edit"))
        sut.updateLoadedState(.init(conversations: [changed]))

        // Then
        let document = try decoder.decode(ConversationExportDocument.self, from: data)
        XCTAssertEqual(document.conversations.map(\.conversation.id), [second.id])
        XCTAssertThrowsError(try sut.exportConversation(second))
        XCTAssertThrowsError(try sut.exportConversation(first))
    }

    func test_reloadConversations_externalDeletion_keepsUnrelatedBackupError() async {
        // Given
        sut = makeViewModel(state: .loaded(.init(conversations: [Conversation(modelId: "chat")])))
        sut.send(.backupExportWriteFailed)
        mockLoadConversations.result = .success([])

        // When
        await sut.reloadConversations()

        // Then
        guard case .loaded(let state) = sut.state else { return XCTFail("Missing history") }
        XCTAssertTrue(state.conversations.isEmpty)
        XCTAssertNotNil(state.errorMessage)
    }

    func test_send_resetDuringExport_doesNotPresentDeletedBackup() async throws {
        // Given
        let export = SuspendedExport(started: expectation(description: "Exporting deleted history"))
        sut = makeViewModel(state: .loaded(.init()), export: export)
        sut.send(.exportBackupTapped)
        let pending = try XCTUnwrap(sut.pendingOperations.values.first)
        await fulfillment(of: [export.started], timeout: 2)

        // When
        await resetAndWaitForHistory()
        await export.gate.open()
        await pending.value

        // Then
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected reset history") }
        XCTAssertNil(state.backupData)
        XCTAssertNil(state.errorMessage)
    }

    func test_send_resetBeforeImportStarts_doesNotImportDeletedData() async throws {
        sut = makeViewModel(state: .loaded(.init()))
        sut.send(.importBackupData(Data("old".utf8)))
        let pending = try XCTUnwrap(sut.pendingOperations.values.first)

        resetEvents.publish()
        await pending.value
        for task in sut.pendingOperations.values { await task.value }

        XCTAssertTrue(mockImportConversations.importedData.isEmpty)
    }

    func test_send_exportBackupTapped_storesBackupData() async throws {
        // Given
        let backupData = Data("backup".utf8)
        mockLoadConversations.result = .success([])
        mockFetchModels.result = .success([])
        mockExportBackup.result = .success(backupData)
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // When
        sut.send(.exportBackupTapped)
        await waitUntil {
            guard case .loaded(let loadedState) = self.sut.state else { return false }
            return loadedState.backupData == backupData
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertEqual(mockExportBackup.executeCallCount, 1)
        XCTAssertEqual(loadedState.backupData, backupData)
    }

    func test_send_importBackupData_reloadsConversationsAndStoresResult() async throws {
        // Given
        let importedConversation = Conversation(modelId: "gpt-4")
        let importedFolder = ConversationFolder(id: UUID(), name: "Restored", updatedAt: .now)
        let result = ImportConversationsResult(
            importedConversationCount: 1,
            importedFolderCount: 1,
            restoredAttachmentCount: 2,
            skippedAttachmentCount: 0
        )
        mockLoadConversations.result = .success([])
        mockFetchModels.result = .success([])
        mockImportConversations.result = .success(result)
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))
        mockLoadConversations.result = .success([importedConversation])
        mockFolders.snapshot = .init(folders: [importedFolder], memberships: [])

        // When
        let backupData = Data("backup".utf8)
        sut.send(.importBackupData(backupData))
        await waitUntil {
            guard case .loaded(let loadedState) = self.sut.state else { return false }
            return loadedState.importResult == result
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertEqual(mockImportConversations.importedData, [backupData])
        XCTAssertEqual(loadedState.conversations, [importedConversation])
        XCTAssertEqual(loadedState.folders, [importedFolder])
        XCTAssertEqual(loadedState.importResult, result)
    }

    func test_send_importBackupData_reloadFailsAfterCommit_preservesCountWithWarning() async throws {
        // Given
        let result = ImportConversationsResult(
            importedConversationCount: 1, restoredAttachmentCount: 0, skippedAttachmentCount: 0
        )
        sut = makeViewModel(state: .loaded(.init()))
        mockImportConversations.result = .success(result)
        mockLoadConversations.result = .failure(CocoaError(.fileReadUnknown))

        // When
        sut.send(.importBackupData(Data()))
        let pending = try XCTUnwrap(sut.pendingOperations.values.first)
        await pending.value

        // Then
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Missing history") }
        XCTAssertEqual(loaded.importResult, result)
        XCTAssertNotNil(loaded.errorMessage)
        XCTAssertEqual(mockImportConversations.importedData.count, 1)
    }

    func test_send_importBackupData_whenImportFails_setsError() async throws {
        // Given
        mockLoadConversations.result = .success([])
        mockFetchModels.result = .success([])
        mockImportConversations.result = .failure(NSError(domain: "test", code: 1))
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // When
        sut.send(.importBackupData(Data("invalid".utf8)))
        await waitUntil {
            guard case .loaded(let loadedState) = self.sut.state else { return false }
            return loadedState.errorMessage != nil
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertNotNil(loadedState.errorMessage)
        XCTAssertNil(loadedState.importResult)
    }

    func test_send_importResultConsumed_clearsResult() async throws {
        // Given
        mockLoadConversations.result = .success([])
        mockFetchModels.result = .success([])
        mockImportConversations.result = .success(
            ImportConversationsResult(
                importedConversationCount: 1,
                restoredAttachmentCount: 0,
                skippedAttachmentCount: 0
            )
        )
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))
        sut.send(.importBackupData(Data()))
        await waitUntil {
            guard case .loaded(let loadedState) = self.sut.state else { return false }
            return loadedState.importResult != nil
        }

        // When
        sut.send(.importResultConsumed)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertNil(loadedState.importResult)
    }
}

private struct SuspendedExport: ExportBackupUseCaseProtocol {
    let started: XCTestExpectation
    let gate = TestAsyncGate()

    func execute() async throws -> Data {
        started.fulfill()
        await gate.wait()
        return Data("deleted".utf8)
    }
}
