//
//  ChatViewModelTests+SegmentedSpeech.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 08/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation
import XCTest
@testable import openclient_llm

@MainActor
extension ChatViewModelTests {
    func test_send_segmentStarts_prefetchesOnlyNextSegmentAndPlaysAllAudioInOrder() async {
        let message = longSpeechMessage()
        let synthesize = configureSpeech(messages: [message])
        let beforeStart = SpeechGate("Player has first segment but has not started")
        let firstPlayback = TestAsyncGate()
        let secondSynthesized = expectation(description: "Second segment synthesized during first playback")
        var requests = 0
        var starts = 0
        var playerBusy = false
        synthesize.executeHandler = { text in
            requests += 1
            XCTAssertLessThanOrEqual(requests, starts + 1, "Only the next segment may be requested")
            if requests == 2 { secondSynthesized.fulfill() }
            return Data(text.utf8)
        }
        mockPlayAudio.playHandler = { _, onStarted in
            XCTAssertFalse(playerBusy, "Playback must be sequential")
            playerBusy = true
            defer { playerBusy = false }
            if starts == 0 { await beforeStart.wait() }
            starts += 1
            onStarted()
            if starts == 1 { await firstPlayback.wait() }
        }

        sut.send(.speakMessageTapped(message))
        let task = sut.speechTask
        await fulfillment(of: [beforeStart.entered], timeout: 2)
        XCTAssertEqual(requests, 1)
        await beforeStart.open()
        await fulfillment(of: [secondSynthesized], timeout: 2)
        XCTAssertEqual(starts, 1)
        XCTAssertEqual(requests, 2)
        XCTAssertEqual(try audioState().speechPlayback, .playing(message.id))
        await firstPlayback.open()
        await awaitSpeechCompletion(task)

        XCTAssertGreaterThanOrEqual(synthesize.texts.count, 3)
        XCTAssertEqual(synthesize.texts.joined(), message.content)
        XCTAssertEqual(mockPlayAudio.readingSessionCount, 1)
        XCTAssertEqual(mockPlayAudio.playedData, synthesize.texts.map { Data($0.utf8) })
        XCTAssertEqual(mockPlayAudio.playedMessageIds, Array(repeating: message.id, count: requests))
        assertSpeechIdle()
        XCTAssertNil(try audioState().errorMessage)
    }

    func test_send_lateStartFromFinishedSegment_keepsPreparingUntilNextSegmentStarts() async {
        let message = longSpeechMessage()
        let synthesize = configureSpeech(messages: [message])
        let firstPlaying = SpeechGate("First segment playing")
        let secondPending = SpeechGate("Second synthesis pending")
        let secondPlaying = SpeechGate("Second segment playing")
        onSecondSynthesis(synthesize) { await secondPending.wait() }
        var starts = 0
        var firstStart: (@MainActor () -> Void)?
        mockPlayAudio.playHandler = { _, onStarted in
            starts += 1
            onStarted()
            switch starts {
            case 1:
                firstStart = onStarted
                await firstPlaying.wait()
            case 2: await secondPlaying.wait()
            default: break
            }
        }

        sut.send(.speakMessageTapped(message))
        let task = sut.speechTask
        await fulfillment(of: [firstPlaying.entered, secondPending.entered], timeout: 2)
        XCTAssertEqual(try audioState().speechPlayback, .playing(message.id))
        let stateChanged = expectation(description: "First playback finished while second synthesis is pending")
        withObservationTracking { _ = sut.state } onChange: { stateChanged.fulfill() }
        await firstPlaying.open()
        await fulfillment(of: [stateChanged], timeout: 2)

        XCTAssertEqual(try audioState().speechPlayback, .preparing(message.id))
        XCTAssertNotNil(firstStart)
        firstStart?()
        XCTAssertEqual(try audioState().speechPlayback, .preparing(message.id))
        XCTAssertEqual(starts, 1)
        await secondPending.open()
        await fulfillment(of: [secondPlaying.entered], timeout: 2)
        XCTAssertEqual(try audioState().speechPlayback, .playing(message.id))
        await secondPlaying.open()
        await awaitSpeechCompletion(task)
        assertSpeechIdle()
        XCTAssertNil(try audioState().errorMessage)
    }

