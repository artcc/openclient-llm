//
//  ChatViewModelTests+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

// MARK: - Tests — LiteLLM Skills

@MainActor
extension ChatViewModelTests {
    func test_sendMessage_withSkillGeneratedFilesEvent_appendsAttachments() async throws {
        // Given
        let mockAgent = MockAgentStreamUseCase()
        let pngData = Data([0x89, 0x50, 0x4E, 0x47])
        mockAgent.events = [
            .token("Done"),
            .skillGeneratedFiles([
                SkillGeneratedFile(
                    name: "chart.png",
                    mimeType: "image/png",
                    contentBase64: pngData.base64EncodedString()
                )
            ])
        ]
        let background = MockStreamingBackgroundUseCase()
        let modelWithFunctionCalling = LLMModel(id: "gpt-4", capabilities: [.functionCalling])
        mockFetchModels.result = .success([modelWithFunctionCalling])

        let sutWithAgent = ChatViewModel(
            fetchModelsUseCase: mockFetchModels,
            streamMessageUseCase: mockStreamMessage,
            agentStreamUseCase: mockAgent,
            saveConversationUseCase: mockSaveConversation,
            exportConversationUseCase: mockExportConversation,
            branchConversationUseCase: mockBranchConversation,
            getChatPreferencesUseCase: mockGetChatPreferences,
            fetchMCPToolsUseCase: MockFetchMCPToolsUseCase(),
            getConversationStartersUseCase: mockGetConversationStarters,
            streamingBackgroundUseCase: background,
            notifyStreamingCompletedUseCase: MockNotifyStreamingCompletedUseCase()
        )

        sutWithAgent.send(.viewAppeared)
        await waitUntil {
            if case .loaded = sutWithAgent.state { return true }
            return false
        }

        sutWithAgent.send(.inputChanged("make a chart"))
        let completed = expectation(description: "Background task completed")
        background.onEnd = { _ in completed.fulfill() }

        // When
        sutWithAgent.send(.sendTapped)
        await fulfillment(of: [completed], timeout: 1)

        // Then
        guard case .loaded(let loadedState) = sutWithAgent.state else {
            XCTFail("Expected loaded state")
            return
        }
        let assistantMessage = try XCTUnwrap(loadedState.messages.last(where: { $0.role == .assistant }))
        let attachment = try XCTUnwrap(assistantMessage.attachments.first)
        XCTAssertEqual(attachment.fileName, "chart.png")
        XCTAssertEqual(attachment.mimeType, "image/png")
        XCTAssertEqual(attachment.type, .image)
        XCTAssertEqual(attachment.transientData, pngData)
    }

    func test_sendMessage_withNonImageSkillFile_appendsPdfAttachment() async throws {
        // Given
        let mockAgent = MockAgentStreamUseCase()
        let csvData = Data("a,b\n1,2\n".utf8)
        mockAgent.events = [
            .token("Done"),
            .skillGeneratedFiles([
                SkillGeneratedFile(
                    name: "report.csv",
                    mimeType: "text/csv",
                    contentBase64: csvData.base64EncodedString()
                )
            ])
        ]
        let background = MockStreamingBackgroundUseCase()
        let modelWithFunctionCalling = LLMModel(id: "gpt-4", capabilities: [.functionCalling])
        mockFetchModels.result = .success([modelWithFunctionCalling])

        let sutWithAgent = ChatViewModel(
            fetchModelsUseCase: mockFetchModels,
            streamMessageUseCase: mockStreamMessage,
            agentStreamUseCase: mockAgent,
            saveConversationUseCase: mockSaveConversation,
            exportConversationUseCase: mockExportConversation,
            branchConversationUseCase: mockBranchConversation,
            getChatPreferencesUseCase: mockGetChatPreferences,
            fetchMCPToolsUseCase: MockFetchMCPToolsUseCase(),
            getConversationStartersUseCase: mockGetConversationStarters,
            streamingBackgroundUseCase: background,
            notifyStreamingCompletedUseCase: MockNotifyStreamingCompletedUseCase()
        )

        sutWithAgent.send(.viewAppeared)
        await waitUntil {
            if case .loaded = sutWithAgent.state { return true }
            return false
        }

        sutWithAgent.send(.inputChanged("make a report"))
        let completed = expectation(description: "Background task completed")
        background.onEnd = { _ in completed.fulfill() }

        // When
        sutWithAgent.send(.sendTapped)
        await fulfillment(of: [completed], timeout: 1)

        // Then
        guard case .loaded(let loadedState) = sutWithAgent.state else {
            XCTFail("Expected loaded state")
            return
        }
        let assistantMessage = try XCTUnwrap(loadedState.messages.last(where: { $0.role == .assistant }))
        let attachment = try XCTUnwrap(assistantMessage.attachments.first)
        XCTAssertEqual(attachment.fileName, "report.csv")
        XCTAssertEqual(attachment.type, .pdf)
    }

