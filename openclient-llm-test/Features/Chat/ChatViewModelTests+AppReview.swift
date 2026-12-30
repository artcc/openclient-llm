//
//  ChatViewModelTests+AppReview.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension ChatViewModelTests {
    func test_send_savedReply_allowsReviewOnlyAfterReturningToHistory() async throws {
        let reviews = try makeReviewUseCase()
        let home = HomeViewModel(manageAppReviewUseCase: reviews)
        let id = try prepareChat(reviews)
        mockStreamMessage.chunks = [.token("Answer")]

        sut.send(.sendTapped)
        await sut.streamTask?.value
        sut.send(.viewDisappeared)
        XCTAssertNil(home.pendingReviewRequestID)
        home.send(.conversationSelectionChanged(previous: id, current: nil, showingHistory: true))
        let requestID = try XCTUnwrap(home.pendingReviewRequestID)
        var requests = 0
        await home.requestReviewIfNeeded(requestID) { requests += 1 }
        XCTAssertEqual(requests, 1)
        XCTAssertNil(home.pendingReviewRequestID)
    }

    func test_send_failedFollowUpWithPartialText_invalidatesEarlierSuccess() async throws {
        let reviews = try makeReviewUseCase()
        let id = try prepareChat(reviews)
        mockStreamMessage.chunks = [.token("Answer")]
        sut.send(.sendTapped)
        await sut.streamTask?.value

        mockStreamMessage.error = APIError.serverUnreachable
        sut.send(.inputChanged("Next"))
        sut.send(.sendTapped)
        await sut.streamTask?.value
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)
        XCTAssertNil(reviews.pendingRequestID)
    }

    func test_send_cancelledRegeneration_invalidatesEarlierSuccess() async throws {
        let reviews = try makeReviewUseCase()
        let id = try prepareChat(reviews)
        mockStreamMessage.chunks = [.token("Answer")]
        sut.send(.sendTapped)
        await sut.streamTask?.value

        sut.send(.regenerateLastResponse)
        let task = try XCTUnwrap(sut.streamTask)
        sut.send(.stopStreamingTapped)
        await task.value
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)
        XCTAssertNil(reviews.pendingRequestID)
    }

    func test_send_emptyOrUnsavedReply_doesNotCountTowardsReview() async throws {
        let reviews = try makeReviewUseCase()
        let id = try prepareChat(reviews)
        mockStreamMessage.chunks = []
        sut.send(.sendTapped)
        await sut.streamTask?.value
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)
        XCTAssertNil(reviews.pendingRequestID)

        mockSaveConversation.error = APIError.invalidResponse
        mockStreamMessage.chunks = [.token("Unsaved")]
        sut.send(.inputChanged("Next"))
        sut.send(.sendTapped)
        await sut.streamTask?.value
        _ = await sut.persistenceTask?.value
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)
        XCTAssertNil(reviews.pendingRequestID)
    }

    func test_send_leaveDuringFinalSave_countsReplyWithoutRestoringVisit() async throws {
        let manager = try makeReviewManager()
        let reviews = ManageAppReviewUseCase(manager: manager, version: "1.0")
        let id = try prepareChat(reviews)
        let gate = TestAsyncGate()
        let saving = expectation(description: "Saving completed response")
        mockStreamMessage.chunks = [.token("Answer")]
        mockSaveConversation.asyncExecuteHandler = { conversation, _, _ in
            saving.fulfill()
            await gate.wait()
            return conversation
        }
        sut.send(.sendTapped)
        let task = try XCTUnwrap(sut.streamTask)
        await fulfillment(of: [saving], timeout: 2)

        sut.send(.viewDisappeared)
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)
        await gate.open()
        await task.value

        XCTAssertEqual(manager.responseCount, 10)
        XCTAssertNil(reviews.pendingRequestID)
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)
        XCTAssertNil(reviews.pendingRequestID)
    }

    func test_send_successfulSaveRetry_countsReplyExactlyOnce() async throws {
        let manager = try makeReviewManager()
        let reviews = ManageAppReviewUseCase(manager: manager, version: "1.0")
        let id = try prepareChat(reviews)
        mockStreamMessage.chunks = [.token("Answer")]
        mockSaveConversation.failureAtCall = 1

        sut.send(.sendTapped)
        await sut.streamTask?.value
        _ = await sut.persistenceTask?.value
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)

        XCTAssertEqual(mockSaveConversation.executeCallCount, 2)
        XCTAssertEqual(manager.responseCount, 10)
        XCTAssertNotNil(reviews.pendingRequestID)
    }

    func test_send_bothSavesFail_laterFavouriteCountsReplyOnceAndAllowsReview() async throws {
        // Given
        let manager = try makeReviewManager()
        let reviews = ManageAppReviewUseCase(manager: manager, version: "1.0")
        let id = try prepareChat(reviews)
        mockStreamMessage.chunks = [.token("Answer")]
        mockSaveConversation.error = APIError.invalidResponse
        sut.send(.sendTapped)
        await sut.streamTask?.value
        _ = await sut.persistenceTask?.value
        XCTAssertEqual(mockSaveConversation.executeCallCount, 2)
        XCTAssertEqual(manager.responseCount, 9)
        guard case .loaded(let current) = sut.state else { return XCTFail("Expected loaded chat") }
        let reply = try XCTUnwrap(current.messages.last)

        // When
        mockSaveConversation.error = nil
        sut.send(.toggleFavourite(reply.id))
        _ = await sut.persistenceTask?.value
        XCTAssertEqual(mockSaveConversation.savedConversations.last?.messages.last?.isFavourite, true)
        XCTAssertEqual(manager.responseCount, 10)
        sut.send(.toggleFavourite(reply.id))
        _ = await sut.persistenceTask?.value

        // Then
        XCTAssertEqual(mockSaveConversation.savedConversations.count, 2)
        XCTAssertEqual(manager.responseCount, 10)
        XCTAssertNil(reviews.pendingRequestID)
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)
        XCTAssertNotNil(reviews.pendingRequestID)
    }

    func test_send_favouriteOnReloadedCheckpoint_doesNotCountUnsavedFinalReply() async throws {
        // Given
        let manager = try makeReviewManager()
        let reviews = ManageAppReviewUseCase(manager: manager, version: "1.0")
        let id = try prepareChat(reviews)
        mockSaveConversation.asyncExecuteHandler = { submitted, _, call in
            if call == 2 || call == 3 { throw APIError.invalidResponse }
            return submitted
        }
        mockStreamMessage.chunks = [.token("cial completo")]
        sut.send(.sendTapped)
        let replyID = try XCTUnwrap(sut.activeAssistantMessageId)
        // Queue the checkpoint before yielding to the stream that completes the reply.
        sut.enqueueStreamingTextUpdate(.token("Par"), assistantMessageId: replyID)
        sut.scheduleConversationPersistence()
        await sut.streamTask?.value
        _ = await sut.persistenceTask?.value
        XCTAssertEqual(mockSaveConversation.executeCallCount, 3)
        let checkpoint = try XCTUnwrap(mockSaveConversation.savedConversations.first)
        XCTAssertEqual(checkpoint.messages.last?.content, "Par")
        guard case .loaded(let final) = sut.state else { return XCTFail("Expected completed chat") }
        XCTAssertEqual(final.messages.last?.content, "Parcial completo")

        // When
        sut.send(.conversationLoaded(checkpoint))
        sut.send(.toggleFavourite(replyID))
        _ = await sut.persistenceTask?.value
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)

        // Then
        let saved = try XCTUnwrap(mockSaveConversation.savedConversations.last?.messages.last)
        XCTAssertTrue(saved.isFavourite)
        XCTAssertEqual(saved.content, "Par")
        XCTAssertEqual(manager.responseCount, 9)
        XCTAssertNil(reviews.pendingRequestID)
    }

    func test_send_savedReplyWithDifferentImage_doesNotCountGeneratedImage() async throws {
        let manager = try makeReviewManager()
        let reviews = ManageAppReviewUseCase(manager: manager, version: "1.0")
        let id = try prepareChat(reviews, model: LLMModel(id: "image", mode: .imageGeneration))
        mockGenerateImage.result = .success(GeneratedImage(data: Data([1]), mimeType: "image/png", revisedPrompt: nil))
        let otherImage = ChatMessage.Attachment(
            type: .image, fileName: "other.png", mimeType: "image/png", fileRelativePath: "other.png"
        )
        mockSaveConversation.executeHandler = { submitted, _ in
            var saved = submitted
            guard let index = saved.messages.lastIndex(where: { $0.role == .assistant }) else { return saved }
            saved.messages[index].attachments = [otherImage]
            return saved
        }

        sut.send(.sendTapped)
        await sut.streamTask?.value
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)

        let generated = try XCTUnwrap(mockSaveConversation.savedConversations.last?.messages.last?.attachments.first)
        XCTAssertNotEqual(generated.id, otherImage.id)
        XCTAssertEqual(manager.responseCount, 9)
        XCTAssertNil(reviews.pendingRequestID)
    }

    func test_send_failedFollowUpSavesEarlierReply_countsWithoutRestoringEligibility() async throws {
        // Given
        let manager = try makeReviewManager()
        let reviews = ManageAppReviewUseCase(manager: manager, version: "1.0")
        let id = try prepareChat(reviews)
        mockStreamMessage.chunks = [.token("Answer")]
        mockSaveConversation.error = APIError.invalidResponse
        sut.send(.sendTapped)
        await sut.streamTask?.value
        _ = await sut.persistenceTask?.value
        XCTAssertEqual(manager.responseCount, 9)

        // When
        mockSaveConversation.error = nil
        mockStreamMessage.chunks = [.token("Partial")]
        mockStreamMessage.error = APIError.serverUnreachable
        sut.send(.inputChanged("Next"))
        sut.send(.sendTapped)
        await sut.streamTask?.value
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)

        // Then
        XCTAssertEqual(manager.responseCount, 10)
        XCTAssertNil(reviews.pendingRequestID)
    }

    func test_send_mergedHistoryWithLaterRemoteTurn_countsOnlyLocalReply() async throws {
        let manager = try makeReviewManager()
        let reviews = ManageAppReviewUseCase(manager: manager, version: "1.0")
        let id = try prepareChat(reviews)
        mockStreamMessage.chunks = [.token("Local reply")]
        mockSaveConversation.executeHandler = { conversation, _ in
            var merged = conversation
            merged.messages.append(ChatMessage(role: .user, content: "Remote question"))
            merged.messages.append(ChatMessage(role: .assistant, content: "Remote reply"))
            return merged
        }

        sut.send(.sendTapped)
        await sut.streamTask?.value
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)

        XCTAssertEqual(manager.responseCount, 10)
        XCTAssertNotNil(reviews.pendingRequestID)
    }

    func test_send_privateChat_neverMakesReviewEligible() async throws {
        let reviews = try makeReviewUseCase()
        let id = try prepareChat(reviews, isPrivate: true)
        mockStreamMessage.chunks = [.token("Private")]
        sut.send(.sendTapped)
        await sut.streamTask?.value
        XCTAssertEqual(mockStreamMessage.receivedMessages.count, 1)
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)
        XCTAssertNil(reviews.pendingRequestID)
    }

    func test_send_emptyRegenerationWithRetainedImage_doesNotCountAsNewReply() async throws {
        let reviews = try makeReviewUseCase()
        let id = try prepareChat(reviews)
        let image = ChatMessage.Attachment(
            type: .image, fileName: "retained.png", mimeType: "image/png", fileRelativePath: ""
        )
        var prompt = ChatMessage(role: .user, content: "Generate an image")
        prompt.imageGenerationAttempted = true
        let reply = ChatMessage(role: .assistant, content: "Original", attachments: [image])
        sut.send(.conversationLoaded(Conversation(id: id, modelId: "chat", messages: [prompt, reply])))

        sut.send(.regenerateLastResponse)
        let task = try XCTUnwrap(sut.streamTask)
        await task.value

        XCTAssertEqual(mockSaveConversation.savedConversations.last?.messages.last?.attachments, [image])
        reviews.selectionChanged(from: id, to: nil, showingHistory: true)
        XCTAssertNil(reviews.pendingRequestID)
    }

    func test_send_agentAndImageReplies_eachQualifyForReview() async throws {
        let agent = MockAgentStreamUseCase()
        agent.events = [.token("Answer"), .completed]
        mockGenerateImage.result = .success(GeneratedImage(data: Data([1]), mimeType: "image/png", revisedPrompt: nil))
        for model in [LLMModel(id: "agent", capabilities: [.functionCalling]),
                      LLMModel(id: "image", mode: .imageGeneration)] {
            let reviews = try makeReviewUseCase()
            let id = try prepareChat(reviews, model: model, agent: agent)
            sut.send(.sendTapped)
            await sut.streamTask?.value
            reviews.selectionChanged(from: id, to: nil, showingHistory: true)
            XCTAssertNotNil(reviews.pendingRequestID, model.id)
        }
    }

    private func makeReviewUseCase() throws -> ManageAppReviewUseCase {
        ManageAppReviewUseCase(manager: try makeReviewManager(), version: "1.0", sleep: { _ in })
    }

    private func makeReviewManager() throws -> AppReviewManager {
        let suite = "ChatViewModelTests.appReview.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        var date = Date(timeIntervalSince1970: 1_800_000_000)
        let manager = AppReviewManager(defaults: defaults, session: LaunchAnnouncementSession(), timeZone: .gmt)
        // One more saved response is needed; never call StoreKit from these tests.
        for _ in 0..<3 {
            date.addTimeInterval(86_400)
            for _ in 0..<3 { manager.recordResponse(at: date) }
        }
        return manager
    }

    private func prepareChat(
        _ reviews: ManageAppReviewUseCase,
        isPrivate: Bool = false,
        model: LLMModel = LLMModel(id: "chat"),
        agent: MockAgentStreamUseCase? = nil
    ) throws -> UUID {
        let loaded = ChatViewModel.LoadedState(inputText: "Question", selectedModel: model, availableModels: [model])
        sut = ChatViewModel(
            isPrivateChat: isPrivate, manageAppReviewUseCase: reviews, manageChatDraftsUseCase: try makeDraftsUseCase(),
            state: .loaded(loaded), fetchModelsUseCase: mockFetchModels,
            streamMessageUseCase: mockStreamMessage, generateImageUseCase: mockGenerateImage, agentStreamUseCase: agent,
            saveConversationUseCase: mockSaveConversation, getChatPreferencesUseCase: mockGetChatPreferences,
            fetchMCPToolsUseCase: mockFetchMCPTools,
            preferences: .make(settings: MockSettingsManager(), attachments: mockAttachmentRepository),
            getUserProfileContextUseCase: mockGetUserProfileContext, getMemoryContextUseCase: mockGetMemoryContext,
            streamingBackgroundUseCase: mockStreamingBackground,
            notifyStreamingCompletedUseCase: mockNotifyStreamingCompleted
        )
        reviews.selectionChanged(from: nil, to: loaded.chatID, showingHistory: false)
        return loaded.chatID
    }
}
