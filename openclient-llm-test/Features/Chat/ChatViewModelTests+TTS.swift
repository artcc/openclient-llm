//
//  ChatViewModelTests+TTS.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

// MARK: - Text-to-speech

@MainActor
extension ChatViewModelTests {
    func test_speakMessage_serverChangedBeforeDispatch_doesNotSendText() async {
        let message = ChatMessage(role: .assistant, content: "Read this aloud")
        let synthesis = configureSpeech(messages: [message], settings: chatSettings)
        sut.send(.speakMessageTapped(message))
        chatSettings.setAPIKey("replacement")
        await sut.speechTask?.value
        XCTAssertTrue(synthesis.texts.isEmpty)
        assertSpeechIdle()
    }

    func test_send_playerConfirmsStart_transitionsFromPreparingToPlayingUntilFinished() async {
        let message = ChatMessage(role: .assistant, content: "Read this aloud")
        let synthesize = configureSpeech(messages: [message])
        let data = Data([4, 2])
        synthesize.executeHandler = { _ in data }
        mockGetChatPreferences.ttsVoice = "nova"
        let ready = SpeechGate("Player received synthesized audio")
        let playing = SpeechGate("Player confirmed start")
        mockPlayAudio.playHandler = { _, onStarted in
            await ready.wait()
            onStarted()
            await playing.wait()
        }

        sut.send(.speakMessageTapped(message))
        let task = sut.speechTask
        await fulfillment(of: [ready.entered], timeout: 2)

        XCTAssertEqual(try audioState().speechPlayback, .preparing(message.id))
        XCTAssertTrue(try audioState().isSpeaking)
        XCTAssertEqual(try audioState().speakingMessageId, message.id)
        XCTAssertEqual(synthesize.texts, [message.content])
        XCTAssertEqual(synthesize.lastVoice, "nova")
        XCTAssertEqual(synthesize.lastModel, "tts-1")
        XCTAssertEqual(mockPlayAudio.lastData, data)
        XCTAssertEqual(mockPlayAudio.playedMessageIds, [message.id])

        await ready.open()
        await fulfillment(of: [playing.entered], timeout: 2)
        XCTAssertEqual(try audioState().speechPlayback, .playing(message.id))

        await playing.open()
        await awaitSpeechCompletion(task)
        assertSpeechIdle()
        XCTAssertNil(try audioState().errorMessage)
    }

    func test_send_newerSpeechStartsFirst_lateSynthesisCannotPlayOrClearNewerSpeech() async {
        let first = ChatMessage(role: .assistant, content: "First")
        let second = ChatMessage(role: .assistant, content: "Second")
        let synthesize = configureSpeech(messages: [first, second])
        let firstPending = SpeechGate("First synthesis pending")
        synthesize.executeHandler = { text in
            if text == first.content { await firstPending.wait() }
            return Data(text.utf8)
        }
        let secondPlaying = SpeechGate("Second message playing")
        mockPlayAudio.playHandler = { id, onStarted in
            onStarted()
            if id == second.id { await secondPlaying.wait() }
        }

        sut.send(.speakMessageTapped(first))
        let firstTask = sut.speechTask
        await fulfillment(of: [firstPending.entered], timeout: 2)
        sut.send(.speakMessageTapped(second))
        let secondTask = sut.speechTask
        await fulfillment(of: [secondPlaying.entered], timeout: 2)
        await firstPending.open()
        await awaitSpeechCompletion(firstTask)

        XCTAssertEqual(mockPlayAudio.playedMessageIds, [second.id])
        XCTAssertEqual(mockPlayAudio.lastData, Data(second.content.utf8))
        XCTAssertEqual(try audioState().speechPlayback, .playing(second.id))
        XCTAssertNil(try audioState().errorMessage)
        await secondPlaying.open()
        await awaitSpeechCompletion(secondTask)
        assertSpeechIdle()
    }

    func test_send_stopDuringSynthesis_discardsLateAudio() async {
        let id = UUID()
        await assertPendingSpeechDiscarded(messageID: id, by: .stopSpeakingTapped(id), result: .success(Data([1])))
    }

