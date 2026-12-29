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
        var chatID: UUID { conversation?.id ?? pendingSessionId }
        var conversation: Conversation?
        var messages: [ChatMessage] = []
        var inputText: String = ""
        var inputRevision = 0
        var submittedDraft: SubmittedDraft?
        var rejectedEdit: RejectedEdit?
        var isStreaming: Bool = false {
            didSet { if !isStreaming { provisionalAgentReplyID = nil } }
        }
        var provisionalAgentReplyID: UUID?
        var responseRevision = 0
        var streamingRevision = 0
        var selectedModel: LLMModel?
        var unavailableDeviceID: String?
        var awaitingDeviceReplacement = false
        var deviceToolConsent: DeviceToolConsent?
        var deviceImageInputAllowed = false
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
        var recordingContext: RecordingContext?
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

        mutating func beginResponse(_ message: ChatMessage, model: LLMModel) {
            messages.append(message)
            isStreaming = true
            responseRevision += 1
            // A merge can append another device's messages after this provisional reply.
            let usesAgent = model.mode != .imageGeneration && model.capabilities.contains(.functionCalling)
            provisionalAgentReplyID = usesAgent ? message.id : nil
        }
    }

    func loadConversation(_ conversation: Conversation) {
        resetSkillSelection()
        cancelRecording()
        cancelAttachmentPreparation()
        cancelActiveStreaming()
        flushDraft()
        initialFolderID = nil
        guard case .loaded(var loadedState) = state else {
            pendingConversation = conversation
            return
        }
        persistenceBase = conversation
        let refreshingDeviceChat = loadedState.isDeviceChat && loadedState.chatID == conversation.id
        if loadedState.chatID != conversation.id { cancelSpeech(in: &loadedState) }
        loadedState.exportedData = nil
        loadedState.conversation = conversation
        loadedState.messages = conversation.messages
        cancelSpeechIfSourceChanged(in: &loadedState)
        loadedState.systemPrompt = conversation.systemPrompt
        loadedState.modelParameters = conversation.modelParameters
        loadedState.contextWindowTokens = conversation.contextWindowTokens
        let wasDevice = loadedState.isDeviceChat
        if refreshingDeviceChat && !LLMModel.isDeviceID(conversation.modelId) {
            reconcilePersistedModel(in: &loadedState)
        } else if LLMModel.isDeviceID(conversation.modelId) || wasDevice
                    || (conversation.modelId.isEmpty && getChatPreferencesUseCase.requiresModelSelection) {
            let requiresSelection = getChatPreferencesUseCase.requiresModelSelection
            loadedState.resolveSelection(preferred: nil, requiresSelection: requiresSelection)
        } else if let model = loadedState.availableModels.first(where: { $0.id == conversation.modelId }) {
            loadedState.selectedModel = model
        }
        if wasDevice || loadedState.isDeviceChat {
            cancelMCPDiscovery()
            loadedState.deviceToolConsent = nil
            loadedState.isLoadingMCPTools = false
            clearMCPTools(scope: "", in: &loadedState)
        }
        loadedState.errorMessage = nil
        if !refreshingDeviceChat {
            loadedState.submittedDraft = nil
            loadedState.pendingAttachments = []
            loadedState.rejectedEdit = nil
            loadedState.inputText = ""
            restoreDraft(in: &loadedState)
        }
        loadedState.inputRevision += 1
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
        if wasDevice || loadedState.isDeviceChat { refreshToolsAfterModelChange(in: loadedState) }
        refreshSkills()
    }
}
