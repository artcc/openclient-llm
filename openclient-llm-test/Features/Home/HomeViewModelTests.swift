//
//  HomeViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 07/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class HomeViewModelTests: XCTestCase {
    // MARK: - Properties

    private var sut: HomeViewModel!
    private var mockGetSelectedModel: MockGetSelectedModelUseCase!
    private var mockLoadConversations: MockLoadConversationsUseCase!

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()
        ShortcutManager.shared.pendingAction = nil
        URLSchemeManager.shared.pendingAction = nil
        URLSchemeManager.shared.pendingResolvedConversation = nil
        mockGetSelectedModel = MockGetSelectedModelUseCase()
        mockLoadConversations = MockLoadConversationsUseCase()
        sut = HomeViewModel(
            getSelectedModelUseCase: mockGetSelectedModel,
            loadConversationsUseCase: mockLoadConversations
        )
    }

    override func tearDown() async throws {
        ShortcutManager.shared.pendingAction = nil
        URLSchemeManager.shared.pendingAction = nil
        URLSchemeManager.shared.pendingResolvedConversation = nil
        sut = nil
        mockGetSelectedModel = nil
        mockLoadConversations = nil
        try await super.tearDown()
    }

    // MARK: - App reviews

    func test_makeChatViewModel_sharesWindowVisitAndHonorsHistoryInteraction() throws {
        let suite = "HomeViewModelTests.appReview.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = AppReviewManager(defaults: defaults, session: LaunchAnnouncementSession(), timeZone: .gmt)
        for day in 1...3 {
            for _ in 1...3 { manager.recordResponse(at: Date(timeIntervalSince1970: Double(day * 86_400))) }
        }
        let reviews = ManageAppReviewUseCase(manager: manager, version: "1.0")
        sut = HomeViewModel(manageAppReviewUseCase: reviews)
        let conversation = Conversation(modelId: "chat")
        let folderID = UUID()
        let chat = sut.makeChatViewModel(for: conversation, initialFolderID: folderID, skills: SkillCatalog())
        XCTAssertEqual(chat.initialFolderID, folderID)
        let visit = try XCTUnwrap(chat.manageAppReviewUseCase)
        let back = HomeViewModel.ReviewEvent.conversationSelectionChanged(
            previous: conversation.id, current: nil, showingHistory: true
        )

        sut.send(.conversationSelectionChanged(previous: nil, current: conversation.id, showingHistory: false))
        visit.recordSuccessfulResponse(in: conversation.id, attempt: visit.attemptID)
        sut.send(.chatVisitEnded)
        sut.send(back)
        XCTAssertNil(sut.pendingReviewRequestID)

        sut.send(.conversationSelectionChanged(previous: nil, current: conversation.id, showingHistory: false))
        visit.recordSuccessfulResponse(in: conversation.id, attempt: visit.attemptID)
        sut.send(back)
        XCTAssertNotNil(sut.pendingReviewRequestID)
        sut.send(.cancelPendingReview)
        XCTAssertNil(sut.pendingReviewRequestID)
    }

    // MARK: - newChatShortcutTriggered

    func test_send_newChatShortcutTriggered_setsConversationWithCorrectModelId() {
        mockGetSelectedModel.modelId = "gpt-4o"

        sut.send(.newChatShortcutTriggered)

        XCTAssertEqual(sut.pendingConversation?.modelId, "gpt-4o")
    }

    func test_send_newChatShortcutTriggered_whenNoModelSelected_usesEmptyString() {
        mockGetSelectedModel.modelId = ""

        sut.send(.newChatShortcutTriggered)

        XCTAssertEqual(sut.pendingConversation?.modelId, "")
    }

    func test_send_newPrivateChatShortcutTriggered_requestsPrivateChatWithoutConversation() {
        // When
        sut.send(.newPrivateChatShortcutTriggered)

        // Then
        XCTAssertTrue(sut.isPrivateChatRequested)
        XCTAssertNil(sut.pendingConversation)
    }

    func test_send_privateChatRequestConsumed_clearsPrivateChatRequest() {
        // Given
        sut.send(.newPrivateChatShortcutTriggered)

        // When
        sut.send(.privateChatRequestConsumed)

        // Then
        XCTAssertFalse(sut.isPrivateChatRequested)
    }

    // MARK: - pendingConversationConsumed

    func test_send_pendingConversationConsumed_clearsConversation() {
        mockGetSelectedModel.modelId = "gpt-4o"
        sut.send(.newChatShortcutTriggered)
        XCTAssertNotNil(sut.pendingConversation)

        sut.send(.pendingConversationConsumed)

        XCTAssertNil(sut.pendingConversation)
    }

    func test_send_pendingConversationConsumed_whenNilAlready_remainsNil() {
        sut.send(.pendingConversationConsumed)

        XCTAssertNil(sut.pendingConversation)
    }

    // MARK: - shortcutActionConsumed

    func test_send_shortcutActionConsumed_clearsPendingShortcutAction() {
        ShortcutManager.shared.pendingAction = .newChat
        XCTAssertNotNil(sut.pendingShortcutAction)

        sut.send(.shortcutActionConsumed)

        XCTAssertNil(sut.pendingShortcutAction)
        ShortcutManager.shared.pendingAction = nil
    }

    func test_pendingShortcutAction_reflectsShortcutManager() {
        ShortcutManager.shared.pendingAction = .search

        XCTAssertEqual(sut.pendingShortcutAction, .search)

        ShortcutManager.shared.pendingAction = nil
    }

    // MARK: - urlSchemeActionReceived

    func test_send_urlSchemeActionReceived_newChat_setsConversation() {
        // Given
        mockGetSelectedModel.modelId = "gpt-4o"
        URLSchemeManager.shared.pendingAction = .newChat

        // When
        sut.send(.urlSchemeActionReceived)

        // Then
        XCTAssertEqual(sut.pendingConversation?.modelId, "gpt-4o")
        XCTAssertNil(sut.pendingURLSchemeAction)
    }

    func test_send_urlSchemeActionReceived_search_setsPendingSearchShortcut() {
        // Given
        URLSchemeManager.shared.pendingAction = .search

        // When
        sut.send(.urlSchemeActionReceived)

        // Then
        XCTAssertEqual(sut.pendingShortcutAction, .search)
        XCTAssertNil(sut.pendingURLSchemeAction)
    }

    func test_send_urlSchemeActionReceived_withResolvedConversation_usesConversationWithoutReloading() {
        // Given
        let conversation = Conversation(modelId: "gpt-4o")
        URLSchemeManager.shared.pendingResolvedConversation = conversation
        URLSchemeManager.shared.pendingAction = .conversation(id: conversation.id)

        // When
        sut.send(.urlSchemeActionReceived)

        // Then
        XCTAssertEqual(sut.pendingConversation, conversation)
        XCTAssertNil(URLSchemeManager.shared.pendingResolvedConversation)
        XCTAssertEqual(mockLoadConversations.executeCallCount, 0)
    }

    // MARK: - spotlightConversationRequested

    func test_send_spotlightConversationRequested_withMatchingId_setsPendingConversation() async throws {
        let id = UUID()
        let conversation = Conversation(id: id, modelId: "gpt-4o")
        mockLoadConversations.result = .success([conversation])

        sut.send(.spotlightConversationRequested(id))
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(sut.pendingConversation?.id, id)
    }

    func test_send_spotlightConversationRequested_withNonMatchingId_doesNotSetConversation() async throws {
        let conversation = Conversation(id: UUID(), modelId: "gpt-4o")
        mockLoadConversations.result = .success([conversation])

        sut.send(.spotlightConversationRequested(UUID()))
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertNil(sut.pendingConversation)
    }

    func test_send_spotlightConversationRequested_whenLoadFails_doesNotSetConversation() async throws {
        mockLoadConversations.result = .failure(URLError(.notConnectedToInternet))

        sut.send(.spotlightConversationRequested(UUID()))
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertNil(sut.pendingConversation)
    }

    // MARK: - shareItemReceived

    func test_send_shareItemReceived_setsPendingConversationWithSelectedModel() {
        mockGetSelectedModel.modelId = "gpt-4o"

        sut.send(.shareItemReceived)

        XCTAssertEqual(sut.pendingConversation?.modelId, "gpt-4o")
    }

    func test_send_shareItemReceived_clearsPendingShareFlag() {
        ShareManager.shared.hasPendingShare = true
        sut = HomeViewModel(
            getSelectedModelUseCase: mockGetSelectedModel,
            loadConversationsUseCase: mockLoadConversations,
            shareManager: ShareManager.shared
        )

        sut.send(.shareItemReceived)

        XCTAssertFalse(sut.hasPendingShare)
        ShareManager.shared.hasPendingShare = false
    }

    func test_hasPendingShare_reflectsShareManager() {
        ShareManager.shared.hasPendingShare = true

        XCTAssertTrue(sut.hasPendingShare)

        ShareManager.shared.hasPendingShare = false
        XCTAssertFalse(sut.hasPendingShare)
    }

    // MARK: - shareItemConsumed

    func test_send_shareItemConsumed_clearsPendingShareItem() {
        sut.send(.shareItemReceived)

        sut.send(.shareItemConsumed)

        XCTAssertNil(sut.pendingShareItem)
    }

    func test_send_shareItemConsumed_whenNilAlready_remainsNil() {
        sut.send(.shareItemConsumed)

        XCTAssertNil(sut.pendingShareItem)
    }
}
