//
//  PlayAudioUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol PlayAudioUseCaseProtocol: AnyObject {
    func withReadingSession(_ body: @escaping @MainActor () async throws -> Void) async throws
    func play(data: Data, messageId: UUID, onStarted: @escaping @MainActor () -> Void) async throws
    func stop()
}

@MainActor
final class PlayAudioUseCase: PlayAudioUseCaseProtocol {
    // MARK: - Properties

    private let manager: AudioPlayerManagerProtocol

    // MARK: - Init

    init(manager: AudioPlayerManagerProtocol = AudioPlayerManager()) {
        self.manager = manager
    }

    // MARK: - Execute

    func withReadingSession(_ body: @escaping @MainActor () async throws -> Void) async throws {
        try await manager.withReadingSession(body)
    }

    func play(data: Data, messageId: UUID, onStarted: @escaping @MainActor () -> Void) async throws {
        try await manager.play(data: data, messageId: messageId, onStarted: onStarted)
    }

    func stop() {
        manager.stop()
    }
}
