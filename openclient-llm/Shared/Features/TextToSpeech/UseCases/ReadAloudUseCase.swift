//
//  ReadAloudUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
struct ReadAloudUseCase {
    enum Phase {
        case preparing
        case playing
    }

    let synthesis: any SynthesizeSpeechUseCaseProtocol
    let player: any PlayAudioUseCaseProtocol
    let model: String
    let voice: String

    func execute(
        text: String,
        messageID: UUID,
        onPhase: @escaping @MainActor (Phase) -> Void
    ) async throws {
        let segments = try await Self.segments(for: text)
        guard let first = segments.first else { return }
        var audio = try await synthesize(first)
        try Task.checkCancellation()
        try await player.withReadingSession {
            for next in segments.dropFirst() {
                audio = try await play(audio, messageID: messageID, preparing: next, onPhase: onPhase)
            }
            try Task.checkCancellation()
            try await player.play(data: audio, messageId: messageID) { onPhase(.playing) }
        }
    }

    @concurrent
    private static func segments(for text: String) async throws -> [String] {
        try Task.checkCancellation()
        return SpeechTextSegments.split(text)
    }

    private func synthesize(_ text: String) async throws -> Data {
        try Task.checkCancellation()
        return try await synthesis.execute(text: text, model: model, voice: voice)
    }

    private func play(
        _ audio: Data,
        messageID: UUID,
        preparing nextText: String,
        onPhase: @escaping @MainActor (Phase) -> Void
    ) async throws -> Data {
        let next = PrefetchedClip()
        return try await withTaskCancellationHandler {
            defer { next.cancel() }
            try Task.checkCancellation()
            try await player.play(data: audio, messageId: messageID) {
                guard next.start({ try await synthesize(nextText) }) else { return }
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
