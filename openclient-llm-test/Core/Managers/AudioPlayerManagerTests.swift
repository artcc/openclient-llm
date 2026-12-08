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

        let secondStarted = expectation(description: "Replacement started")
        let finished = expectation(description: "Replacement finished successfully")
        Task {
            do {
                try await sut.play(data: Data(), messageId: messageId) { secondStarted.fulfill() }
            } catch {
                XCTFail("Unexpected playback failure: \(error)")
            }
            finished.fulfill()
        }
        await fulfillment(of: [replaced, secondStarted], timeout: 2)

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
}

@MainActor
private final class PlaybackSessionStub: AudioPlaybackSessionProtocol {
    var startError: AudioPlaybackError?
    var onFinish: (@MainActor (AudioPlaybackError?) -> Void)?
    private(set) var stopCount = 0

    func start(data: Data, onFinish: @escaping @MainActor (AudioPlaybackError?) -> Void) throws {
        if let startError { throw startError }
        self.onFinish = onFinish
    }

    func stop() {
        // Keep the callback so a test can deliver events already queued when the player stopped.
        stopCount += 1
    }
}
