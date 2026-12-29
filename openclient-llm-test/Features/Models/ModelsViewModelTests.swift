//
//  ModelsViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ModelsViewModelTests: XCTestCase {
    // MARK: - Properties

    private var sut: ModelsViewModel!
    private var mockFetchModels: MockFetchModelsUseCase!
    private var mockSettingsManager: MockSettingsManager!

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        mockFetchModels = MockFetchModelsUseCase()
        mockSettingsManager = MockSettingsManager()
        sut = ModelsViewModel(
            fetchModelsUseCase: mockFetchModels,
            preferences: .make(settings: mockSettingsManager)
        )
    }

    override func tearDown() async throws {
        sut = nil
        mockFetchModels = nil
        mockSettingsManager = nil

        try await super.tearDown()
    }

    // MARK: - Tests — Init

    func test_init_defaultState_isLoading() {
        // Then
        XCTAssertEqual(sut.state, .loading)
    }

    func test_selectedModelID_changedFromAnotherWindow_updatesWithoutRefreshingCatalog() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsManager(defaults: defaults, keychainManager: MockKeychainManager())
        settings.setSelectedModelId(LLMModel.appleDeviceID)
        let state = ModelsViewModel.LoadedState(models: [], selectedModelId: LLMModel.appleDeviceID)
        sut = ModelsViewModel(state: .loaded(state), fetchModelsUseCase: mockFetchModels,
            preferences: .make(settings: settings))

        settings.setSelectedModelId("server")
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertEqual(sut.selectedModelID, "server")
    }

    func test_refreshAsync_noServer_skipsDiscoveryAndKeepsMissingDeviceDefault() async {
        struct UnconfiguredServer: FetchModelsUseCaseProtocol {
            let isConfigured = false

            func execute() async throws -> [LLMModel] {
                XCTFail("Server discovery must be skipped when setup was deferred")
                return []
            }
        }
        let saved = LLMModel.deviceID(repoID: "Qwen/Qwen3-1.7B-MLX-4bit")
        mockSettingsManager.selectedModelId = saved
        sut = ModelsViewModel(fetchModelsUseCase: UnconfiguredServer(),
            preferences: .make(settings: mockSettingsManager))

        await sut.refreshAsync()
        sut.send(.modelTapped(LLMModel(id: LLMModel.appleDeviceID)))

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertFalse(state.isServerConfigured)
        XCTAssertFalse(sut.showsInitialProgress)
        XCTAssertNil(state.errorMessage)
        XCTAssertEqual(sut.selectedModelID, saved)
        XCTAssertEqual(mockSettingsManager.selectedModelId, saved)
    }

    // MARK: - Tests — capabilities

    func test_send_manualCapabilities_updatesSpecialistListsAndPersistsSelection() {
        let model = LLMModel(id: "model", capabilities: [.functionCalling])
        let server = "https://example.com/v1"
        sut = ModelsViewModel(
            state: .loaded(.init(models: [model], serverBaseURL: server)),
            fetchModelsUseCase: mockFetchModels,
            preferences: .make(settings: mockSettingsManager)
        )

        sut.send(.modelCapabilitiesChanged("model", [.vision, .imageGeneration], serverBaseURL: server))

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertEqual(state.visionModels.map(\.id), ["model"])
        XCTAssertEqual(state.imageGenerationModels.map(\.id), ["model"])
        XCTAssertEqual(mockSettingsManager.getModelCapabilityOverride(for: "model", serverBaseURL: server), [
            .vision, .imageGeneration
        ])
    }

    func test_send_automaticCapabilities_restoresDetectionAndRemovesSpecialistEligibility() {
        var model = LLMModel(id: "model", capabilities: [.functionCalling])
        model.capabilityOverride = [.vision, .imageGeneration]
        let server = "https://example.com/v1"
        mockSettingsManager.setModelCapabilityOverride(model.capabilityOverride, for: model.id, serverBaseURL: server)
        sut = ModelsViewModel(
            state: .loaded(.init(models: [model], serverBaseURL: server)),
            fetchModelsUseCase: mockFetchModels,
            preferences: .make(settings: mockSettingsManager)
        )

        sut.send(.modelCapabilitiesChanged("model", nil, serverBaseURL: server))

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertEqual(state.models.first?.capabilities, [.functionCalling])
        XCTAssertTrue(state.visionModels.isEmpty)
        XCTAssertTrue(state.imageGenerationModels.isEmpty)
        XCTAssertNil(mockSettingsManager.getModelCapabilityOverride(for: "model", serverBaseURL: server))
    }

    func test_send_savedDetailFromAnotherServer_preservesCurrentCatalog() {
        let model = LLMModel(id: "model")
        let originalServer = "https://first.example/v1"
        let currentServer = "https://second.example/v1"
        sut = ModelsViewModel(
            state: .loaded(.init(models: [model], serverBaseURL: currentServer)),
            fetchModelsUseCase: mockFetchModels,
            preferences: .make(settings: mockSettingsManager)
        )

        sut.send(.modelCapabilitiesChanged("model", [.vision], serverBaseURL: originalServer))

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertEqual(state.models, [model])
        XCTAssertEqual(
            mockSettingsManager.getModelCapabilityOverride(for: "model", serverBaseURL: originalServer), [.vision]
        )
        XCTAssertNil(mockSettingsManager.getModelCapabilityOverride(for: "model", serverBaseURL: currentServer))
    }

    // MARK: - Tests — Realtime selection

    func test_refreshAsync_unavailableRealtimeDefault_selectsFirstAvailableRealtimeModel() async {
        let chat = LLMModel(id: "chat")
        let realtime = LLMModel(id: "live", mode: .realtime)
        mockSettingsManager.selectedRealtimeModelId = chat.id
        mockFetchModels.result = .success([chat, realtime, LLMModel(id: "other-live", mode: .realtime)])
        sut = ModelsViewModel(
            state: .loaded(.init()), fetchModelsUseCase: mockFetchModels,
            preferences: .make(settings: mockSettingsManager)
        )

        await sut.refreshAsync()

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertEqual(state.selectedRealtimeModelId, realtime.id)
        XCTAssertEqual(mockSettingsManager.selectedRealtimeModelId, realtime.id)
    }

    func test_send_realtimeModelTapped_restoresIndependentSelectionOnRefresh() async {
        let model = LLMModel(id: "second", mode: .realtime)
        let models = [
            LLMModel(id: "first", mode: .realtime), model, LLMModel(id: "speech", mode: .audioSpeech)
        ]
        mockFetchModels.result = .success(models)
        mockSettingsManager.selectedModelId = "chat"
        sut = ModelsViewModel(
            state: .loaded(.init(models: models)),
            fetchModelsUseCase: mockFetchModels,
            preferences: .make(settings: mockSettingsManager)
        )

        sut.send(.realtimeModelTapped(model))
        await sut.refreshAsync()

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertEqual(state.selectedRealtimeModelId, model.id)
        XCTAssertEqual(mockSettingsManager.selectedRealtimeModelId, model.id)
        XCTAssertEqual(state.selectedModelId, "chat")
        XCTAssertEqual(state.selectedTTSModelId, "speech")
        XCTAssertEqual(state.selectedSTTModelId, LLMModel.appleSpeechRecognition.id)
    }

    // MARK: - Tests — viewAppeared

    func test_send_viewAppeared_withModels_setsLoadedState() async throws {
        // Given
        let models = [LLMModel(id: "gpt-4"), LLMModel(id: "llama3")]
        mockFetchModels.result = .success(models)

        // When
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.models.count, 3) // 2 chat models + Apple STT sentinel
        XCTAssertNil(loadedState.errorMessage)
    }

    func test_send_viewAppeared_withError_setsErrorMessage() async throws {
        // Given
        mockFetchModels.result = .failure(APIError.serverUnreachable)

        // When
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.models.isEmpty)
        XCTAssertNotNil(loadedState.errorMessage)
    }

    func test_send_viewAppeared_repeatedly_fetchesModelsOnce() async throws {
        // Given
        var executeCount = 0
        mockFetchModels.onExecute = { executeCount += 1 }

        // When
        sut.send(.viewAppeared)
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        XCTAssertEqual(executeCount, 1)
    }

    // MARK: - Tests — refreshTapped

    func test_send_refreshTapped_keepsCurrentModelsVisibleUntilReloadCompletes() async {
        // Given
        mockFetchModels.result = .success([LLMModel(id: "gpt-4")])
        sut.send(.viewAppeared)
        XCTAssertTrue(sut.isLoadingModels)
        XCTAssertTrue(sut.showsInitialProgress)
        await sut.refreshAsync()
        XCTAssertFalse(sut.isLoadingModels)
        XCTAssertFalse(sut.showsInitialProgress)
        guard case .loaded(let initial) = sut.state else { return XCTFail("Expected initial catalog") }

        let updatedModels = [LLMModel(id: "gpt-4"), LLMModel(id: "claude-3")]
        mockFetchModels.result = .success(updatedModels)

        // When
        sut.send(.refreshTapped)
        XCTAssertTrue(sut.isLoadingModels)
        XCTAssertFalse(sut.showsInitialProgress)
        guard case .loaded(let refreshing) = sut.state else { return XCTFail("Expected visible catalog") }
        XCTAssertEqual(refreshing.models, initial.models)
        await sut.refreshAsync()

        // Then
        XCTAssertFalse(sut.isLoadingModels)
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Expected updated catalog") }
        XCTAssertEqual(loaded.models.filter { !$0.isAppleNative }, updatedModels)
    }

    func test_refreshAsync_serverFailure_stopsLoadingAndPreservesCurrentModels() async {
        let models = [LLMModel(id: "chat")]
        sut = ModelsViewModel(
            state: .loaded(.init(models: models)),
            fetchModelsUseCase: mockFetchModels,
            preferences: .make(settings: mockSettingsManager)
        )
        mockFetchModels.result = .failure(APIError.serverUnreachable)

        await sut.refreshAsync()

        XCTAssertFalse(sut.isLoadingModels)
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Expected previous catalog") }
        XCTAssertEqual(loaded.models, models)
        XCTAssertNotNil(loaded.errorMessage)
    }

    // MARK: - Tests — modelTapped

    func test_send_modelTapped_updatesSelectedModelId() async throws {
        // Given
        let models = [LLMModel(id: "gpt-4"), LLMModel(id: "llama3")]
        mockFetchModels.result = .success(models)
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // When
        sut.send(.modelTapped(models[0]))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.selectedModelId, "gpt-4")
    }

    func test_send_modelTapped_persistsSelection() async throws {
        // Given
        let models = [LLMModel(id: "gpt-4")]
        mockFetchModels.result = .success(models)
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // When
        sut.send(.modelTapped(models[0]))

        // Then
        XCTAssertEqual(mockSettingsManager.selectedModelId, "gpt-4")
    }

    func test_send_viewAppeared_loadsSelectedModelId() async throws {
        // Given
        mockSettingsManager.selectedModelId = "llama3"
        let models = [LLMModel(id: "gpt-4"), LLMModel(id: "llama3")]
        mockFetchModels.result = .success(models)

        // When
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.selectedModelId, "llama3")
    }
}
