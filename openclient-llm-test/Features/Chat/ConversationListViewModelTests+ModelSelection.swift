//
//  ConversationListViewModelTests+ModelSelection.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension ConversationListViewModelTests {
    func test_send_defaultChangedAfterHistoryLoaded_newChatUsesNewlyAvailableModel() throws {
        // Given
        let previous = LLMModel(id: "previous")
        let preferred = LLMModel(id: "preferred")
        mockSettingsManager.setSelectedModelId(previous.id)
        sut.updateLoadedState(.init(availableModels: [previous]))
        var created: Conversation?
        sut.onNewConversation = { created = $0 }

        // When
        mockSettingsManager.setSelectedModelId(preferred.id)
        sut.send(.newConversationTapped)

        // Then
        let conversation = try XCTUnwrap(created)
        XCTAssertEqual(conversation.modelId, preferred.id)
        var chat = ChatViewModel.LoadedState(conversation: conversation, availableModels: [previous, preferred])
        chat.resolveSelection(preferred: mockSettingsManager.getSelectedModelId())
        XCTAssertEqual(chat.selectedModel, preferred)
    }

    func test_send_savedServerModelStillMissing_newChatFallsBackUsingCurrentCatalog() throws {
        // Given
        let previous = LLMModel(id: "previous")
        let first = LLMModel(id: "first")
        mockSettingsManager.setSelectedModelId("removed")
        sut.updateLoadedState(.init(availableModels: [previous]))
        var created: Conversation?
        sut.onNewConversation = { created = $0 }

        // When
        sut.send(.newConversationTapped)
        let conversation = try XCTUnwrap(created)
        var chat = ChatViewModel.LoadedState(conversation: conversation, availableModels: [first, previous])
        chat.resolveSelection(preferred: mockSettingsManager.getSelectedModelId())

        // Then
        XCTAssertEqual(chat.selectedModel, first)
        XCTAssertEqual(mockSettingsManager.getSelectedModelId(), "removed")
    }
}
