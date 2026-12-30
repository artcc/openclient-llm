//
//  ChatViewModelTests+ModelSelection.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension ChatViewModelTests {
    // MARK: - Tests — Model persistence

    func test_send_modelSelected_savesModelIdToSettings() async throws {
        // Given
        let models = [LLMModel(id: "gpt-4"), LLMModel(id: "llama3")]
        mockFetchModels.result = .success(models)
        sut.send(.viewAppeared)
        await sut.loadTask?.value

        // When
        sut.send(.modelSelected(models[1]))

        // Then
        XCTAssertEqual(mockSaveSelectedModel.savedModelId, "llama3")
    }

    func test_send_viewAppeared_restoresSavedModel() async throws {
        // Given
        let models = [LLMModel(id: "gpt-4"), LLMModel(id: "llama3")]
        mockFetchModels.result = .success(models)
        mockGetChatPreferences.selectedModelId = "llama3"

        // When
        sut.send(.viewAppeared)
        await sut.loadTask?.value

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.selectedModel?.id, "llama3")
    }

    func test_send_removedDeviceDefault_waitsForExplicitSelection() async {
        let server = LLMModel(id: "server")
        mockGetChatPreferences.requiresModelSelection = true
        mockFetchModels.result = .success([server])
        sut.send(.viewAppeared)
        await sut.loadTask?.value
        guard case .loaded(let state) = sut.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(state.availableModels, [server])
        XCTAssertNil(state.selectedModel)
        XCTAssertNil(sut.mcpDiscoveryTask)
        sut.send(.modelSelected(server))
        XCTAssertEqual(mockSaveSelectedModel.savedModelId, server.id)
    }

    func test_send_viewAppeared_withInvalidSavedModel_fallsBackToFirst() async throws {
        // Given
        let models = [LLMModel(id: "gpt-4"), LLMModel(id: "llama3")]
        mockFetchModels.result = .success(models)
        mockGetChatPreferences.selectedModelId = "deleted-model"

        // When
        sut.send(.viewAppeared)
        await sut.loadTask?.value

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.selectedModel?.id, "gpt-4")
    }
}
