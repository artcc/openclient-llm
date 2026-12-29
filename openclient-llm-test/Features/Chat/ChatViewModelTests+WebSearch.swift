//
//  ChatViewModelTests+WebSearch.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 05/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

// MARK: - Tests — Web Search

@MainActor
extension ChatViewModelTests {
    func test_send_serverChatSearchConfiguredWhileOpen_updatesControlAndRegistry() async throws {
        let settings = MockSettingsManager()
        settings.webSearchToolName = ""
        let chat = try makeDeviceChat(DeviceInventory(), settings: settings)
        mockFetchModels.result = .success([LLMModel(id: "server", capabilities: [.functionCalling])])
        chat.send(.viewAppeared)
        await chat.loadTask?.value

        settings.webSearchToolName = "search"
        NotificationCenter.default.post(name: .builtInToolSettingsDidChange, object: nil)
        await waitUntil {
            guard case .loaded(let state) = chat.state else { return false }
            return state.isWebSearchToolConfigured
        }
        chat.send(.webSearchToggled)

        guard case .loaded(let state) = chat.state else { return XCTFail("Missing chat") }
        XCTAssertTrue(ChatInputBarState(loadedState: state).isWebSearchEnabled)
        XCTAssertTrue(chat.agentToolDefinitions(for: state).contains { $0.function.name == "web_search" })
    }

    func test_send_savedSearchWithoutConfiguredTool_omitsDefinitionAndGuidance() async throws {
        let settings = MockSettingsManager()
        settings.webSearchToolName = ""
        mockGetChatPreferences.isWebSearchEnabled = true
        mockFetchModels.result = .success([LLMModel(id: "server", capabilities: [.functionCalling])])
        let agent = MockAgentStreamUseCase()
        agent.events = [.token("Answer"), .completed]
        let chat = try makeDeviceChat(DeviceInventory(), settings: settings, agent: agent)
        chat.send(.viewAppeared)
        await chat.loadTask?.value

        chat.send(.inputChanged("Hello"))
        chat.send(.sendTapped)
        await chat.streamTask?.value

        let prompt = try XCTUnwrap(agent.receivedMessages.first?.first?.content)
        XCTAssertFalse(prompt.contains("web_search"))
        XCTAssertFalse(agent.receivedToolNames.contains("web_search"))
    }

    func test_send_webSearchToggled_flipsIsWebSearchEnabled() async throws {
        // Given
        mockFetchModels.result = .success([LLMModel(id: "gpt-4", capabilities: [.functionCalling])])
        mockGetChatPreferences.webSearchToolName = "brave-search"
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        guard case .loaded(let before) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(before.isWebSearchEnabled)

        // When
        sut.send(.webSearchToggled)

        // Then
        guard case .loaded(let after) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(after.isWebSearchEnabled)
    }

    func test_send_webSearchToggled_twice_returnsFalse() async throws {
        // Given
        mockFetchModels.result = .success([LLMModel(id: "gpt-4")])
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // When
        sut.send(.webSearchToggled)
        sut.send(.webSearchToggled)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.isWebSearchEnabled)
    }

    func test_send_webSearchToggled_withoutCompatibleModelOrTool_doesNothing() async throws {
        // Given
        mockFetchModels.result = .success([LLMModel(id: "gpt-4")])
        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // When
        sut.send(.webSearchToggled)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.isWebSearchEnabled)
    }

    func test_send_sendTapped_withWebSearchEnabled_noCapabilities_usesRegularStreaming() async throws {
        // Given — default model has no capabilities, so web search enabled falls through to regular streaming
        mockFetchModels.result = .success([LLMModel(id: "gpt-4")])
        mockStreamMessage.chunks = [.token("Regular answer.")]

        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        sut.send(.webSearchToggled)
        sut.send(.inputChanged("Tell me about Swift 6"))
        sut.send(.sendTapped)
        try await Task.sleep(for: .milliseconds(300))

        // Then — web search use case NOT called (model has no capabilities)
        XCTAssertEqual(mockWebSearch.executeCallCount, 0)

        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        let assistantMessage = loadedState.messages.last
        XCTAssertEqual(assistantMessage?.role, .assistant)
        XCTAssertEqual(assistantMessage?.content, "Regular answer.")
    }

    func test_send_sendTapped_withWebSearchDisabled_doesNotCallWebSearch() async throws {
        // Given
        mockFetchModels.result = .success([LLMModel(id: "gpt-4")])
        mockStreamMessage.chunks = [.token("Hello")]

        sut.send(.viewAppeared)
        try await Task.sleep(for: .milliseconds(100))

        // Web search is disabled by default
        sut.send(.inputChanged("Hello"))
        sut.send(.sendTapped)
        try await Task.sleep(for: .milliseconds(200))

        // Then
        XCTAssertEqual(mockWebSearch.executeCallCount, 0)

        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        let assistantMessage = loadedState.messages.last
        XCTAssertNil(assistantMessage?.webSearchResults)
    }

    func test_send_sendTapped_withWebSearchEnabled_functionCallingModel_usesAgent() async throws {
        // Given — model WITH functionCalling → agent mode when web search ON
        let mockAgent = MockAgentStreamUseCase()
        mockAgent.events = [.token("Agent answer.")]
        let modelWithFC = LLMModel(id: "gpt-4", capabilities: [.functionCalling])
        mockFetchModels.result = .success([modelWithFC])
        let settings = MockSettingsManager()
        mockGetChatPreferences.webSearchToolName = settings.webSearchToolName

        let sutWithAgent = ChatViewModel(
            manageChatDraftsUseCase: try makeDraftsUseCase(),
            fetchModelsUseCase: mockFetchModels,
            streamMessageUseCase: mockStreamMessage,
            agentStreamUseCase: mockAgent,
            webSearchUseCase: mockWebSearch,
            saveConversationUseCase: mockSaveConversation,
            exportConversationUseCase: mockExportConversation,
            branchConversationUseCase: mockBranchConversation,
            getChatPreferencesUseCase: mockGetChatPreferences,
            setWebSearchEnabledUseCase: mockSetWebSearchEnabled,
            fetchMCPToolsUseCase: mockFetchMCPTools,
            preferences: .make(settings: settings),
            getUserProfileContextUseCase: mockGetUserProfileContext,
            getMemoryContextUseCase: mockGetMemoryContext,
            getConversationStartersUseCase: mockGetConversationStarters,
            streamingBackgroundUseCase: MockStreamingBackgroundUseCase(),
            notifyStreamingCompletedUseCase: MockNotifyStreamingCompletedUseCase()
        )

        sutWithAgent.send(.viewAppeared)
        let load = try XCTUnwrap(sutWithAgent.loadTask)
        await load.value

        sutWithAgent.send(.webSearchToggled)
        sutWithAgent.send(.inputChanged("What is the weather?"))
        sutWithAgent.send(.sendTapped)
        let stream = try XCTUnwrap(sutWithAgent.streamTask)
        await stream.value

        // Then — agent use case used, webSearch use case NOT called directly
        guard case .loaded(let loadedState) = sutWithAgent.state else {
            XCTFail("Expected loaded state")
            return
        }
        let assistantMessage = loadedState.messages.last
        XCTAssertTrue(mockAgent.receivedToolNames.contains("web_search"))
        XCTAssertEqual(assistantMessage?.content, "Agent answer.")
        XCTAssertEqual(mockWebSearch.executeCallCount, 0)
        XCTAssertFalse(loadedState.isStreaming)
    }
}