    func test_send_leaveDuringSynthesis_discardsLateAudioAndErrors() async {
        await assertPendingSpeechDiscarded(by: .viewDisappeared, result: .success(Data([1])))
        await assertPendingSpeechDiscarded(by: .viewDisappeared, result: .failure(APIError.serverUnreachable))
    }

    func test_send_changeConversationDuringSynthesis_discardsLateAudioAndErrors() async {
        let next = ChatViewModel.Event.conversationLoaded(Conversation(modelId: "chat"))
        await assertPendingSpeechDiscarded(by: next, result: .success(Data([1])))
        await assertPendingSpeechDiscarded(by: next, result: .failure(APIError.serverUnreachable))
    }

    func test_send_regenerateSpokenAnswer_discardsLateSynthesis() async {
        await assertPendingSpeechDiscarded(by: .regenerateLastResponse, result: .success(Data([1])))
        await sut.streamTask?.value
        XCTAssertEqual(try audioState().messages.last?.content, "New answer")
    }

    func test_send_stopDuringPlayback_stopsPlayerImmediatelyAndIgnoresLateCallbacks() async {
        let id = UUID()
        await assertPlaybackStopped(messageID: id, by: .stopSpeakingTapped(id))
    }

    func test_send_staleStopFromPreviousRow_keepsCurrentRowPlaying() async {
        let first = ChatMessage(role: .assistant, content: "First answer")
        let second = ChatMessage(role: .assistant, content: "Second answer")
        configureSpeech(messages: [first, second])
        let firstPlaying = holdPlayback(of: first)
        sut.send(.speakMessageTapped(first))
        let firstTask = sut.speechTask
        await fulfillment(of: [firstPlaying.entered], timeout: 2)

        let secondPlaying = holdPlayback(of: second)
        sut.send(.speakMessageTapped(second))
        let secondTask = sut.speechTask
        await fulfillment(of: [secondPlaying.entered], timeout: 2)
        let stopsBeforeStaleTap = mockPlayAudio.stopCount

        sut.send(.stopSpeakingTapped(first.id))
        await firstPlaying.open()
        await awaitSpeechCompletion(firstTask)

        XCTAssertEqual(mockPlayAudio.stopCount, stopsBeforeStaleTap)
        XCTAssertEqual(try audioState().speechPlayback, .playing(second.id))
        XCTAssertEqual(secondTask?.isCancelled, false)
        await secondPlaying.open()
        await awaitSpeechCompletion(secondTask)
        assertSpeechIdle()
    }

    func test_send_leaveOrChangeConversationDuringPlayback_stopsPlayerAndIgnoresLateCallbacks() async {
        await assertPlaybackStopped(by: .viewDisappeared)
        await assertPlaybackStopped(by: .conversationLoaded(Conversation(modelId: "chat")))
    }

    func test_send_synthesisFails_reportsErrorWithoutStartingPlayer() async {
        let message = ChatMessage(role: .assistant, content: "Unavailable")
        let synthesize = configureSpeech(messages: [message])
        synthesize.executeHandler = { _ in throw APIError.serverUnreachable }

        sut.send(.speakMessageTapped(message))
        await awaitSpeechCompletion(sut.speechTask)

        assertSpeechIdle()
        XCTAssertTrue(mockPlayAudio.playedMessageIds.isEmpty)
        XCTAssertEqual(try audioState().errorMessage, APIError.serverUnreachable.localizedDescription)
    }

    func test_send_invalidAudioRejectedBeforePlayback_reportsErrorAndReturnsToIdle() async {
        let message = ChatMessage(role: .assistant, content: "Corrupt audio")
        configureSpeech(messages: [message])
        mockPlayAudio.playHandler = { _, _ in throw AudioPlaybackError.invalidAudio }

        sut.send(.speakMessageTapped(message))
        await awaitSpeechCompletion(sut.speechTask)

        assertSpeechIdle()
        XCTAssertEqual(mockPlayAudio.playedMessageIds, [message.id])
        XCTAssertEqual(try audioState().errorMessage, AudioPlaybackError.invalidAudio.localizedDescription)
    }

