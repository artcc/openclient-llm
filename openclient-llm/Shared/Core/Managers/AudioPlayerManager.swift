//
//  AudioPlayerManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import AVFoundation
import Foundation
#if os(macOS)
import AppKit
#endif

enum AudioPlaybackError: LocalizedError, Equatable {
    case invalidAudio
    case recordingInProgress
    case startFailed
    case playbackFailed
    case interrupted

    var errorDescription: String? {
        switch self {
        case .invalidAudio:
            String(localized: "The audio could not be decoded. Please try again.")
        case .recordingInProgress:
            String(localized: "Stop recording before starting audio playback.")
        case .startFailed:
            String(localized: "Audio playback could not start. Check your audio output and try again.")
        case .playbackFailed:
            String(localized: "Audio playback could not finish. Please try again.")
        case .interrupted:
            String(localized: "Audio playback was interrupted. Please try again.")
        }
    }
}

@MainActor
protocol AudioPlayerManagerProtocol: AnyObject {
    func withReadingSession(_ body: @escaping @MainActor () async throws -> Void) async throws
    func play(data: Data, messageId: UUID, onStarted: @escaping @MainActor () -> Void) async throws
    func stop()
}

@MainActor
protocol AudioPlaybackSessionProtocol: AnyObject {
    func observeInterruptions(_ onInterrupt: @escaping @MainActor () -> Void)
    func start(data: Data, onFinish: @escaping @MainActor (AudioPlaybackError?) -> Void) throws
    func stopClip()
    func stop()
}

private nonisolated enum ReadingContext {
    @TaskLocal static var operations: [UUID: UUID] = [:]
}

@Observable
@MainActor
final class AudioPlayerManager: AudioPlayerManagerProtocol {
    private struct Reading {
        let id: UUID
        let session: any AudioPlaybackSessionProtocol
        let task: Task<Void, Never>
        let completion: CheckedContinuation<Void, any Error>
    }

    private struct Playback {
        let id: UUID
        let completion: CheckedContinuation<Void, any Error>
    }

    private let managerID = UUID()
    private var scopedReadingID: UUID? { ReadingContext.operations[managerID] }
    private let makeSession: @MainActor () -> any AudioPlaybackSessionProtocol
    @ObservationIgnored private var reading: Reading?
    @ObservationIgnored private var playback: Playback?
    private(set) var playingMessageId: UUID?
    var isPlaying: Bool { playingMessageId != nil }

    init(makeSession: @escaping @MainActor () -> any AudioPlaybackSessionProtocol = { AudioPlaybackSession() }) {
        self.makeSession = makeSession
    }

    func withReadingSession(_ body: @escaping @MainActor () async throws -> Void) async throws {
        try Task.checkCancellation()
        if let id = scopedReadingID {
            guard reading?.id == id else { throw CancellationError() }
            try await body()
            return
        }

        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, any Error>) in
                guard !Task.isCancelled else {
                    completion.resume(throwing: CancellationError())
                    return
                }
                stop()
                let session = makeSession()
                var operations = ReadingContext.operations
                operations[managerID] = id
                // The observer can cancel pending synthesis and release the caller without waiting for its cleanup.
                let task = Task<Void, Never> { @MainActor [weak self, operations] in
                    do {
                        try Task.checkCancellation()
                        try await ReadingContext.$operations.withValue(operations) { try await body() }
                        self?.finishReading(id: id, error: nil)
                    } catch {
                        self?.finishReading(id: id, error: error)
                    }
                }
                reading = Reading(id: id, session: session, task: task, completion: completion)
                session.observeInterruptions { [weak self] in
                    self?.finishReading(id: id, error: AudioPlaybackError.interrupted)
                }
            }
        } onCancel: {
            Task { @MainActor in self.finishReading(id: id, error: CancellationError()) }
        }
        try Task.checkCancellation()
    }

    func play(data: Data, messageId: UUID, onStarted: @escaping @MainActor () -> Void) async throws {
        if scopedReadingID == nil {
            try await withReadingSession {
                try await self.playClip(data: data, messageId: messageId, onStarted: onStarted)
            }
        } else {
            try await playClip(data: data, messageId: messageId, onStarted: onStarted)
        }
    }

    func stop() {
        guard let reading, scopedReadingID == nil || scopedReadingID == reading.id else { return }
        finishReading(id: reading.id, error: CancellationError())
    }

    private func playClip(data: Data, messageId: UUID, onStarted: @escaping @MainActor () -> Void) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, any Error>) in
                guard !Task.isCancelled, let reading, reading.id == scopedReadingID else {
                    completion.resume(throwing: CancellationError())
                    return
                }
                if let playback { finishClip(id: playback.id, error: CancellationError()) }
                playback = Playback(id: id, completion: completion)
                do {
                    try reading.session.start(data: data) { [weak self] error in
                        self?.finishClip(id: id, error: error)
                    }
                    try Task.checkCancellation()
                    guard playback?.id == id else { return }
                    playingMessageId = messageId
                    onStarted()
                } catch {
                    finishClip(id: id, error: error)
                }
            }
        } onCancel: {
            Task { @MainActor in self.finishClip(id: id, error: CancellationError()) }
        }
        try Task.checkCancellation()
    }

    private func finishReading(id: UUID, error: (any Error)?) {
        guard let reading, reading.id == id else { return }
        if let playback { finishClip(id: playback.id, error: error ?? CancellationError()) }
        self.reading = nil
        reading.session.stop()
        if let error {
            reading.task.cancel()
            reading.completion.resume(throwing: error)
        } else {
            reading.completion.resume()
        }
    }

    private func finishClip(id: UUID, error: (any Error)?) {
        guard let playback, playback.id == id else { return }
        self.playback = nil
        playingMessageId = nil
        reading?.session.stopClip()
        if let error {
            playback.completion.resume(throwing: error)
        } else {
            playback.completion.resume()
        }
    }
}

