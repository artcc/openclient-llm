//
//  ReadAloudUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

struct ReadAloudRequest {
    let text: String
    let messageID: UUID
    let model: String
    let voice: String
}

enum ReadAloudPhase {
    case preparing
    case playing
}

@MainActor
protocol ReadAloudUseCaseProtocol {
    func execute(
        _ request: ReadAloudRequest, synthesis: any SynthesizeSpeechUseCaseProtocol,
        isAuthorized: @escaping @MainActor @Sendable () -> Bool,
        onPhase: @escaping @MainActor (ReadAloudPhase) -> Void
    ) async throws
    func stop()
}

@MainActor
struct ReadAloudUseCase: ReadAloudUseCaseProtocol {
    private let player: any PlayAudioUseCaseProtocol

    init(player: any PlayAudioUseCaseProtocol = PlayAudioUseCase()) {
        self.player = player
    }

    func stop() { player.stop() }

    func execute(
        _ request: ReadAloudRequest, synthesis: any SynthesizeSpeechUseCaseProtocol,
        isAuthorized: @escaping @MainActor @Sendable () -> Bool,
        onPhase: @escaping @MainActor (ReadAloudPhase) -> Void
    ) async throws {
        let segments = try await Self.segments(for: request.text)
        guard let first = segments.first else { return }
        // Consent can change while a clip is playing or its successor is being synthesized.
        let synthesize = { @MainActor (text: String) in
            try Task.checkCancellation()
            guard isAuthorized() else { throw CancellationError() }
            let data = try await synthesis.execute(text: text, model: request.model, voice: request.voice)
            guard isAuthorized() else { throw CancellationError() }
            return data
        }
        var audio = try await synthesize(first)
        try Task.checkCancellation()
        try await player.withReadingSession {
            for next in segments.dropFirst() {
                audio = try await play(
                    audio, messageID: request.messageID, preparing: { try await synthesize(next) }, onPhase: onPhase
                )
            }
            try Task.checkCancellation()
            try await player.play(data: audio, messageId: request.messageID) { onPhase(.playing) }
        }
    }

    @concurrent
    private static func segments(for text: String) async throws -> [String] {
        try Task.checkCancellation()
        return SpeechTextSegments.split(text)
    }

    private func play(
        _ audio: Data,
        messageID: UUID,
        preparing synthesizeNext: @escaping @MainActor () async throws -> Data,
        onPhase: @escaping @MainActor (ReadAloudPhase) -> Void
    ) async throws -> Data {
        let next = PrefetchedClip()
        return try await withTaskCancellationHandler {
            defer { next.cancel() }
            try Task.checkCancellation()
            try await player.play(data: audio, messageId: messageID) {
                guard next.start(synthesizeNext) else { return }
                onPhase(.playing)
            }
            try Task.checkCancellation()
            guard let task = next.task else { throw AudioPlaybackError.startFailed }
            if !next.isReady { onPhase(.preparing) }
            return try await task.value
        } onCancel: {
            Task { @MainActor in next.cancel() }
        }
    }
}

// A clip owns exactly one lookahead. On playback failure, cancel the request without waiting for its provider.
@MainActor
private final class PrefetchedClip {
    private(set) var task: Task<Data, any Error>?
    private(set) var isReady = false
    private var isClosed = false

    func start(_ synthesis: @escaping @MainActor () async throws -> Data) -> Bool {
        guard !isClosed, task == nil else { return false }
        task = Task { [weak self] in
            defer { self?.isReady = true }
            try Task.checkCancellation()
            return try await synthesis()
        }
        return true
    }

    func cancel() {
        isClosed = true
        task?.cancel()
        task = nil
    }
}