    func test_send_playbackFailureOrInterruptionAfterStart_reportsCauseAndReturnsToIdle() async {
        for error in [AudioPlaybackError.playbackFailed, .interrupted] {
            let message = ChatMessage(role: .assistant, content: "Playback failed")
            configureSpeech(messages: [message])
            mockPlayAudio.playHandler = { _, onStarted in
                onStarted()
                throw error
            }

            sut.send(.speakMessageTapped(message))
            await awaitSpeechCompletion(sut.speechTask)

            assertSpeechIdle()
            XCTAssertEqual(try audioState().errorMessage, error.localizedDescription)
        }
    }

    func test_send_playbackCancelledExternally_returnsToIdleWithoutError() async {
        let message = ChatMessage(role: .assistant, content: "Interrupted")
        configureSpeech(messages: [message])
        mockPlayAudio.playHandler = { _, onStarted in
            onStarted()
            throw CancellationError()
        }

        sut.send(.speakMessageTapped(message))
        await awaitSpeechCompletion(sut.speechTask)

        assertSpeechIdle()
        XCTAssertNil(try audioState().errorMessage)
    }

    func test_send_emptyOrMissingMessage_doesNotPrepareSpeech() async {
        let empty = ChatMessage(role: .assistant, content: "")
        let missing = ChatMessage(role: .assistant, content: "No longer in the conversation")
        let synthesize = configureSpeech(messages: [empty])

        for message in [empty, missing] {
            sut.send(.speakMessageTapped(message))
            if let task = sut.speechTask { await awaitSpeechCompletion(task) }
            assertSpeechIdle()
        }

        XCTAssertTrue(synthesize.texts.isEmpty)
        XCTAssertTrue(mockPlayAudio.playedMessageIds.isEmpty)
    }

    func test_send_streamingAssistantIsNotLast_onlyActiveAssistantIsExcludedFromSpeech() async throws {
        let streaming = ChatMessage(role: .assistant, content: "Partial response")
        let complete = ChatMessage(role: .assistant, content: "Completed response")
        let synthesize = configureSpeech(messages: [streaming, complete])
        var state = try audioState()
        state.isStreaming = true
        sut.state = .loaded(state)
        sut.activeAssistantMessageId = streaming.id

        sut.send(.speakMessageTapped(streaming))
        if let task = sut.speechTask { await awaitSpeechCompletion(task) }
        assertSpeechIdle()
        XCTAssertTrue(synthesize.texts.isEmpty)

        sut.send(.speakMessageTapped(complete))
        await awaitSpeechCompletion(sut.speechTask)
        XCTAssertEqual(synthesize.texts, [complete.content])
        XCTAssertEqual(mockPlayAudio.playedMessageIds, [complete.id])
    }

    func test_send_reloadSameChatAndRow_preservesPlaybackUntilSpokenTextChanges() async {
        let message = ChatMessage(role: .assistant, content: "Original text")
        var conversation = Conversation(modelId: "chat", messages: [message])
        configureSpeech(messages: [message])
        sut.send(.conversationLoaded(conversation))
        let playing = holdPlayback(of: message)
        sut.send(.speakMessageTapped(message))
        let task = sut.speechTask
        await fulfillment(of: [playing.entered], timeout: 2)
        let stopsBeforeReload = mockPlayAudio.stopCount

        conversation.messages[0].isFavourite.toggle()
        sut.send(.conversationLoaded(conversation))

        XCTAssertEqual(try audioState().speechPlayback, .playing(message.id))
        XCTAssertEqual(mockPlayAudio.stopCount, stopsBeforeReload)

        conversation.messages[0].content = "Revised text"
        sut.send(.conversationLoaded(conversation))

        XCTAssertGreaterThan(mockPlayAudio.stopCount, stopsBeforeReload)
        assertSpeechIdle()
        await playing.open()
        await awaitSpeechCompletion(task)
        XCTAssertEqual(mockPlayAudio.playedMessageIds, [message.id])
        XCTAssertNil(try audioState().errorMessage)
    }

