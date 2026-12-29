//
//  ConversationListViewModelTests+CloudSync.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 09/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

// MARK: - Tests - Cloud Sync

@MainActor
extension ConversationListViewModelTests {
    func test_send_repeatedRefreshTaps_ignoresDuplicatesUntilReloadFinishes() async {
        // Given
        sut = makeViewModel(state: .loaded(.init()))
        mockLoadConversations.result = .success([])

        // When
        sut.send(.refreshTapped)
        sut.send(.refreshTapped)

        // Then
        XCTAssertTrue(sut.isRefreshingManually)
        await waitUntil { !self.sut.isRefreshingManually }
        XCTAssertEqual(mockSyncConversations.executeCallCount, 1)

        sut.send(.refreshTapped)
        await waitUntil { !self.sut.isRefreshingManually }
        XCTAssertEqual(mockSyncConversations.executeCallCount, 2)
    }

    func test_send_refreshTapped_synchronizesBeforeReloadingConversations() async throws {
        // Given
        mockLoadConversations.result = .success([])
        mockFetchModels.result = .success([])
        sut.send(.viewAppeared)
        for _ in 0..<10 { await Task.yield() }
        let remoteConversation = Conversation(modelId: "gpt-4")
        mockLoadConversations.result = .success([remoteConversation])

        // When
        sut.send(.refreshTapped)
        await waitUntil {
            guard case .loaded(let loadedState) = self.sut.state else { return false }
            return self.mockSyncConversations.executeCallCount == 2
                && loadedState.conversations == [remoteConversation]
        }

        // Then
        XCTAssertEqual(mockSyncConversations.executeCallCount, 2)
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.conversations, [remoteConversation])
    }

    func test_conversationUpdateNotification_reloadsWithoutStartingSynchronization() async throws {
        // Given
        mockLoadConversations.result = .success([])
        mockFetchModels.result = .success([])
        sut.send(.viewAppeared)
        for _ in 0..<10 { await Task.yield() }
        let remoteConversation = Conversation(modelId: "gpt-4")
        mockLoadConversations.result = .success([remoteConversation])
        let folder = ConversationFolder(id: UUID(), name: "Renamed in another window", updatedAt: .now)
        mockFolders.snapshot = .init(folders: [folder], memberships: [
            .init(conversationId: remoteConversation.id, folderId: folder.id, updatedAt: .now)
        ])

        // When
        NotificationCenter.default.post(name: .conversationDidUpdate, object: nil)
        await waitUntil {
            guard case .loaded(let loadedState) = self.sut.state else { return false }
            return loadedState.conversations == [remoteConversation]
                && loadedState.folderName(for: remoteConversation.id) == folder.name
        }

        // Then
        XCTAssertEqual(mockSyncConversations.executeCallCount, 1)
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.conversations, [remoteConversation])
    }

    func test_refreshAsync_syncDisabledDuringPendingDownload_skipsScheduledRetry() async {
        // Given
        mockSettingsManager.isCloudSyncEnabled = true
        let gate = TestAsyncGate()
        let started = expectation(description: "Synchronization in flight")
        mockSyncConversations.executeHandler = {
            started.fulfill()
            await gate.wait()
            return .pendingDownload
        }
        let refresh = Task { await sut.refreshAsync() }
        await fulfillment(of: [started], timeout: 2)

        // When
        mockSettingsManager.isCloudSyncEnabled = false
        await gate.open()
        await refresh.value

        // Then
        XCTAssertNil(sut.cloudRetryTask)
        XCTAssertEqual(mockSyncConversations.executeCallCount, 1)
    }

    func test_refreshAsync_disableAndReenable_cancelsScheduledRetryWithoutStartingAnotherSync() async throws {
        // Given
        sut = makeViewModel(state: .loaded(.init()), retryDelays: [.seconds(60)])
        mockSettingsManager.isCloudSyncEnabled = true
        mockSyncConversations.results = [.pendingDownload, .synchronized]
        await sut.refreshAsync()
        let retry = try XCTUnwrap(sut.cloudRetryTask)
        defer { retry.cancel() }

        // When
        setSyncIntent(false)
        setSyncIntent(true)

        // Then
        guard retry.isCancelled else { return XCTFail("Expected immediate cancellation of the old retry") }
        await retry.value
        XCTAssertNil(sut.cloudRetryTask)
        XCTAssertEqual(mockSyncConversations.executeCallCount, 1)
        XCTAssertEqual(mockLoadConversations.executeLocallyCallCount, 1)
        await sut.refreshAsync()
        XCTAssertEqual(mockSyncConversations.executeCallCount, 2)
    }

    func test_refreshAsync_oldDownloadAfterReenable_doesNotScheduleRetryOrReload() async {
        // Given
        sut = makeViewModel(state: .loaded(.init()))
        mockSettingsManager.isCloudSyncEnabled = true
        let gate = TestAsyncGate()
        let started = expectation(description: "Download started before intent change")
        mockSyncConversations.executeHandler = {
            started.fulfill()
            await gate.wait()
            return .pendingDownload
        }
        let refresh = Task { await sut.refreshAsync() }
        await fulfillment(of: [started], timeout: 2)

        // When
        setSyncIntent(false)
        setSyncIntent(true)
        await gate.open()
        await refresh.value

        // Then
        XCTAssertEqual(mockLoadConversations.executeLocallyCallCount, 0)
        XCTAssertEqual(mockSyncConversations.executeCallCount, 1)
        XCTAssertNil(sut.cloudRetryTask)
    }

    private func setSyncIntent(_ enabled: Bool) {
        mockSettingsManager.isCloudSyncEnabled = enabled
        historyEvents.post(name: .cloudSyncIntentDidChange, object: nil)
    }

    func test_send_viewAppeared_withPendingDownload_retriesSynchronizationOnce() async throws {
        // Given
        mockLoadConversations.result = .success([])
        mockFetchModels.result = .success([])
        mockSyncConversations.results = [.pendingDownload, .synchronized]
        mockSettingsManager.isCloudSyncEnabled = true

        // When
        sut.send(.viewAppeared)
        await waitUntil { self.mockSyncConversations.executeCallCount == 2 }

        // Then
        XCTAssertEqual(mockSyncConversations.executeCallCount, 2)
    }
}