    func test_send_prefetchFails_finishesCurrentSegmentBeforeReportingErrorAndSkipsRemainingText() async {
        let message = longSpeechMessage()
        let synthesize = configureSpeech(messages: [message])
        let firstPlaying = SpeechGate("First segment playing")
        let prefetchFailed = expectation(description: "Second synthesis failed")
        onSecondSynthesis(synthesize) {
            prefetchFailed.fulfill()
            throw APIError.serverUnreachable
        }
        mockPlayAudio.playHandler = { _, onStarted in
            onStarted()
            await firstPlaying.wait()
            XCTAssertFalse(Task.isCancelled, "Failure in the next segment must let current playback finish")
        }
        let stops = mockPlayAudio.stopCount

        sut.send(.speakMessageTapped(message))
        let task = sut.speechTask
        await fulfillment(of: [firstPlaying.entered, prefetchFailed], timeout: 2)
        XCTAssertEqual(try audioState().speechPlayback, .playing(message.id))
        XCTAssertNil(try audioState().errorMessage)
        XCTAssertEqual(mockPlayAudio.stopCount, stops)
        await firstPlaying.open()
        await awaitSpeechCompletion(task)

        XCTAssertEqual(synthesize.texts.count, 2)
        let synthesizedPrefix = synthesize.texts.joined()
        XCTAssertTrue(message.content.hasPrefix(synthesizedPrefix))
        XCTAssertLessThan(synthesizedPrefix.count, message.content.count)
        XCTAssertEqual(mockPlayAudio.playedData, synthesize.texts.prefix(1).map { Data($0.utf8) })
        assertSpeechIdle()
        XCTAssertEqual(try audioState().errorMessage, APIError.serverUnreachable.localizedDescription)
    }

    func test_send_playbackFailsWithUncooperativePrefetch_reportsErrorBeforePrefetchReturns() async {
        let message = longSpeechMessage()
        let synthesize = configureSpeech(messages: [message])
        let firstPlaying = SpeechGate("First segment is playing and will fail")
        let secondPending = SpeechGate("Second synthesis is suspended even if cancelled")
        let secondReturned = expectation(description: "Cancelled synthesis returned its late audio")
        onSecondSynthesis(synthesize) {
            await secondPending.wait()
            XCTAssertTrue(Task.isCancelled)
            secondReturned.fulfill()
        }
        mockPlayAudio.playHandler = { _, onStarted in
            onStarted()
            await firstPlaying.wait()
            throw AudioPlaybackError.playbackFailed
        }

        sut.send(.speakMessageTapped(message))
        let task = sut.speechTask
        await fulfillment(of: [firstPlaying.entered, secondPending.entered], timeout: 2)
        let errorVisible = expectation(description: "Playback error is visible while synthesis is suspended")
        Self.observeSpeechError(sut, expectation: errorVisible)
        await firstPlaying.open()
        await fulfillment(of: [errorVisible], timeout: 2)

        assertSpeechIdle()
        XCTAssertEqual(try audioState().errorMessage, AudioPlaybackError.playbackFailed.localizedDescription)
        await secondPending.open()
        await fulfillment(of: [secondReturned], timeout: 2)
        await awaitSpeechCompletion(task)
        XCTAssertEqual(mockPlayAudio.playedMessageIds, [message.id])
        XCTAssertEqual(synthesize.texts.count, 2)
    }

    func test_send_stopDuringPrefetch_cancelsPendingSynthesisAndDiscardsLateAudio() async {
        await assertPrefetchCancelled(replacement: nil)
    }