    func test_send_editRemovesSpokenRow_stopsPlayback() async {
        let user = ChatMessage(role: .user, content: "Question")
        let answer = ChatMessage(role: .assistant, content: "Original answer")
        configureSpeech(messages: [user, answer])
        let playing = holdPlayback(of: answer)
        sut.send(.speakMessageTapped(answer))
        let task = sut.speechTask
        await fulfillment(of: [playing.entered], timeout: 2)
        let stopsBeforeEdit = mockPlayAudio.stopCount

        sut.send(.editMessage(id: user.id, newContent: "Changed question"))

        XCTAssertFalse(try audioState().messages.contains(where: { $0.id == answer.id }))
        XCTAssertGreaterThan(mockPlayAudio.stopCount, stopsBeforeEdit)
        assertSpeechIdle()
        await playing.open()
        await awaitSpeechCompletion(task)
        await sut.streamTask?.value
        XCTAssertNil(try audioState().errorMessage)
    }

    func test_send_newTurnPreservesSpokenRow_keepsEarlierPlayback() async {
        let earlier = ChatMessage(role: .assistant, content: "Keep reading")
        configureSpeech(messages: [earlier])
        let playing = holdPlayback(of: earlier)
        sut.send(.speakMessageTapped(earlier))
        let task = sut.speechTask
        await fulfillment(of: [playing.entered], timeout: 2)
        let stopsBeforeSend = mockPlayAudio.stopCount

        sut.send(.inputChanged("Another question"))
        sut.send(.sendTapped)
        await sut.streamTask?.value

        XCTAssertEqual(try audioState().messages.last?.content, "New answer")
        XCTAssertEqual(mockPlayAudio.stopCount, stopsBeforeSend)
        XCTAssertEqual(try audioState().speechPlayback, .playing(earlier.id))
        await playing.open()
        await awaitSpeechCompletion(task)
        assertSpeechIdle()
    }

    func test_makeLoadedState_resolvedSpeechModel_populatesTTSSelection() {
        let models = [
            LLMModel(id: "chat"),
            LLMModel(id: "tts-1", mode: .audioSpeech),
            LLMModel(id: "tts-2", mode: .audioSpeech)
        ]
        mockResolveAudioModelIds.result = AudioModelIds(
            ttsModelId: "tts-2",
            transcriptionModelId: LLMModel.appleSpeechRecognition.id
        )

        let state = sut.makeLoadedState(models: models, pending: nil)

        XCTAssertEqual(state.ttsModelId, "tts-2")
    }

    func test_speakMessage_deviceChatScopeChangesBeforeConfirmation_rejectsOldConsent() throws {
        let message = ChatMessage(role: .assistant, content: "Private answer")
        let settings = MockSettingsManager()
        settings.setServerBaseURL("https://example.test")
        let synthesis = configureSpeech(messages: [message], settings: settings)
        var current = try audioState()
        current.selectedModel = .appleDeviceModel(contextSize: 4_096)
        current.modelCatalogScope = settings.getMCPAuthorizationScope()
        sut.state = .loaded(current)
        let consent = try XCTUnwrap(sut.voiceOffer(for: .speak, in: current))

        settings.mcpAuthorizationScope = "replacement-scope"
        current.modelCatalogScope = settings.getMCPAuthorizationScope()
        sut.state = .loaded(current)
        sut.speakMessage(message, consent: consent)

        XCTAssertNil(sut.speechTask)
        XCTAssertTrue(synthesis.texts.isEmpty)
        assertSpeechIdle()
    }
}

// MARK: - Helpers

