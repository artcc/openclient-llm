//
//  ChatViewModelDraftTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation
import XCTest
@testable import openclient_llm

@MainActor
final class ChatViewModelDraftTests: XCTestCase {
    private var store: ChatDraftStore!

    override func setUp() async throws {
        try await super.setUp()
        store = try makeTemporaryChatDraftStore()
    }

    func test_editComposerText_afterTypingStops_savesLatestEditWithoutLeavingTheChat() async throws {
        let conversation = existingChat()
        let sut = await openChat(conversation)
        sut.editComposerText("First")
        sut.editComposerText("First and second")

        await sut.draftSaveTask?.value

        XCTAssertEqual(try store.record(for: conversation.id)?.text, "First and second")
        XCTAssertEqual(sut.composerText, "First and second")
    }

    func test_flushDraft_backgroundBeforeDebounce_restoresExactTextOnReopen() async throws {
        let conversation = existingChat()
        let sut = await openChat(conversation)
        let text = "  Unsent\nsecond line  "
        sut.editComposerText(text)

        sut.flushDraft()

        XCTAssertEqual(sut.composerText, text)
        XCTAssertEqual(try store.record(for: conversation.id)?.text, text)
        let reopened = await openChat(conversation)
        XCTAssertEqual(reopened.composerText, text)
    }

    func test_flushDraft_remoteDeletionBeforeFirstSave_doesNotResurrectPendingComposerText() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let conversation = existingChat()
        try harness.deviceA.writeConversation(conversation)
        let upload = await harness.deviceA.conversations.synchronize()
        let download = await harness.deviceB.conversations.synchronize()
        XCTAssertEqual(upload, .synchronized)
        XCTAssertEqual(download, .synchronized)
        store = ChatDraftStore(baseDirectory: harness.deviceB.documentsURL, notificationCenter: NotificationCenter())
        let chats = try await harness.deviceB.conversations.loadLocal()
        let sut = await openChat(try XCTUnwrap(chats.first))
        sut.editComposerText("Only in memory")
        sut.draftSaveTask?.cancel()
        XCTAssertNil(try store.record(for: conversation.id))

        // When
        try await harness.deviceA.cloudDataManagement.deleteConversation(id: conversation.id)
        let deletion = await harness.deviceB.conversations.synchronize()
        XCTAssertEqual(deletion, .synchronized)
        sut.flushDraft()

