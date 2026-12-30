//
//  CloudDataManagementUseCaseTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 11/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class CloudDataManagementUseCaseTests: XCTestCase {
    // MARK: - Properties

    private var cloud: MockCloudSyncManager!
    private var conversations: MockConversationRepository!
    private let index = MockConversationIndex()
    private var profile: MockUserProfileManager!
    private var memory: MockMemoryManager!
    private var templates: MockPromptTemplateRepository!
    private var settings: MockSettingsManager!
    private var sut: CloudDataManagementUseCase!

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        cloud = MockCloudSyncManager()
        conversations = MockConversationRepository()
        profile = MockUserProfileManager()
        memory = MockMemoryManager()
        templates = MockPromptTemplateRepository()
        settings = MockSettingsManager()
        settings.isCloudSyncEnabled = true
        sut = CloudDataManagementUseCase(
            cloudSyncManager: cloud,
            conversationRepository: conversations,
            index: index,
            userProfileManager: profile,
            memoryManager: memory,
            promptTemplateRepository: templates,
            settingsManager: settings,
            mutationGate: CloudSynchronizationMutationGate()
        )
    }

    override func tearDown() async throws {
        sut = nil
        templates = nil
        settings = nil
        memory = nil
        profile = nil
        conversations = nil
        cloud = nil

        try await super.tearDown()
    }

    // MARK: - Tests

    func test_deleteAll_categoryFailure_returnsExactOutcomesAndKeepsFailedLocalData() async throws {
        // Given
        memory.items = [MemoryItem(content: "Keep")]
        templates.templates = [PromptTemplate(title: "Delete", content: "Body")]
        cloud.deletionOutcomes[.memory] = .failed(.fileAccess)

        // When
        let result = try await sut.deleteAll()

        // Then
        XCTAssertEqual(result.outcomes[.memory], .failed(.fileAccess))
        XCTAssertFalse(memory.deleteLocalDataCalled)
        XCTAssertTrue(templates.deleteAllLocalCalled)
    }

    func test_retryDeletion_partialFailure_reusesMarkerAndRetriesOnlyFailure() async throws {
        // Given
        let marker = CloudPurgeMarker(id: UUID(), deletedAt: Date())
        let initial = CloudDeletionResult(
            marker: marker,
            outcomes: [
                .conversations: .deleted,
                .profile: .deleted,
                .memory: .failed(.fileAccess),
                .promptTemplates: .deleted
            ]
        )
        cloud.purgeMarker = marker

        // When
        let result = try await sut.retryDeletion(initial)

        // Then
        XCTAssertEqual(result.marker, marker)
        XCTAssertEqual(result.outcomes[.memory], .deleted)
        XCTAssertTrue(memory.deleteLocalDataCalled)
        XCTAssertEqual(conversations.purgeLocalDataCallCount, 0)
    }

    func test_retryDeleteAll_markerPersistedWithoutJournal_preservesNewerData() async throws {
        // Given
        let interruption = try await interruptedDeletion()
        let marker = CloudPurgeMarker(id: UUID(), deletedAt: Date(timeIntervalSince1970: 100))
        cloud.purgeMarker = marker
        let newer = MemoryItem(content: "Newer", updatedAt: marker.deletedAt.addingTimeInterval(1))
        memory.items = [newer]

        // When
        let result = try await sut.retryDeleteAll(interruption)

        // Then
        XCTAssertEqual(result.marker, marker)
        XCTAssertEqual(cloud.requestedDeletionCategories, [Set(CloudDataCategory.allCases)])
        XCTAssertEqual(memory.items, [newer])
    }

    func test_retryDeleteAll_newMarkerAlreadyCompleted_cleansOnlyLocalDataThroughMarker() async throws {
        // Given
        let interruption = try await interruptedDeletion()
        let marker = CloudPurgeMarker(id: UUID(), deletedAt: Date())
        cloud.purgeMarker = marker
        cloud.purgeJournal = CloudPurgeJournal(
            marker: marker,
            categoryStates: Dictionary(uniqueKeysWithValues: CloudDataCategory.allCases.map { ($0, .completed) })
        )
        let newer = MemoryItem(content: "Newer", updatedAt: marker.deletedAt.addingTimeInterval(1))
        memory.items = [MemoryItem(content: "Older", updatedAt: marker.deletedAt.addingTimeInterval(-1)), newer]

        // When
        let result = try await sut.retryDeleteAll(interruption)

        // Then
        XCTAssertEqual(result.marker, marker)
        XCTAssertEqual(result.outcomes.count, CloudDataCategory.allCases.count)
        XCTAssertTrue(result.failedCategories.isEmpty)
        XCTAssertTrue(cloud.requestedDeletionCategories.isEmpty)
        XCTAssertEqual(memory.items, [newer])
        XCTAssertEqual(conversations.purgeLocalDataCallCount, 1)
    }

    func test_retryDeleteAll_failureBeforeMarker_doesNotReusePriorCompletedPurge() async throws {
        // Given
        let previous = try await sut.deleteAll()
        let interruption = try await interruptedDeletion()

        // When
        let result = try await sut.retryDeleteAll(interruption)

        // Then
        XCTAssertNotEqual(result.marker, previous.marker)
        XCTAssertEqual(cloud.requestedDeletionCategories.count, 2)
    }

    func test_retryDeletion_cloudFailureCompletedElsewhere_cleansOnlyLocalData() async throws {
        // Given
        cloud.deletionOutcomes[.memory] = .failed(.fileAccess)
        let initial = try await sut.deleteAll()
        cloud.purgeJournal?.categoryStates[.memory] = .completed

        // When
        let result = try await sut.retryDeletion(initial)

        // Then
        XCTAssertEqual(result.outcomes[.memory], .deleted)
        XCTAssertTrue(result.failedCategories.isEmpty)
        XCTAssertEqual(cloud.requestedDeletionCategories.count, 1)
        XCTAssertTrue(memory.deleteLocalDataCalled)
        XCTAssertEqual(conversations.purgeLocalDataCallCount, 1)
    }

    func test_retryDeletion_localFailureCompletedElsewhere_requiresLocalCleanupBeforeSuccess() async throws {
        // Given
        let older = MemoryItem(content: "Older", updatedAt: Date(timeIntervalSince1970: 100))
        memory.items = [older]
        memory.mutationError = CocoaError(.fileWriteUnknown)
        let initial = try await sut.deleteAll()
        XCTAssertEqual(initial.failedCategories, [.memory])
        XCTAssertEqual(cloud.purgeJournal?.categoryStates[.memory], .cloudCleanupCompleted)
        cloud.purgeJournal?.categoryStates[.memory] = .completed
        let newer = MemoryItem(content: "Newer", updatedAt: initial.marker.deletedAt.addingTimeInterval(1))
        memory.items.append(newer)

        // When
        let failedRetry = try await sut.retryDeletion(initial)
        XCTAssertEqual(failedRetry.failedCategories, [.memory])
        XCTAssertEqual(memory.items, [older, newer])
        memory.mutationError = nil
        let result = try await sut.retryDeletion(failedRetry)

        // Then
        XCTAssertEqual(result.marker, initial.marker)
        XCTAssertEqual(result.outcomes[.memory], .deleted)
        XCTAssertEqual(memory.items, [newer])
        XCTAssertEqual(cloud.requestedDeletionCategories.count, 1)
        XCTAssertEqual(conversations.purgeLocalDataCallCount, 1)
    }

    func test_retryDeletion_someFailuresCompletedElsewhere_retriesOnlyUnfinishedCategories() async throws {
        // Given
        cloud.deletionOutcomes = [.profile: .failed(.fileAccess), .memory: .failed(.pendingDownload)]
        let initial = try await sut.deleteAll()
        cloud.purgeJournal?.categoryStates[.profile] = .completed

        // When
        let result = try await sut.retryDeletion(initial)

        // Then
        XCTAssertEqual(result.outcomes[.profile], .deleted)
        XCTAssertEqual(result.failedCategories, [.memory])
        XCTAssertEqual(cloud.requestedDeletionCategories.last, [.memory])
    }

    func test_retryDeletion_completedJournalWithoutCurrentMarker_rejectsLocalCleanup() async throws {
        // Given
        memory.mutationError = CocoaError(.fileWriteUnknown)
        let initial = try await sut.deleteAll()
        cloud.purgeJournal?.categoryStates[.memory] = .completed
        cloud.purgeMarker = nil
        memory.mutationError = nil

        // When
        do {
            _ = try await sut.retryDeletion(initial)
            XCTFail("Expected missing purge marker to prevent cleanup")
        } catch {
            // Then
            XCTAssertEqual(error as? CloudSyncError, .cloudContentChanged)
            XCTAssertFalse(memory.deleteLocalDataCalled)
            XCTAssertEqual(cloud.requestedDeletionCategories.count, 1)
        }
    }

    func test_resumeDeletion_markerOnlyCompletion_retriesEveryCategory() async throws {
        // Given
        let marker = CloudPurgeMarker(id: UUID(), deletedAt: Date())
        cloud.purgeMarker = marker

        // When
        let result = try await sut.resumeDeletion()

        // Then
        XCTAssertEqual(result?.marker, marker)
        XCTAssertEqual(result?.failedCategories, [])
        XCTAssertEqual(conversations.purgeLocalDataCallCount, 1)
        XCTAssertTrue(profile.localProfile.isEmpty)
        XCTAssertTrue(memory.deleteLocalDataCalled)
        XCTAssertTrue(templates.deleteAllLocalCalled)
    }

    func test_deleteProfile_forwardsDurableProfileDeletion() async throws {
        // Given

        // When
        try await sut.deleteProfile()

        // Then
        XCTAssertTrue(profile.deleteProfileCalled)
    }

    func test_deleteMemory_repeatedDelete_remainsIdempotentAtDomainBoundary() async throws {
        // Given
        let id = UUID()

        // When
        try await sut.deleteMemory(id: id)
        try await sut.deleteMemory(id: id)

        // Then
        XCTAssertEqual(memory.deletedId, id)
        XCTAssertTrue(memory.items.isEmpty)
    }

    func test_deleteConversationAndPurge_removeOnlyDeletedEntriesFromSpotlight() async throws {
        let one = Conversation(modelId: "chat", updatedAt: .distantPast)
        let two = Conversation(modelId: "chat", updatedAt: .distantPast)
        let newer = Conversation(modelId: "chat", updatedAt: .distantFuture)
        conversations.conversations = [one, two, newer]

        try await sut.deleteConversation(id: one.id)
        XCTAssertEqual(index.removedIDs, [one.id])
        _ = try await sut.deleteAll()

        XCTAssertEqual(index.removedIDs, [one.id, two.id])
        XCTAssertFalse(index.didClear)
        XCTAssertEqual(conversations.conversations, [newer])
    }

    func test_deleteConversation_cloudSyncDisabled_rejectsWithoutLocalDeletion() async {
        // Given
        let id = UUID()
        settings.isCloudSyncEnabled = false

        // When
        do {
            try await sut.deleteConversation(id: id)
            XCTFail("Expected disabled synchronization rejection")
        } catch {
            // Then
            XCTAssertEqual(error as? CloudDataManagementError, .cloudSyncDisabled)
            XCTAssertTrue(conversations.deletedIds.isEmpty)
        }
    }

    func test_retryDeletion_localFailure_preservesRecordCreatedAfterMarker() async throws {
        // Given
        memory.mutationError = CocoaError(.fileWriteUnknown)
        let first = try await sut.deleteAll()
        let recreated = MemoryItem(
            content: "Recreated",
            updatedAt: first.marker.deletedAt.addingTimeInterval(1)
        )
        memory.items = [recreated]
        memory.mutationError = nil

        // When
        let retried = try await sut.retryDeletion(first)

        // Then
        XCTAssertEqual(retried.outcomes[.memory], .deleted)
        XCTAssertEqual(memory.items, [recreated])
        XCTAssertEqual(cloud.requestedDeletionCategories.last, [.memory])
    }

    func test_resumeDeletion_completedCategories_retriesOnlyUnfinishedCategories() async throws {
        // Given
        let marker = CloudPurgeMarker(id: UUID(), deletedAt: Date())
        cloud.purgeMarker = marker
        cloud.purgeJournal = CloudPurgeJournal(
            marker: marker,
            categoryStates: [
                .conversations: .completed,
                .profile: .completed,
                .memory: .cloudCleanupCompleted,
                .promptTemplates: .completed
            ]
        )

        // When
        let result = try await sut.resumeDeletion()

        // Then
        XCTAssertEqual(cloud.requestedDeletionCategories, [[.memory]])
        XCTAssertEqual(result?.failedCategories, [])
        XCTAssertEqual(result?.outcomes[.conversations], .deleted)
        XCTAssertEqual(result?.outcomes[.profile], .deleted)
        XCTAssertEqual(result?.outcomes[.memory], .deleted)
        XCTAssertEqual(result?.outcomes[.promptTemplates], .deleted)
        XCTAssertEqual(conversations.purgeLocalDataCallCount, 0)
        XCTAssertTrue(memory.deleteLocalDataCalled)
    }

    func test_resumeDeletion_completedJournal_returnsNoOperation() async throws {
        // Given
        let marker = CloudPurgeMarker(id: UUID(), deletedAt: Date())
        cloud.purgeMarker = marker
        cloud.purgeJournal = CloudPurgeJournal(
            marker: marker,
            categoryStates: Dictionary(uniqueKeysWithValues: CloudDataCategory.allCases.map { ($0, .completed) })
        )

        // When
        let result = try await sut.resumeDeletion()

        // Then
        XCTAssertNil(result)
        XCTAssertTrue(cloud.requestedDeletionCategories.isEmpty)
    }

    // MARK: - Private

    private func interruptedDeletion() async throws -> InterruptedCloudDeletion {
        cloud.syncError = CocoaError(.fileWriteUnknown)
        defer { cloud.syncError = nil }
        do {
            _ = try await sut.deleteAll()
            XCTFail("Expected an interrupted purge")
            throw CocoaError(.fileWriteUnknown)
        } catch let interruption as InterruptedCloudDeletion {
            return interruption
        }
    }
}