extension ChatViewModelTests {
    @discardableResult
    func configureSpeech(
        messages: [ChatMessage], settings: MockSettingsManager = MockSettingsManager()
    ) -> MockSynthesizeSpeechUseCase {
        let synthesize = MockSynthesizeSpeechUseCase()
        mockPlayAudio = MockAudioPlayerManager()
        mockStreamMessage.chunks = [.token("New answer")]
        sut = ChatViewModel(
            isPrivateChat: true,
            manageChatDraftsUseCase: sut.manageChatDraftsUseCase,
            state: .loaded(.init(messages: messages, selectedModel: LLMModel(id: "chat"), ttsModelId: "tts-1")),
            streamMessageUseCase: mockStreamMessage,
            saveConversationUseCase: mockSaveConversation,
            synthesizeSpeechUseCase: synthesize,
            getChatPreferencesUseCase: mockGetChatPreferences,
            preferences: .make(settings: settings, attachments: mockAttachmentRepository),
            readAloudUseCase: ReadAloudUseCase(player: PlayAudioUseCase(manager: mockPlayAudio)),
            recordAudioUseCase: MockRecordAudioUseCase(),
            triggerHapticFeedbackUseCase: MockTriggerHapticFeedbackUseCase(),
            streamingBackgroundUseCase: mockStreamingBackground,
            notifyStreamingCompletedUseCase: mockNotifyStreamingCompleted
        )
        return synthesize
    }

    private func holdPlayback(of message: ChatMessage) -> SpeechGate {
        let playing = SpeechGate("Playing \(message.id)")
        mockPlayAudio.playHandler = { _, onStarted in
            onStarted()
            await playing.wait()
        }
        return playing
    }

    private func assertPendingSpeechDiscarded(
        messageID: UUID = UUID(),
        by event: ChatViewModel.Event,
        result: Result<Data, Error>
    ) async {
        let question = ChatMessage(role: .user, content: "Question")
        let message = ChatMessage(id: messageID, role: .assistant, content: "Pending")
        let synthesize = configureSpeech(messages: [question, message])
        let pending = SpeechGate("Synthesis pending")
        synthesize.executeHandler = { _ in
            await pending.wait()
            return try result.get()
        }
        sut.send(.speakMessageTapped(message))
        let task = sut.speechTask
        await fulfillment(of: [pending.entered], timeout: 2)

        sut.send(event)

        assertSpeechIdle()
        XCTAssertEqual(task?.isCancelled, true)
        await pending.open()
        await awaitSpeechCompletion(task)
        assertSpeechIdle()
        XCTAssertTrue(mockPlayAudio.playedMessageIds.isEmpty)
        XCTAssertNil(try audioState().errorMessage)
    }

    private func assertPlaybackStopped(messageID: UUID = UUID(), by event: ChatViewModel.Event) async {
        let message = ChatMessage(id: messageID, role: .assistant, content: "Still playing")
        configureSpeech(messages: [message])
        let playing = SpeechGate("Playback started")
        mockPlayAudio.playHandler = { _, onStarted in
            onStarted()
            await playing.wait()
            onStarted()
            throw AudioPlaybackError.interrupted
        }
        sut.send(.speakMessageTapped(message))
        let task = sut.speechTask
        await fulfillment(of: [playing.entered], timeout: 2)
        XCTAssertEqual(try audioState().speechPlayback, .playing(message.id))
        let stopsBeforeEvent = mockPlayAudio.stopCount

        sut.send(event)

        XCTAssertGreaterThan(mockPlayAudio.stopCount, stopsBeforeEvent)
        assertSpeechIdle()
        await playing.open()
        await awaitSpeechCompletion(task)
        assertSpeechIdle()
        XCTAssertNil(try audioState().errorMessage)
    }

    func assertSpeechIdle(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(try audioState().speechPlayback, .idle, file: file, line: line)
        XCTAssertFalse(try audioState().isSpeaking, file: file, line: line)
        XCTAssertNil(try audioState().speakingMessageId, file: file, line: line)
    }

    func awaitSpeechCompletion(_ task: Task<Void, Never>?, file: StaticString = #filePath, line: UInt = #line) async {
        guard let task else { return XCTFail("Expected a speech task", file: file, line: line) }
        let finished = expectation(description: "Speech task handled its result")
        Task {
            await task.value
            finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 2)
    }
}

struct SpeechGate {
    let entered: XCTestExpectation
    private let gate = TestAsyncGate()

    init(_ description: String) {
        entered = XCTestExpectation(description: description)
    }

    func wait() async {
        entered.fulfill()
        await gate.wait()
    }

    func open() async {
        await gate.open()
    }
}
