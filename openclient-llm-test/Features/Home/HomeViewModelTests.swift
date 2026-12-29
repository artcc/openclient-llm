//
//  HomeViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 07/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation
import XCTest
@testable import openclient_llm

@MainActor
final class HomeViewModelTests: XCTestCase {
    // MARK: - Properties

    private var sut: HomeViewModel!
    private var mockGetSelectedModel: MockGetSelectedModelUseCase!
    private var mockLoadConversations: MockLoadConversationsUseCase!
    private let shortcuts = TestShortcuts()
    private let shares = TestShares()
    private let links = TestURLSchemes()

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()
        mockGetSelectedModel = MockGetSelectedModelUseCase()
        mockLoadConversations = MockLoadConversationsUseCase()
        sut = HomeViewModel(
            getSelectedModelUseCase: mockGetSelectedModel,
            loadConversationsUseCase: mockLoadConversations,
            manageShortcutsUseCase: ManageShortcutsUseCase(manager: shortcuts),
            receiveShareUseCase: ReceiveShareUseCase(manager: shares),
            resolveURLSchemeUseCase: ResolveURLSchemeUseCase(manager: links)
        )
    }

    override func tearDown() async throws {
        sut = nil
        mockGetSelectedModel = nil
        mockLoadConversations = nil
        try await super.tearDown()
    }

    func test_hasExternalEntry_anotherWindowReceivesLink_reflectsSharedSession() async {
        let session = LaunchAnnouncementSession()
        let settings = MockSettingsManager()
        let otherWindow = ManageLaunchAnnouncementsUseCase(settings: settings, session: session)
        sut = HomeViewModel(
            manageLaunchAnnouncementsUseCase: ManageLaunchAnnouncementsUseCase(settings: settings, session: session)
        )
        let changed = expectation(description: "External entry invalidated news visibility")
        withObservationTracking {
            XCTAssertFalse(sut.hasExternalEntry)
        } onChange: {
            changed.fulfill()
        }

        otherWindow.recordExternalEntry()

        await fulfillment(of: [changed], timeout: 1)
        XCTAssertTrue(sut.hasExternalEntry)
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

    // MARK: - Shortcuts

    func test_consumeShortcut_pendingAction_consumedOnceAcrossWindows() {
        let otherWindow = HomeViewModel(manageShortcutsUseCase: ManageShortcutsUseCase(manager: shortcuts))
        for action in [ShortcutAction.newChat, .newPrivateChat, .search] {
            shortcuts.pendingAction = action

            XCTAssertEqual(sut.consumeShortcut(), action)
            XCTAssertNil(otherWindow.consumeShortcut())
            XCTAssertNil(sut.pendingShortcutAction)
        }
    }

    func test_pendingShortcutAction_externalChange_notifiesHome() async {
        let changed = expectation(description: "Pending shortcut changed")
        withObservationTracking {
            XCTAssertNil(sut.pendingShortcutAction)
        } onChange: {
            changed.fulfill()
        }

        shortcuts.pendingAction = .search
        await fulfillment(of: [changed], timeout: 1)
        XCTAssertEqual(sut.pendingShortcutAction, .search)
    }
}

// MARK: - URL schemes and Spotlight

extension HomeViewModelTests {
    func test_pendingURLSchemeAction_externalChange_notifiesHomeAndIsConsumedOnce() async {
        let changed = expectation(description: "Deep link received")
        withObservationTracking {
            XCTAssertNil(sut.pendingURLSchemeAction)
        } onChange: {
            changed.fulfill()
        }

        links.pendingAction = .newChat
        await fulfillment(of: [changed], timeout: 1)
        XCTAssertEqual(sut.pendingURLSchemeAction, .newChat)
        sut.send(.urlSchemeActionReceived)
        let otherWindow = HomeViewModel(resolveURLSchemeUseCase: ResolveURLSchemeUseCase(manager: links))
        otherWindow.send(.urlSchemeActionReceived)

        XCTAssertNotNil(sut.pendingConversation)
        XCTAssertNil(otherWindow.pendingConversation)
    }