        // Then
        XCTAssertNil(try store.record(for: conversation.id))
        let repeatSync = await harness.deviceB.conversations.synchronize()
        XCTAssertEqual(repeatSync, .synchronized)
        XCTAssertNil(try harness.deviceB.cloud.loadConversationSyncSnapshot().drafts[conversation.id])
    }

    func test_conversationLoaded_withPendingEdit_keepsEachChatsOwnText() async throws {
        let first = existingChat()
        let second = existingChat()
        try store.save(text: "Second draft", for: second.id)
        let sut = await openChat(first)
        sut.editComposerText("First draft")

        sut.send(.conversationLoaded(second))
        sut.editComposerText("Late edit for the first chat", for: first.id)

        XCTAssertEqual(sut.composerText, "Second draft")
        XCTAssertEqual(try store.record(for: first.id)?.text, "First draft")
        sut.editComposerText("Edited second")
        sut.send(.conversationLoaded(first))
        XCTAssertEqual(sut.composerText, "First draft")
        XCTAssertEqual(try store.record(for: second.id)?.text, "Edited second")
    }

    func test_sendTapped_beforeDebounce_sendsLatestTextAndClearsSavedDraft() async throws {
        let conversation = existingChat()
        try store.save(text: "Hello", for: conversation.id)
        let sut = await openChat(conversation)
        sut.editComposerText("Hello!")

        sut.send(.sendTapped)

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded chat") }
        XCTAssertEqual(state.messages.last(where: { $0.role == .user })?.content, "Hello!")
        XCTAssertEqual(sut.composerText, "")
        XCTAssertEqual(try store.record(for: conversation.id)?.text, "")
        await sut.streamTask?.value
        sut.flushDraft()
        XCTAssertEqual(try store.record(for: conversation.id)?.text, "")
    }

    func test_sendTapped_withoutModelBeforeDebounce_preservesLatestText() async throws {
        let conversation = existingChat()
        try store.save(text: "Hello", for: conversation.id)
        let sut = await openChat(conversation, models: [])
        sut.editComposerText("Hello!")

        sut.send(.sendTapped)

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded chat") }
        XCTAssertEqual(state.messages, conversation.messages)
        XCTAssertEqual(sut.composerText, "Hello!")
        sut.flushDraft()
        XCTAssertEqual(try store.record(for: conversation.id)?.text, "Hello!")
    }

    func test_viewDisappeared_afterManualClear_persistsClearWithoutSending() async throws {
        let conversation = existingChat()
        try store.save(text: "Discard me", for: conversation.id)
        let previous = try XCTUnwrap(store.record(for: conversation.id))
        let sut = await openChat(conversation)
        XCTAssertEqual(sut.composerText, previous.text)

        sut.editComposerText("")
        sut.send(.viewDisappeared)

        let cleared = try XCTUnwrap(store.record(for: conversation.id))
        XCTAssertEqual(cleared.text, "")
        XCTAssertGreaterThan(cleared.updatedAt, previous.updatedAt)
        let reopened = await openChat(conversation)
        XCTAssertEqual(reopened.composerText, "")
    }

    func test_flushDraft_inPrivateChat_neitherRestoresNorReplacesStoredText() async throws {
        let conversation = existingChat()
        try store.save(text: "Regular draft", for: conversation.id)
        let previous = try store.snapshot()
        let sut = await openChat(conversation, isPrivate: true)
        XCTAssertEqual(sut.composerText, "")

        sut.editComposerText("Private draft")
        sut.flushDraft()

        XCTAssertEqual(sut.composerText, "Private draft")
        XCTAssertEqual(try store.snapshot(), previous)
    }

    func test_flushDraft_inNewChatWithoutConversation_keepsTextInMemoryOnly() async throws {
        let sut = await openChat(nil)
        sut.editComposerText("New draft")

        sut.flushDraft()

        XCTAssertEqual(sut.composerText, "New draft")
        XCTAssertTrue(try store.snapshot().isEmpty)
    }

    func test_flushDraft_inNewChatOpenedFromHistory_doesNotPersistDraftForProvisionalID() async throws {
        let provisional = Conversation(modelId: "chat")
        let sut = await openChat(provisional)
        sut.editComposerText("Before first send")

        sut.flushDraft()

        XCTAssertEqual(sut.composerText, "Before first send")
        XCTAssertTrue(try store.snapshot().isEmpty)
    }

    func test_changes_anotherWindowSavesDraft_identifiesChangedChat() async throws {
        let conversation = existingChat()
        let sut = await openChat(conversation)
        let changes = sut.manageChatDraftsUseCase.changes()
        let received = expectation(description: "Draft change")
        let observer = Task {
            for await id in changes {
                XCTAssertEqual(id, conversation.id)
                received.fulfill()
                return
            }
        }
        defer { observer.cancel() }

        try store.save(text: "Other window", for: conversation.id)

        await fulfillment(of: [received], timeout: 2)
    }

    func test_refreshDraft_afterDownload_updatesComposerUnlessLocalEditIsPending() async throws {
        let conversation = existingChat()
        let sut = await openChat(conversation)
        let first = ChatDraftRecord(conversationId: conversation.id, text: "Downloaded", updatedAt: Date())
        XCTAssertTrue(try store.replace([conversation.id: first], ifUnchangedFrom: [:]))

        sut.refreshDraft(for: UUID())
        XCTAssertEqual(sut.composerText, "")
        sut.refreshDraft(for: conversation.id)
        XCTAssertEqual(sut.composerText, "Downloaded")
        sut.editComposerText("Pending local edit")
        let second = ChatDraftRecord(
            conversationId: conversation.id, text: "New download", updatedAt: first.updatedAt.addingTimeInterval(1)
        )
        let previous = try store.snapshot()
        XCTAssertTrue(try store.replace([conversation.id: second], ifUnchangedFrom: previous))
        sut.refreshDraft(for: conversation.id)

        XCTAssertEqual(sut.composerText, "Pending local edit")
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded chat") }
        XCTAssertNotEqual(state.inputText, "New download")
        sut.flushDraft()
        XCTAssertEqual(try store.record(for: conversation.id)?.text, "Pending local edit")
    }

    // MARK: - Helpers

    private func existingChat() -> Conversation {
        Conversation(modelId: "chat", messages: [ChatMessage(role: .user, content: "Previous message")])
    }

    private func openChat(
        _ conversation: Conversation?,
        isPrivate: Bool = false,
        models: [LLMModel] = [LLMModel(id: "chat")]
    ) async -> ChatViewModel {
        let fetchModels = MockFetchModelsUseCase()
        fetchModels.result = .success(models)
        let sut = ChatViewModel(
            conversation: conversation,
            isPrivateChat: isPrivate,
            manageChatDraftsUseCase: ManageChatDraftsUseCase(store: store),
            fetchModelsUseCase: fetchModels,
            streamMessageUseCase: MockStreamMessageUseCase(),
            saveConversationUseCase: MockSaveConversationUseCase(),
            getChatPreferencesUseCase: MockGetChatPreferencesUseCase(),
            fetchMCPToolsUseCase: MockFetchMCPToolsUseCase(),
            preferences: .make(settings: MockSettingsManager(), attachments: MockAttachmentRepository()),
            resolveAudioModelIdsUseCase: MockResolveAudioModelIdsUseCase(),
            getUserProfileContextUseCase: MockGetUserProfileContextUseCase(),
            getMemoryContextUseCase: MockGetMemoryContextUseCase(),
            manageMemoryUseCase: ManageMemoryUseCase(manager: MockMemoryManager()),
            getConversationStartersUseCase: MockGetConversationStartersUseCase(),
            recordAudioUseCase: MockRecordAudioUseCase(),
            triggerHapticFeedbackUseCase: MockTriggerHapticFeedbackUseCase(),
            streamingBackgroundUseCase: MockStreamingBackgroundUseCase(),
            notifyStreamingCompletedUseCase: MockNotifyStreamingCompletedUseCase()
        )
        sut.send(.viewAppeared)
        let loaded = expectation(description: "Initial chat state loaded")
        withObservationTracking {
            _ = sut.state
        } onChange: {
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: 2)
        return sut
    }
}

extension XCTestCase {
    @MainActor
    func makeDraftsUseCase() throws -> ManageChatDraftsUseCase {
        ManageChatDraftsUseCase(store: try makeTemporaryChatDraftStore())
    }

    func makeTemporaryChatDraftStore() throws -> ChatDraftStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return ChatDraftStore(baseDirectory: directory, notificationCenter: NotificationCenter())
    }
}