    func test_speakMessage_deviceChatScopeChangesAtPlayback_doesNotSendNextClip() async throws {
        let settings = MockSettingsManager()
        settings.setServerBaseURL("https://first.test")
        let message = longSpeechMessage()
        let synthesis = configureSpeech(messages: [message], settings: settings)
        var current = try audioState()
        current.selectedModel = .appleDeviceModel(contextSize: 4_096)
        current.modelCatalogScope = settings.getMCPAuthorizationScope()
        sut.state = .loaded(current)
        let consent = try XCTUnwrap(sut.voiceOffer(for: .speak, in: current))
        mockPlayAudio.playHandler = { _, onStarted in
            settings.setServerBaseURL("https://second.test")
            onStarted()
        }

        sut.speakMessage(message, consent: consent)
        await awaitSpeechCompletion(sut.speechTask)

        XCTAssertEqual(synthesis.texts.count, 1)
        XCTAssertNotEqual(synthesis.texts.first, message.content)
        XCTAssertEqual(mockPlayAudio.playedMessageIds, [message.id])
        assertSpeechIdle()
    }

    func test_send_readAnotherMessageDuringPrefetch_cancelsPendingSynthesisAndIgnoresLateFailure() async {
        await assertPrefetchCancelled(replacement: ChatMessage(role: .assistant, content: "Read this instead."))
    }
}

private extension ChatViewModelTests {
    static func observeSpeechError(_ sut: ChatViewModel, expectation: XCTestExpectation) {
        if case .loaded(let state) = sut.state, state.errorMessage != nil {
            expectation.fulfill()
            return
        }
        withObservationTracking { _ = sut.state } onChange: { [weak sut] in
            Task { @MainActor in
                guard let sut else { return }
                observeSpeechError(sut, expectation: expectation)
            }
        }
    }

    func longSpeechMessage() -> ChatMessage {
        let description = Array(repeating: "the reader follows another detail", count: 9).joined(separator: " ")
        let sentences = (1...5).map { "In section \($0), \(description)." }
        return ChatMessage(role: .assistant, content: sentences.joined(separator: " "))
    }

    func onSecondSynthesis(
        _ synthesize: MockSynthesizeSpeechUseCase,
        perform: @escaping @MainActor () async throws -> Void
    ) {
        var requests = 0
        synthesize.executeHandler = { text in
            requests += 1
            if requests == 2 { try await perform() }
            return Data(text.utf8)
        }
    }

    func assertPrefetchCancelled(replacement: ChatMessage?) async {
        let message = longSpeechMessage()
        let messages = [message, replacement].compactMap { $0 }
        let synthesize = configureSpeech(messages: messages)
        let firstPlaying = SpeechGate("First segment playing")
        let secondPending = SpeechGate("Prefetch awaiting a response")
        let cancelled = expectation(description: "In-flight synthesis received cancellation")
        let replacementPlaying = SpeechGate("Replacement message playing")
        onSecondSynthesis(synthesize) {
            await withTaskCancellationHandler {
                await secondPending.wait()
            } onCancel: {
                cancelled.fulfill()
            }
            if replacement != nil { throw APIError.serverUnreachable }
        }
        mockPlayAudio.playHandler = { id, onStarted in
            onStarted()
            let playing = id == replacement?.id ? replacementPlaying : firstPlaying
            await playing.wait()
        }

        sut.send(.speakMessageTapped(message))
        let originalTask = sut.speechTask
        await fulfillment(of: [firstPlaying.entered, secondPending.entered], timeout: 2)
        let stops = mockPlayAudio.stopCount
        if let replacement {
            sut.send(.speakMessageTapped(replacement))
            await fulfillment(of: [replacementPlaying.entered], timeout: 2)
        } else {
            sut.send(.stopSpeakingTapped(message.id))
            assertSpeechIdle()
        }
        let replacementTask = sut.speechTask
        XCTAssertGreaterThan(mockPlayAudio.stopCount, stops)
        await fulfillment(of: [cancelled], timeout: 2)
        await secondPending.open()
        await firstPlaying.open()
        await awaitSpeechCompletion(originalTask)

        XCTAssertEqual(mockPlayAudio.playedMessageIds, messages.map(\.id))
        XCTAssertEqual(synthesize.texts.count, replacement == nil ? 2 : 3)
        if let replacement {
            XCTAssertEqual(try audioState().speechPlayback, .playing(replacement.id))
            XCTAssertEqual(synthesize.texts.last, replacement.content)
            await replacementPlaying.open()
            await awaitSpeechCompletion(replacementTask)
        }
        assertSpeechIdle()
        XCTAssertNil(try audioState().errorMessage)
    }
}