    func test_send_urlSchemeActionReceived_newChat_setsConversation() {
        // Given
        mockGetSelectedModel.modelId = "gpt-4o"
        links.pendingAction = .newChat

        // When
        sut.send(.urlSchemeActionReceived)

        // Then
        XCTAssertEqual(sut.pendingConversation?.modelId, "gpt-4o")
        XCTAssertNil(sut.pendingURLSchemeAction)
    }

    func test_send_urlSchemeActionReceived_search_setsPendingSearchShortcut() {
        // Given
        links.pendingAction = .search

        // When
        sut.send(.urlSchemeActionReceived)

        // Then
        XCTAssertEqual(sut.pendingShortcutAction, .search)
        XCTAssertNil(sut.pendingURLSchemeAction)
    }

    func test_send_urlSchemeActionReceived_withResolvedConversation_usesConversationWithoutReloading() {
        // Given
        let conversation = Conversation(modelId: "gpt-4o")
        links.pendingResolvedConversation = conversation
        links.pendingAction = .conversation(id: conversation.id)

        // When
        sut.send(.urlSchemeActionReceived)

        // Then
        XCTAssertEqual(sut.pendingConversation, conversation)
        XCTAssertNil(links.pendingResolvedConversation)
        XCTAssertEqual(mockLoadConversations.executeCallCount, 0)
    }

    func test_send_mismatchedHandoff_loadsRequestedConversationByID() async {
        let requested = Conversation(modelId: "chat")
        let other = Conversation(modelId: "other")
        mockLoadConversations.result = .success([other, requested])
        links.pendingResolvedConversation = other
        links.pendingAction = .conversation(id: requested.id)

        sut.send(.urlSchemeActionReceived)
        await sut.conversationLookup?.value

        XCTAssertEqual(sut.pendingConversation, requested)
        XCTAssertNil(links.pendingResolvedConversation)
        XCTAssertNil(sut.pendingURLSchemeAction)
    }

    func test_send_lookupSupersededByShare_keepsShareDestination() async throws {
        let previous = Conversation(modelId: "previous")
        mockLoadConversations.result = .success([previous])
        links.pendingAction = .conversation(id: previous.id)
        sut.send(.urlSchemeActionReceived)
        let lookup = try XCTUnwrap(sut.conversationLookup)

        shares.hasPendingShare = true
        sut.send(.shareItemReceived)
        let target = try XCTUnwrap(sut.pendingConversation)
        await lookup.value

        XCTAssertNotEqual(target.id, previous.id)
        XCTAssertEqual(sut.pendingConversation?.id, target.id)
    }

    func test_makeChatViewModel_deepLink_prefillsOnlyDestinationOnceWithoutSending() throws {
        mockGetSelectedModel.modelId = "chat"
        links.pendingAction = .chat(text: "Read this", url: "https://example.test")
        sut.send(.urlSchemeActionReceived)
        let target = try XCTUnwrap(sut.pendingConversation)
        sut.send(.pendingConversationConsumed)
        let folder = UUID()
        let other = sut.makeChatViewModel(for: Conversation(modelId: ""), initialFolderID: folder, skills: .init())
        XCTAssertEqual(other.initialFolderID, folder)
        XCTAssertNil(other.consumeChatInputUseCase)

        let chat = sut.makeChatViewModel(for: target, initialFolderID: folder, skills: .init())
        chat.publishInitialState(models: [], localOnly: true)

        XCTAssertEqual(target.modelId, "chat")
        XCTAssertNil(chat.initialFolderID)
        XCTAssertEqual(chat.composerText, "Read this\nhttps://example.test")
        XCTAssertNil(chat.streamTask)
        XCTAssertNil(chat.consumeChatInputUseCase?.consume(for: target.id))
    }

