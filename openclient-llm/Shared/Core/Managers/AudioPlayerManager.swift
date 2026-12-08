//
//  AudioPlayerManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import AVFoundation
import Foundation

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
protocol AudioPlaybackSessionProtocol: AnyObject {
    func start(data: Data, onFinish: @escaping @MainActor (AudioPlaybackError?) -> Void) throws
    func stop()
}

@Observable
@MainActor
final class AudioPlayerManager {
    private struct Playback {
        let id: UUID
        let session: any AudioPlaybackSessionProtocol
        let completion: CheckedContinuation<Void, any Error>
    }

    private let makeSession: @MainActor () -> any AudioPlaybackSessionProtocol
    @ObservationIgnored private var playback: Playback?
    private(set) var playingMessageId: UUID?
    var isPlaying: Bool { playingMessageId != nil }

    init(makeSession: @escaping @MainActor () -> any AudioPlaybackSessionProtocol = { AudioPlaybackSession() }) {
        self.makeSession = makeSession
    }

    func play(data: Data, messageId: UUID, onStarted: @escaping @MainActor () -> Void) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, any Error>) in
                guard !Task.isCancelled else {
                    completion.resume(throwing: CancellationError())
                    return
                }
                stop()
                let session = makeSession()
                playback = Playback(id: id, session: session, completion: completion)
                do {
                    try session.start(data: data) { [weak self] error in
                        self?.finish(id: id, error: error)
                    }
                    try Task.checkCancellation()
                    guard playback?.id == id else { return }
                    playingMessageId = messageId
                    onStarted()
                } catch {
                    finish(id: id, error: error)
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(id: id, error: CancellationError()) }
        }
        try Task.checkCancellation()
    }

    func stop() {
        guard let playback else { return }
        finish(id: playback.id, error: CancellationError())
    }

    private func finish(id: UUID, error: (any Error)?) {
        guard let playback, playback.id == id else { return }
        self.playback = nil
        playingMessageId = nil
        playback.session.stop()
        if let error {
            playback.completion.resume(throwing: error)
        } else {
            playback.completion.resume()
        }
    }
}

@MainActor
private final class AudioPlaybackSession: NSObject, AudioPlaybackSessionProtocol, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var onFinish: (@MainActor (AudioPlaybackError?) -> Void)?
    #if os(iOS)
    // AVAudioSession is shared even when different chats have separate playback managers.
    private static var activePlayers: Set<ObjectIdentifier> = []
    private var interruptionObserver: (any NSObjectProtocol)?
    #endif

    func start(data: Data, onFinish: @escaping @MainActor (AudioPlaybackError?) -> Void) throws {
        #if os(iOS)
        guard !AudioRecordingSession.hasCaptureOwner else { throw AudioPlaybackError.recordingInProgress }
        #endif
        guard !data.isEmpty, let player = try? AVAudioPlayer(data: data) else { throw AudioPlaybackError.invalidAudio }
        self.player = player
        self.onFinish = onFinish
        player.delegate = self
        #if os(iOS)
        try activateAudioSession()
        #endif
        guard player.play() else { throw AudioPlaybackError.startFailed }
    }

    func stop() {
        onFinish = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        #if os(iOS)
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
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

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in onFinish?(flag ? nil : .playbackFailed) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        Task { @MainActor in onFinish?(.invalidAudio) }
    }

    #if os(iOS)
    private func activateAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: nil
        ) { @Sendable [weak self] notification in
            guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  type == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor [weak self] in self?.onFinish?(.interrupted) }
        }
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