@MainActor
private final class AudioPlaybackSession: AudioPlaybackSessionProtocol {
    private var player: AVAudioPlayer?
    private var delegate: ClipDelegate?
    private var interruptionObserver: (any NSObjectProtocol)?
    #if os(iOS)
    // AVAudioSession is shared even when different chats have separate playback managers.
    private static var activePlayers: Set<ObjectIdentifier> = []
    #endif

    func observeInterruptions(_ onInterrupt: @escaping @MainActor () -> Void) {
        #if os(iOS)
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { @Sendable notification in
            guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  type == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in onInterrupt() }
        }
        #elseif os(macOS)
        interruptionObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: nil
        ) { @Sendable _ in
            Task { @MainActor in onInterrupt() }
        }
        #endif
    }

    func start(data: Data, onFinish: @escaping @MainActor (AudioPlaybackError?) -> Void) throws {
        #if os(iOS)
        guard !AudioRecordingSession.hasCaptureOwner else { throw AudioPlaybackError.recordingInProgress }
        #endif
        guard !data.isEmpty, let player = try? AVAudioPlayer(data: data) else { throw AudioPlaybackError.invalidAudio }
        let delegate = ClipDelegate(onFinish: onFinish)
        self.delegate = delegate
        self.player = player
        player.delegate = delegate
        #if os(iOS)
        try activateAudioSession()
        #endif
        guard player.play() else { throw AudioPlaybackError.startFailed }
    }

    func stopClip() {
        player?.delegate = nil
        player?.stop()
        player = nil
        delegate = nil
    }

    func stop() {
        if let interruptionObserver {
            #if os(macOS)
            NSWorkspace.shared.notificationCenter.removeObserver(interruptionObserver)
            #else
            NotificationCenter.default.removeObserver(interruptionObserver)
            #endif
            self.interruptionObserver = nil
        }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        guard Self.activePlayers.remove(ObjectIdentifier(self)) != nil,
              Self.activePlayers.isEmpty, !AudioRecordingSession.hasCaptureOwner,
              session.category == .playback else { return }
        do {
            try session.setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            LogManager.error("Failed to deactivate the playback audio session")
        }
        #endif
    }

    #if os(iOS)
    private func activateAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        if Self.activePlayers.contains(ObjectIdentifier(self)), session.category == .playback { return }
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            Self.activePlayers.insert(ObjectIdentifier(self))
        } catch {
            throw AudioPlaybackError.startFailed
        }
    }
    #endif
}

// Each delegate retains its own completion so an already queued event cannot finish the next clip.
@MainActor
private final class ClipDelegate: NSObject, AVAudioPlayerDelegate {
    let onFinish: @MainActor (AudioPlaybackError?) -> Void

    init(onFinish: @escaping @MainActor (AudioPlaybackError?) -> Void) {
        self.onFinish = onFinish
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in onFinish(flag ? nil : .playbackFailed) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        Task { @MainActor in onFinish(.invalidAudio) }
    }
}
