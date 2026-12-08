//
//  MockSynthesizeSpeechUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
@testable import openclient_llm

@MainActor
final class MockSynthesizeSpeechUseCase: SynthesizeSpeechUseCaseProtocol {
    // MARK: - Properties

    var executeHandler: @MainActor (String) async throws -> Data = { _ in Data([1]) }
    private(set) var texts: [String] = []
    private(set) var lastVoice: String?
    private(set) var lastModel: String?

    // MARK: - Execute

    func execute(text: String, model: String, voice: String) async throws -> Data {
        texts.append(text)
        lastVoice = voice
        lastModel = model
        return try await executeHandler(text)
    }
}