    func test_send_missingConversationDuringChatLoad_preservesOriginalPrefill() async throws {
        links.pendingAction = .chat(text: "Keep this", url: nil)
        sut.send(.urlSchemeActionReceived)
        let target = try XCTUnwrap(sut.pendingConversation)
        sut.send(.pendingConversationConsumed)
        let chat = sut.makeChatViewModel(for: target, initialFolderID: nil, skills: .init())

        links.pendingAction = .conversation(id: UUID())
        sut.send(.urlSchemeActionReceived)
        await sut.conversationLookup?.value
        chat.publishInitialState(models: [], localOnly: true)

        XCTAssertNil(sut.pendingConversation)
        XCTAssertEqual(chat.composerText, "Keep this")
    }

    func test_consumeAction_chatWithEmptyParts_omitsEmptyLines() {
        let useCase = ResolveURLSchemeUseCase(manager: links)
        for (text, url, expected) in [("Hello", "", "Hello"), ("", "url", "url"), ("", "", "")] {
            links.pendingAction = .chat(text: text, url: url)
            guard case .newChat(let id) = useCase.consumeAction() else { return XCTFail("Expected a new chat") }
            let input = useCase.consume(for: id)
            XCTAssertEqual(input?.text, expected.isEmpty ? nil : expected)
        }
    }

    // MARK: - spotlightConversationRequested

    func test_send_spotlightConversationRequested_withMatchingId_setsPendingConversation() async {
        let id = UUID()
        let conversation = Conversation(id: id, modelId: "gpt-4o")
        mockLoadConversations.result = .success([conversation])

        sut.send(.spotlightConversationRequested(id))
        await sut.conversationLookup?.value

        XCTAssertEqual(sut.pendingConversation?.id, id)
    }

    func test_send_spotlightConversationRequested_withNonMatchingId_doesNotSetConversation() async {
        let conversation = Conversation(id: UUID(), modelId: "gpt-4o")
        mockLoadConversations.result = .success([conversation])

        sut.send(.spotlightConversationRequested(UUID()))
        await sut.conversationLookup?.value

        XCTAssertNil(sut.pendingConversation)
    }

    func test_send_spotlightConversationRequested_whenLoadFails_doesNotSetConversation() async {
        mockLoadConversations.result = .failure(URLError(.notConnectedToInternet))

        sut.send(.spotlightConversationRequested(UUID()))
        await sut.conversationLookup?.value

        XCTAssertNil(sut.pendingConversation)
    }
}

// MARK: - Shares

extension HomeViewModelTests {
    func test_send_shareItemReceived_setsPendingConversationWithSelectedModel() {
        mockGetSelectedModel.modelId = "gpt-4o"
        shares.hasPendingShare = true

        sut.send(.shareItemReceived)

        XCTAssertEqual(sut.pendingConversation?.modelId, "gpt-4o")
    }

    func test_send_shareItemReceived_consumesSignalOnce() {
        shares.hasPendingShare = true
        sut.send(.shareItemReceived)
        sut.send(.pendingConversationConsumed)
        sut.send(.shareItemReceived)

        XCTAssertFalse(sut.hasPendingShare)
        XCTAssertNil(sut.pendingConversation)
    }

    func test_hasPendingShare_externalChange_notifiesHome() async {
        let changed = expectation(description: "Share received")
        withObservationTracking {
            XCTAssertFalse(sut.hasPendingShare)
        } onChange: {
            changed.fulfill()
        }
        shares.hasPendingShare = true
        await fulfillment(of: [changed], timeout: 1)
        XCTAssertTrue(sut.hasPendingShare)
    }

