//
//  MockAudioPlayerManager.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 08/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
@testable import openclient_llm

@MainActor
final class MockAudioPlayerManager: AudioPlayerManagerProtocol {
    // MARK: - Properties

    var playHandler: @MainActor (UUID, @escaping @MainActor () -> Void) async throws -> Void = { _, onStarted in
        onStarted()
    }
    private(set) var playedMessageIds: [UUID] = []
    private(set) var playedData: [Data] = []
    var lastData: Data? { playedData.last }
    private(set) var stopCount = 0
    private(set) var readingSessionCount = 0

    // MARK: - AudioPlayerManagerProtocol

    func withReadingSession(_ body: @escaping @MainActor () async throws -> Void) async throws {
        readingSessionCount += 1
        try await body()
    }

    func play(data: Data, messageId: UUID, onStarted: @escaping @MainActor () -> Void) async throws {
        playedMessageIds.append(messageId)
        playedData.append(data)
        try await playHandler(messageId, onStarted)
    }

    func stop() {
        stopCount += 1
    }
}
