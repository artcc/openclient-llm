//
//  FetchModelsUseCaseTests+ServerIdentity.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension FetchModelsUseCaseTests {
    func test_execute_reservedAndAlreadyEscapedServerIDs_remainDistinctAcrossRefreshes() async throws {
        let repository = MockModelsRepository()
        let settings = MockSettingsManager()
        let sut = FetchModelsUseCase(repository: repository, settingsManager: settings)
        let apple = LLMModel.appleDeviceID
        let mlx = LLMModel.deviceID(repoID: "Qwen/Qwen3-1.7B-MLX-4bit")
        let ordinary = ["gpt-4", "~model", "openclient:server:example", "provider/\(apple)"]
        let wireIDs = [apple, mlx, "openclient:device:future", "~" + apple, "~~" + apple] + ordinary
        repository.fetchModelsResult = .success(wireIDs.map { LLMModel(id: $0) })
        repository.fetchModelInfoResult = .success([LLMModel(id: apple, capabilities: [.vision])])

        let models = try await sut.execute()
        let server = try XCTUnwrap(models.first)
        settings.setModelCapabilityOverride([.text], for: server.id, serverBaseURL: settings.serverBaseURL)
        repository.fetchModelsResult = .success(wireIDs.reversed().map { LLMModel(id: $0) })
        let refreshed = try await sut.execute()

        XCTAssertEqual(models.map(\.displayName), wireIDs)
        XCTAssertEqual(Set(models.map(\.id)).count, wireIDs.count)
        XCTAssertEqual(models.suffix(ordinary.count).map(\.id), ordinary)
        XCTAssertTrue(models.allSatisfy { !$0.isOnDevice && !LLMModel.isDeviceID($0.id) && $0.isChatChoice })
        XCTAssertEqual(refreshed.map(\.id), models.reversed().map(\.id))
        XCTAssertEqual(refreshed.last?.detectedCapabilities, [.vision])
        XCTAssertEqual(refreshed.last?.capabilities, [.text])
        XCTAssertTrue(refreshed.dropLast().allSatisfy { $0.capabilityOverride == nil })
    }

    func test_resolveSelection_collidingServerModel_neverSubstitutesForMissingDevice() async throws {
        let device = LLMModel.appleDeviceModel(contextSize: 4_096)
        let repository = MockModelsRepository()
        repository.fetchModelsResult = .success([LLMModel(id: "other"), LLMModel(id: device.id)])
        let catalog = try await FetchModelsUseCase(repository: repository, settingsManager: MockSettingsManager())
            .execute()
        let server = try XCTUnwrap(catalog.first { $0.displayName == device.id })
        var state = ChatViewModel.LoadedState(conversation: Conversation(modelId: device.id), availableModels: catalog)

        state.resolveSelection(preferred: server.id)
        XCTAssertNil(state.selectedModel)
        XCTAssertEqual(state.unavailableDeviceID, device.id)

        state.availableModels.append(device)
        state.resolveSelection(preferred: server.id)
        XCTAssertEqual(state.selectedModel, device)

        state.conversation?.modelId = server.id
        state.resolveSelection(preferred: device.id)
        XCTAssertEqual(state.selectedModel, server)
        XCTAssertFalse(state.isDeviceChat)
    }

    func test_execute_reservedAudioIDs_preservesOriginalIDsInSpeechAndTranscriptionRequests() async throws {
        let repository = MockModelsRepository()
        let speech = LLMModel(id: "openclient:device:speech", mode: .audioSpeech)
        let transcription = LLMModel(id: "openclient:device:transcription", mode: .audioTranscription)
        repository.fetchModelsResult = .success([speech, transcription])
        repository.fetchModelInfoResult = .success([speech, transcription])
        let models = try await FetchModelsUseCase(repository: repository, settingsManager: MockSettingsManager())
            .execute()
        let speechID = try XCTUnwrap(models.first { $0.mode == .audioSpeech }?.id)
        let transcriptionID = try XCTUnwrap(models.first { $0.mode == .audioTranscription }?.id)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockMultipartURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = APIClient(session: session, serverBaseURL: "https://example.invalid", apiKey: "")
        let data = try await TextToSpeechRepository(apiClient: client)
            .synthesize(text: "Hello", model: speechID, voice: "alloy")
        let request = try JSONDecoder().decode(MockMultipartURLProtocol.CapturedRequest.self, from: data)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: request.body)["model"], speech.id)

        let api = MockAPIClient()
        api.multipartResult = AudioTranscriptionResponse(text: "Hello")
        _ = try await AudioTranscriptionRepository(apiClient: api)
            .transcribe(audioData: Data([1]), model: transcriptionID, language: nil, fileName: "audio.m4a")
        XCTAssertEqual(api.lastMultipartFields?["model"], transcription.id)
    }
}
