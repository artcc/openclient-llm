//
//  AudioPlayerManagerTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 08/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class AudioPlayerManagerTests: XCTestCase {
    #if os(iOS)
    func test_play_anotherRecorderOwnsSession_rejectsPlaybackUntilLastOwnerReleases() async {
        let sut = AudioPlayerManager()
        var owners = [AudioRecordingSession.CaptureOwnership(), AudioRecordingSession.CaptureOwnership()]

        owners.removeLast()
        do {
            try await sut.play(data: Data(), messageId: UUID()) { XCTFail("Playback must not start during recording") }
            XCTFail("Expected recording conflict")
        } catch {
            XCTAssertEqual(error as? AudioPlaybackError, .recordingInProgress)
        }
        XCTAssertFalse(sut.isPlaying)

        owners.removeLast()
        do {
            try await sut.play(data: Data(), messageId: UUID()) { XCTFail("Empty audio cannot play") }
            XCTFail("Expected invalid audio")
        } catch {
            XCTAssertEqual(error as? AudioPlaybackError, .invalidAudio)
        }
    }
    #endif

    func test_play_emptyAudio_returnsDecodingErrorWithoutStarting() async {
        let sut = AudioPlayerManager()
        do {
            try await sut.play(data: Data(), messageId: UUID()) { XCTFail("Empty audio cannot play") }
            XCTFail("Expected invalid audio")
        } catch {
            XCTAssertEqual(error as? AudioPlaybackError, .invalidAudio)
        }
        XCTAssertFalse(sut.isPlaying)
    }

    func test_play_startFails_neverReportsStartedAndReleasesSession() async {
        let session = PlaybackSessionStub()
        session.startError = .startFailed
        let sut = AudioPlayerManager { session }

        do {
            try await sut.play(data: Data(), messageId: UUID()) { XCTFail("Playback did not start") }
            XCTFail("Expected start failure")
        } catch {
            XCTAssertEqual(error as? AudioPlaybackError, .startFailed)
        }

        XCTAssertFalse(sut.isPlaying)
        XCTAssertEqual(session.stopCount, 1)
    }

    func test_play_taskCancelled_releasesSessionAndThrowsCancellation() async {
        let session = PlaybackSessionStub()
        let sut = AudioPlayerManager { session }
        let started = expectation(description: "Playback started")
        let cancelled = expectation(description: "Playback cancelled")
        let task = Task {
            do {
                try await sut.play(data: Data(), messageId: UUID()) { started.fulfill() }
                XCTFail("Expected cancellation")
            } catch {
                XCTAssertTrue(error is CancellationError)
            }
            cancelled.fulfill()
        }
        await fulfillment(of: [started], timeout: 2)

        task.cancel()
        await fulfillment(of: [cancelled], timeout: 2)

        XCTAssertNil(sut.playingMessageId)
        XCTAssertEqual(session.stopCount, 1)
        sut.stop()
    }

    func test_play_replacedBySameMessage_ignoresOldCallbacksUntilNewPlaybackFinishes() async {
        let first = PlaybackSessionStub()
        let second = PlaybackSessionStub()
        var sessions = [first, second]
        let sut = AudioPlayerManager { sessions.removeFirst() }
        let messageId = UUID()
        let firstStarted = expectation(description: "First playback started")
        let replaced = expectation(description: "First playback cancelled")
        Task {
            do {
                try await sut.play(data: Data(), messageId: messageId) { firstStarted.fulfill() }
                XCTFail("Expected cancellation")
            } catch {
                XCTAssertTrue(error is CancellationError)
            }
            replaced.fulfill()
        }
        await fulfillment(of: [firstStarted], timeout: 2)

        let finished = await startSuccessor(sut, messageID: messageId)
        await fulfillment(of: [replaced], timeout: 2)

        first.onFinish?(.invalidAudio)
        XCTAssertEqual(sut.playingMessageId, messageId)
        XCTAssertEqual(second.stopCount, 0)
        second.onFinish?(nil)
        second.onFinish?(.interrupted)
        await fulfillment(of: [finished], timeout: 2)

        XCTAssertFalse(sut.isPlaying)
        XCTAssertEqual(first.stopCount, 1)
        XCTAssertEqual(second.stopCount, 1)
        sut.stop()
    }

    func test_play_interruptionAfterStart_throwsInterruptionAndClearsMessage() async {
        let session = PlaybackSessionStub()
        let sut = AudioPlayerManager { session }
        let messageId = UUID()

        do {
            try await sut.play(data: Data(), messageId: messageId) {
                XCTAssertEqual(sut.playingMessageId, messageId)
                session.onFinish?(.interrupted)
            }
            XCTFail("Expected interruption")
        } catch {
            XCTAssertEqual(error as? AudioPlaybackError, .interrupted)
        }

        XCTAssertNil(sut.playingMessageId)
        XCTAssertEqual(session.stopCount, 1)
    }

    func test_withReadingSession_twoClips_reusesSessionAndIgnoresLateClipCompletion() async throws {
        let session = PlaybackSessionStub()
        var sessionCount = 0
        let sut = AudioPlayerManager {
            sessionCount += 1
            return session
        }
        let messageID = UUID()

        try await sut.withReadingSession {
            try await sut.play(data: Data(), messageId: messageID) { session.onFinish?(nil) }
            let firstCompletion = session.onFinish
            XCTAssertEqual(session.stopCount, 0)
            XCTAssertFalse(sut.isPlaying)

            try await sut.play(data: Data(), messageId: messageID) {
                firstCompletion?(.invalidAudio)
                XCTAssertEqual(sut.playingMessageId, messageID)
                session.onFinish?(nil)
            }
            XCTAssertEqual(session.stopCount, 0)
        }

        XCTAssertEqual(sessionCount, 1)
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertFalse(sut.isPlaying)
    }

    func test_withReadingSession_playAndStopAnotherManager_keepsBothReadingsIndependent() async throws {
        let firstSession = PlaybackSessionStub()
        let secondSession = PlaybackSessionStub()
        let first = AudioPlayerManager { firstSession }
        let second = AudioPlayerManager { secondSession }
        let started = expectation(description: "Second manager started its own playback")
        let messageID = UUID()

        try await first.withReadingSession {
            let playback = Task {
                try await second.play(data: Data(), messageId: messageID) { started.fulfill() }
            }
            await self.fulfillment(of: [started], timeout: 2)
            XCTAssertEqual(second.playingMessageId, messageID)

            second.stop()
            XCTAssertFalse(second.isPlaying)
            XCTAssertEqual(secondSession.stopCount, 1)
            secondSession.onFinish?(nil)
            do {
                try await playback.value
                XCTFail("Stopping the second manager must cancel its playback")
            } catch {
                XCTAssertTrue(error is CancellationError)
            }

            XCTAssertEqual(firstSession.stopCount, 0)
            try await first.play(data: Data(), messageId: messageID) { firstSession.onFinish?(nil) }
        }

        XCTAssertEqual(firstSession.stopCount, 1)
    }

    func test_withReadingSession_interruptedBetweenClips_cancelsPrefetchAndProtectsSuccessor() async {
        let first = PlaybackSessionStub()
        let second = PlaybackSessionStub()
        var sessions = [first, second]
        let sut = AudioPlayerManager { sessions.removeFirst() }
        let waiting = expectation(description: "Waiting for synthesis after the first clip")
        let cancelled = expectation(description: "Prefetch received cancellation")
        let interrupted = expectation(description: "Caller received the interruption before prefetch returned")
        let cleanedUp = expectation(description: "Interrupted body finished its late cleanup")
        var releasePrefetch: CheckedContinuation<Void, Never>?
        let messageID = UUID()

        @MainActor func prefetch() async {
            await withTaskCancellationHandler {
                await withCheckedContinuation {
                    releasePrefetch = $0
                    waiting.fulfill()
                }
            } onCancel: {
                cancelled.fulfill()
            }
        }
        Task {
            do {
                try await sut.withReadingSession {
                    try await sut.play(data: Data(), messageId: messageID) { first.onFinish?(nil) }
                    await prefetch()
                    sut.stop()
                    cleanedUp.fulfill()
                }
                XCTFail("Expected interruption")
            } catch {
                XCTAssertEqual(error as? AudioPlaybackError, .interrupted)
            }
            interrupted.fulfill()
        }
        await fulfillment(of: [waiting], timeout: 2)
        first.onInterrupt?()
        await fulfillment(of: [interrupted, cancelled], timeout: 2)
        XCTAssertEqual(first.stopCount, 1)

        let finished = await startSuccessor(sut, messageID: messageID)
        first.onInterrupt?()
        releasePrefetch?.resume()
        await fulfillment(of: [cleanedUp], timeout: 2)

        XCTAssertEqual(sut.playingMessageId, messageID)
        XCTAssertEqual(second.stopCount, 0)
        second.onFinish?(nil)
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(second.stopCount, 1)
    }

    private func startSuccessor(_ manager: AudioPlayerManager, messageID: UUID) async -> XCTestExpectation {
        let started = expectation(description: "Successor started")
        let finished = expectation(description: "Successor finished")
        Task {
            do {
                try await manager.play(data: Data(), messageId: messageID) { started.fulfill() }
            } catch {
                XCTFail("Unexpected successor failure: \(error)")
            }
            finished.fulfill()
        }
        await fulfillment(of: [started], timeout: 2)
        return finished
    }
}

@MainActor
private final class PlaybackSessionStub: AudioPlaybackSessionProtocol {
    var startError: AudioPlaybackError?
    var onFinish: (@MainActor (AudioPlaybackError?) -> Void)?
    var onInterrupt: (@MainActor () -> Void)?
    private(set) var stopCount = 0

    func observeInterruptions(_ onInterrupt: @escaping @MainActor () -> Void) {
        self.onInterrupt = onInterrupt
    }

    func start(data: Data, onFinish: @escaping @MainActor (AudioPlaybackError?) -> Void) throws {
        if let startError { throw startError }
        self.onFinish = onFinish
    }

    // Keep callbacks so tests can deliver events already queued when a clip or reading stopped.
    func stopClip() {}

    func stop() {
        stopCount += 1
    }
}
