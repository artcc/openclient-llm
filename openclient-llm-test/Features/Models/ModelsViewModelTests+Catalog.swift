//
//  ModelsViewModelTests+Catalog.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation
import XCTest
@testable import openclient_llm

extension ModelsViewModelTests {
    func test_viewAppeared_slowServer_revealsDeviceModelsAndKeepsSelectionWhenCatalogArrives() async {
        struct PendingFetch: FetchModelsUseCaseProtocol {
            let gate: TestAsyncGate

            func execute() async throws -> [LLMModel] {
                await gate.wait()
                return [LLMModel(id: "server-chat")]
            }
        }

        let gate = TestAsyncGate()
        let device = LLMModel.appleDeviceModel(contextSize: 4_096)
        let inventory = DeviceInventory()
        inventory.readyModels = [device]
        let sut = ModelsViewModel(
            fetchModelsUseCase: PendingFetch(gate: gate),
            preferences: .make(settings: MockSettingsManager()),
            manageDeviceModelsUseCase: ManageDeviceModelsUseCase(manager: inventory),
            initialProgressLimit: .zero
        )
        let revealed = expectation(description: "Initial progress ends before the server responds")
        withObservationTracking {
            XCTAssertTrue(sut.showsInitialProgress)
        } onChange: {
            revealed.fulfill()
        }

        sut.send(.viewAppeared)
        await fulfillment(of: [revealed], timeout: 2)
        XCTAssertFalse(sut.showsInitialProgress)
        XCTAssertEqual(sut.state, .loading)
        XCTAssertTrue(sut.isLoadingModels)
        sut.send(.modelTapped(device))
        XCTAssertEqual(sut.selectedModelID, device.id)

        await gate.open()
        await sut.refreshAsync()
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Expected server catalog") }
        XCTAssertTrue(loaded.models.contains { $0.id == "server-chat" })
        XCTAssertEqual(loaded.selectedModelId, device.id)
        XCTAssertFalse(sut.showsInitialProgress)
    }

    func test_refreshAsync_credentialsChangeAtSameURL_discardsOldCatalogAndAudioDefaults() async {
        // Given
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.test"
        settings.selectedTTSModelId = "speech"
        settings.selectedSTTModelId = "transcription"
        settings.selectedRealtimeModelId = "live"
        let stale = [LLMModel(id: "old-speech", mode: .audioSpeech), LLMModel(id: "old-live", mode: .realtime)]
        let current = LLMModel(id: "transcription", mode: .audioTranscription)
        let fetch = RotatingCredentialsFetch(settings: settings, initial: .success(stale), current: [current])
        let sut = makeCatalogViewModel(settings: settings, fetch: fetch)

        // When
        await sut.refreshAsync()

        // Then
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Expected the current catalog") }
        XCTAssertEqual(loaded.models.filter { !$0.isAppleNative }, [current])
        XCTAssertEqual(settings.selectedTTSModelId, "speech")
        XCTAssertEqual(settings.selectedSTTModelId, "transcription")
        XCTAssertEqual(settings.selectedRealtimeModelId, "live")
        XCTAssertFalse(sut.isLoadingModels)
    }

    func test_refreshAsync_credentialsChangeBeforeFailure_ignoresOldErrorAndLoadsCurrentCatalog() async {
        // Given
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.test"
        let current = LLMModel(id: "current")
        let fetch = RotatingCredentialsFetch(
            settings: settings, initial: .failure(APIError.serverUnreachable), current: [current]
        )
        let sut = makeCatalogViewModel(settings: settings, fetch: fetch)

        // When
        await sut.refreshAsync()

        // Then
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Expected the current catalog") }
        XCTAssertEqual(loaded.models.filter { !$0.isAppleNative }, [current])
        XCTAssertNil(loaded.errorMessage)
        XCTAssertFalse(sut.isLoadingModels)
    }

    func test_refreshAsync_newCredentialsFailAtSameURL_doesNotRestorePreviousCatalog() async {
        // Given
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.test"
        let fetch = MockFetchModelsUseCase()
        fetch.result = .success([LLMModel(id: "previous")])
        let sut = makeCatalogViewModel(settings: settings, fetch: fetch)
        await sut.refreshAsync()
        guard case .loaded(let previous) = sut.state else { return XCTFail("Expected the initial catalog") }
        XCTAssertTrue(previous.models.contains { $0.id == "previous" })

        // When
        settings.setAPIKey("replacement")
        fetch.result = .failure(APIError.serverUnreachable)
        await sut.refreshAsync()

        // Then
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Expected a failed refresh") }
        XCTAssertTrue(loaded.models.isEmpty)
        XCTAssertNotNil(loaded.errorMessage)
        XCTAssertFalse(sut.isLoadingModels)
    }

    func test_refreshAsync_unavailableScope_doesNotPublishModelsOrRestoreAudio() async {
        // Given
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.test"
        settings.mcpAuthorizationScope = ""
        let fetch = MockFetchModelsUseCase()
        fetch.result = .success([LLMModel(id: "speech", mode: .audioSpeech)])
        let sut = makeCatalogViewModel(settings: settings, fetch: fetch)

        // When
        await sut.refreshAsync()

        // Then
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Expected a failed refresh") }
        XCTAssertTrue(loaded.models.isEmpty)
        XCTAssertNotNil(loaded.errorMessage)
        XCTAssertNil(settings.selectedTTSModelId)
        XCTAssertNil(settings.selectedSTTModelId)
        XCTAssertFalse(sut.isLoadingModels)
    }

    func test_refreshAsync_credentialsChangeAgainDuringRetry_stopsWithoutPublishingEitherCatalog() async {
        // Given
        let settings = MockSettingsManager()
        settings.serverBaseURL = "https://example.test"
        let models = [LLMModel(id: "old-live", mode: .realtime)]
        let fetch = RotatingCredentialsFetch(
            settings: settings, initial: .success(models), current: models, rotateOnRetry: true
        )
        let sut = makeCatalogViewModel(settings: settings, fetch: fetch)

        // When
        await sut.refreshAsync()

        // Then
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Expected a failed refresh") }
        XCTAssertTrue(loaded.models.isEmpty)
        XCTAssertNotNil(loaded.errorMessage)
        XCTAssertNil(settings.selectedRealtimeModelId)
        XCTAssertFalse(sut.isLoadingModels)
    }

    private func makeCatalogViewModel(
        settings: MockSettingsManager, fetch: FetchModelsUseCaseProtocol
    ) -> ModelsViewModel {
        ModelsViewModel(
            fetchModelsUseCase: fetch,
            preferences: .make(settings: settings),
            manageDeviceModelsUseCase: ManageDeviceModelsUseCase(manager: DeviceInventory())
        )
    }
}

@MainActor
private struct RotatingCredentialsFetch: FetchModelsUseCaseProtocol {
    let settings: MockSettingsManager
    let initial: Result<[LLMModel], Error>
    let current: [LLMModel]
    var rotateOnRetry = false

    func execute() async throws -> [LLMModel] {
        // Rotate before returning, without delivering a configuration notification.
        if settings.apiKey.isEmpty {
            settings.setAPIKey("replacement")
            return try initial.get()
        }
        if rotateOnRetry { settings.setAPIKey("second-replacement") }
        return current
    }
}
