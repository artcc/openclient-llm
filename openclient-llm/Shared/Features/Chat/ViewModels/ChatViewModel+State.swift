//
//  ChatViewModel+State.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 10/09/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel {
    enum State: Equatable {
        case loading
        case loaded(LoadedState)
    }

    struct LoadedState: Equatable {
        var conversation: Conversation?
        var messages: [ChatMessage] = []
        var inputText: String = ""
        var inputRevision = 0
        var isStreaming: Bool = false
        var responseRevision = 0
        var streamingRevision = 0
        var selectedModel: LLMModel?
        var availableModels: [LLMModel] = []
        var modelCatalogScope: String?
        var conversationStarters: [ConversationStarter] = []
        var errorMessage: String?
        var systemPrompt: String = ""
        var pendingAttachments: [ChatMessage.Attachment] = []
        var isPreparingAttachment: Bool = false
        var pendingSessionId: UUID = UUID()
        var modelParameters: ModelParameters = .default
        var contextWindowTokens: Int?
        var modelConfiguration: ChatModelConfiguration {
            ChatModelConfiguration(parameters: modelParameters, contextWindowTokens: contextWindowTokens)
        }
        var contextUsage: ContextUsage?
        var speechPlayback: ChatSpeechPlayback = .idle
        var isSpeaking: Bool { speechPlayback != .idle }
        var speakingMessageId: UUID? { speechPlayback.messageID }
        var isRecording: Bool = false
        var isStartingRecording: Bool = false
        var recordingDuration: TimeInterval = 0
        var isTranscribing: Bool = false
        var showTokenUsage: Bool = true
        var ttsModelId: String?
        var transcriptionModelId: String?
        var exportedData: Data?
        var branchedConversation: Conversation?
        var isWebSearchEnabled: Bool = false
        var isWebSearchToolConfigured: Bool = false
        var isBuiltInWebSearchEnabled: Bool = true
        var isSearchingWeb: Bool = false
        var activeToolCallIds: Set<String> = []
        var activeToolNamesById: [String: String] = [:]
        var imageToolModelNames: [String: String] = [:]
        var isMCPSupported: Bool = false
        var availableMCPTools: [MCPToolInfo] = []
        var availableMCPServers: [MCPServerInfo] = []
        var failedMCPServerIds: Set<String> = []
        var enabledMCPToolIds: Set<String> = []
        var mcpToolPermissions: [String: MCPToolPermission] = [:]
        var mcpDiscoveryScope: String?
        var mcpDiscoveryRevision: Int = 0
        var isLoadingMCPTools: Bool = false
        var mcpToolsError: String?

        var canRetryInterruptedResponse: Bool {
            selectedModel != nil && !isStreaming && !isPreparingAttachment
                && !isStartingRecording && !isRecording && !isTranscribing
        }
    }

    func loadConversation(_ conversation: Conversation) {
        flushDraft()
        cancelRecording()
        cancelAttachmentPreparation()
        cancelActiveStreaming()
        initialFolderID = nil
        guard case .loaded(var loadedState) = state else {
            pendingConversation = conversation
            return
        }
        persistenceBase = conversation
        if loadedState.chatID != conversation.id {
            cancelSpeech(in: &loadedState)
        }
        loadedState.conversation = conversation
        loadedState.messages = conversation.messages
        cancelSpeechIfSourceChanged(in: &loadedState)
        loadedState.systemPrompt = conversation.systemPrompt
        loadedState.modelParameters = conversation.modelParameters
        loadedState.contextWindowTokens = conversation.contextWindowTokens
        let selectedModel = loadedState.availableModels.first(where: { $0.id == conversation.modelId })
            ?? loadedState.selectedModel
        loadedState.selectedModel = selectedModel
        loadedState.pendingAttachments = []
        loadedState.inputText = ""
        loadedState.errorMessage = nil
        restoreDraft(in: &loadedState)
        loadedState.inputRevision += 1
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
    }
}