    func test_makeChatViewModel_shareDeliveredOnlyToDestinationAfterLoading() throws {
        shares.hasPendingShare = true
        shares.item = .init(text: "Shared", url: "https://example.test", attachments: [], createdAt: Date())
        sut.send(.shareItemReceived)
        let target = try XCTUnwrap(sut.pendingConversation)
        sut.send(.pendingConversationConsumed)
        let folder = UUID()
        let other = sut.makeChatViewModel(for: Conversation(modelId: ""), initialFolderID: folder, skills: .init())
        XCTAssertEqual(other.initialFolderID, folder)
        XCTAssertNil(other.consumeChatInputUseCase)

        let chat = sut.makeChatViewModel(for: target, initialFolderID: folder, skills: SkillCatalog())
        XCTAssertNil(chat.initialFolderID)
        XCTAssertNotNil(shares.item)
        chat.publishInitialState(models: [], localOnly: true)

        XCTAssertEqual(chat.composerText, "Shared")
        XCTAssertNil(chat.streamTask)
        XCTAssertNil(shares.item)
    }

    func test_send_shareReplacedBeforeLoading_clearsOnlySupersededFiles() throws {
        shares.item = .init(text: "First", url: nil, attachments: [
            .init(fileName: "old.pdf", mimeType: "application/pdf", relativePath: "old")
        ], createdAt: Date(timeIntervalSince1970: 1))
        shares.data = ["old": Data([1])]
        shares.hasPendingShare = true
        sut.send(.shareItemReceived)
        let first = try XCTUnwrap(sut.pendingConversation)

        shares.item = .init(text: "Second", url: nil, attachments: [
            .init(fileName: "new.pdf", mimeType: "application/pdf", relativePath: "new")
        ], createdAt: Date(timeIntervalSince1970: 2))
        shares.data["new"] = Data([2])
        shares.hasPendingShare = true
        sut.send(.shareItemReceived)

        XCTAssertNotEqual(first.id, sut.pendingConversation?.id)
        XCTAssertEqual(shares.data, ["new": Data([2])])
        XCTAssertEqual(shares.item?.text, "Second")
    }

    func test_consume_shareCopiesFilesBeforeClearingInboxAndFallsBackToURL() throws {
        let chatID = UUID()
        let useCase = ReceiveShareUseCase(manager: shares)
        shares.hasPendingShare = true
        shares.item = ShareExtensionItem(text: nil, url: "https://example.test", attachments: [
            .init(fileName: "photo.png", mimeType: "image/png", relativePath: "photo"),
            .init(fileName: "document.pdf", mimeType: "application/pdf", relativePath: "document")
        ], createdAt: Date())
        shares.data = ["photo": Data([1]), "document": Data([2])]
        useCase.receive(for: chatID)
        XCTAssertNil(useCase.consume(for: UUID()))

        let input = try XCTUnwrap(useCase.consume(for: chatID))

        XCTAssertEqual(input.text, "https://example.test")
        XCTAssertEqual(input.attachments.map(\.data), [Data([1]), Data([2])])
        XCTAssertEqual(input.attachments.map(\.type), [.image, .pdf])
        XCTAssertTrue(shares.data.isEmpty)
        XCTAssertNil(useCase.consume(for: chatID))
    }
}

@MainActor
@Observable
private final class TestShortcuts: ShortcutManagerProtocol {
    var pendingAction: ShortcutAction?
}

@MainActor
@Observable
private final class TestURLSchemes: URLSchemeManagerProtocol {
    var pendingAction: URLSchemeAction?
    var pendingResolvedConversation: Conversation?
}

@MainActor
@Observable
private final class TestShares: ShareManagerProtocol {
    var hasPendingShare = false
    var item: ShareExtensionItem?
    var data: [String: Data] = [:]

    func load() throws -> ShareExtensionItem? { item }

    func loadAttachmentData(_ attachment: ShareExtensionItem.Attachment) -> Data? { data[attachment.relativePath] }

    func release(_ item: ShareExtensionItem) {}

    func clear(_ item: ShareExtensionItem) {
        if self.item == item { self.item = nil }
        for attachment in item.attachments { data.removeValue(forKey: attachment.relativePath) }
    }
}