    func test_performStreaming_withGeneratedFilesChunk_appendsAttachments() async throws {
        // Given
        let pngData = Data([0x89, 0x50, 0x4E, 0x47])
        mockStreamMessage.chunks = [
            .token("Done"),
            .generatedFiles([
                SkillGeneratedFile(
                    name: "chart.png",
                    mimeType: "image/png",
                    contentBase64: pngData.base64EncodedString()
                )
            ])
        ]
        let background = MockStreamingBackgroundUseCase()
        mockFetchModels.result = .success([LLMModel(id: "llama3")])

        let sutWithStream = ChatViewModel(
            fetchModelsUseCase: mockFetchModels,
            streamMessageUseCase: mockStreamMessage,
            saveConversationUseCase: mockSaveConversation,
            exportConversationUseCase: mockExportConversation,
            branchConversationUseCase: mockBranchConversation,
            getChatPreferencesUseCase: mockGetChatPreferences,
            fetchMCPToolsUseCase: MockFetchMCPToolsUseCase(),
            getConversationStartersUseCase: mockGetConversationStarters,
            streamingBackgroundUseCase: background,
            notifyStreamingCompletedUseCase: MockNotifyStreamingCompletedUseCase()
        )

        sutWithStream.send(.viewAppeared)
        await waitUntil {
            if case .loaded = sutWithStream.state { return true }
            return false
        }

        sutWithStream.send(.inputChanged("make a chart"))
        let completed = expectation(description: "Background task completed")
        background.onEnd = { _ in completed.fulfill() }

        // When
        sutWithStream.send(.sendTapped)
        await fulfillment(of: [completed], timeout: 1)

        // Then
        guard case .loaded(let loadedState) = sutWithStream.state else {
            XCTFail("Expected loaded state")
            return
        }
        let assistantMessage = try XCTUnwrap(loadedState.messages.last(where: { $0.role == .assistant }))
        let attachment = try XCTUnwrap(assistantMessage.attachments.first)
        XCTAssertEqual(attachment.fileName, "chart.png")
        XCTAssertEqual(attachment.transientData, pngData)
    }

    func test_makeChatRepository_withEnabledSkillIds_configuresRepository() async throws {
        // Given
        let settings = MockSettingsManager()
        settings.enabledSkillIds = ["litellm_skill_a", "litellm_skill_b"]
        let sutWithSettings = ChatViewModel(fetchModelsUseCase: mockFetchModels, settingsManager: settings)

        sutWithSettings.send(.viewAppeared)
        await waitUntil {
            if case .loaded = sutWithSettings.state { return true }
            return false
        }

        // When
        let repository = sutWithSettings.makeChatRepository(chatID: UUID())

        // Then
        XCTAssertEqual(repository.enabledSkillIds, ["litellm_skill_a", "litellm_skill_b"])
        XCTAssertNotNil(repository.skillContainer)
        XCTAssertEqual(repository.skillContainer?.skills.map(\.skillId), ["litellm_skill_a", "litellm_skill_b"])
    }
}
