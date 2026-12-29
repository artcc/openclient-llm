//
//  ChatViewModel+Device.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import Foundation

extension LLMModel {
    var isChatChoice: Bool {
        [.chat, .completion, .unknown, .imageGeneration].contains(mode) && (isOnDevice || !Self.isDeviceID(id))
    }
}

extension ChatViewModel.LoadedState {
    var isDeviceChat: Bool {
        selectedModel?.isOnDevice == true || unavailableDeviceID != nil || awaitingDeviceReplacement
    }

    // New Chat may already have an ID before its first accepted turn.
    var hasTurnToPersist: Bool { !isDeviceChat || !messages.isEmpty }

    var canAttachImages: Bool {
        if isDeviceChat { return deviceImageInputAllowed }
        return selectedModel?.mode != .imageGeneration || selectedModel?.supportsNativeVision == true
    }

    var effectiveSearch: Bool {
        isWebSearchEnabled && isWebSearchToolConfigured && (!isDeviceChat || deviceToolConsent != nil)
    }

    mutating func resolveSelection(preferred: String?, requiresSelection: Bool = false) {
        let saved = conversation?.modelId ?? ""
        let desired = saved.isEmpty ? preferred ?? "" : saved
        unavailableDeviceID = nil
        let provisionalDevice = messages.isEmpty && LLMModel.isDeviceID(saved)
        awaitingDeviceReplacement = requiresSelection && (saved.isEmpty || provisionalDevice)
        if awaitingDeviceReplacement {
            selectedModel = nil
            return
        }
        if LLMModel.isDeviceID(desired) {
            selectedModel = availableModels.first { $0.isOnDevice && $0.id == desired }
            if selectedModel == nil { unavailableDeviceID = desired }
            return
        }
        let servers = availableModels.filter { !$0.isOnDevice }
        selectedModel = servers.first { $0.id == desired } ?? servers.first { $0.id == preferred } ?? servers.first
    }
}

extension ChatViewModel {
    func resolveInitialSelection(in current: inout LoadedState) {
        current.resolveSelection(
            preferred: getChatPreferencesUseCase.getSelectedModelId(),
            requiresSelection: getChatPreferencesUseCase.requiresModelSelection
        )
    }

    struct DeviceToolConsent: Equatable {
        let chatID: UUID
        let modelID: String
        let scope: String
        let server: String
    }

    func observeDeviceModels() {
        // Reset must interrupt the turn synchronously. Catalog updates can arrive during reservation.
        manageDeviceModelsUseCase.willReset.sink { [weak self] in
            guard let self, case .loaded(let current) = self.state, current.isDeviceChat else { return }
            self.cancelActiveStreaming(shouldPersist: false)
            self.setServerTools(nil)
        }.store(in: &deviceModelObservers)
        manageDeviceModelsUseCase.availabilityChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.updateDeviceModels() }
            .store(in: &deviceModelObservers)
    }

    func publishInitialState(models: [LLMModel], localOnly: Bool = false, error: String? = nil) {
        var current = makeLoadedState(
            models: models, pending: pendingConversation, errorMessage: error, localOnly: localOnly
        )
        pendingConversation = nil
        restoreDraft(in: &current)
        state = .loaded(current)
        if let input = consumeChatInputUseCase?.consume(for: current.chatID) {
            applySharedInput(input)
        }
        if error != nil { scheduleErrorDismiss() }
    }

    func resumeDraft() -> Bool {
        guard case .loaded(let current) = state,
              (current.messages.isEmpty && !composerText.isEmpty) || !current.pendingAttachments.isEmpty
        else { return false }
        // New chats and pending attachments have no durable draft yet.
        Task { [manageDeviceModelsUseCase] in await manageDeviceModelsUseCase.refresh() }
        updateDeviceModels()
        reloadServerCatalog()
        return true
    }

    func refreshToolsAfterModelChange(in current: LoadedState) {
        if !current.isDeviceChat {
            refreshMCPTools()
        } else if loadTask == nil, current.modelCatalogScope != nil || fetchModelsUseCase.isConfigured,
                  current.modelCatalogScope != preferences.identity.scope {
            reloadServerCatalog()
        }
    }

    func reloadServerCatalog() {
        guard case .loaded(let previous) = state else { return }
        if previous.isDeviceChat {
            setServerTools(nil)
        } else {
            cancelActiveStreaming()
            resetSkillSelection()
        }
        cancelMCPDiscovery()
        stopSpeaking()
        if previous.recordingContext?.audioModelID != LLMModel.appleSpeechRecognition.id {
            cancelRecording()
        }
        guard case .loaded(var current) = state else { return }
        if !current.isDeviceChat { current.selectedModel = nil }
        current.availableModels.removeAll { !$0.isOnDevice }
        current.modelCatalogScope = nil
        current.ttsModelId = nil
        current.transcriptionModelId = resolveAudioModelIdsUseCase.execute(from: []).transcriptionModelId
        current.mcpToolsError = nil
        clearMCPTools(scope: "", in: &current)
        state = .loaded(current)
        loadTask?.cancel()
        loadTask = Task { await fetchAndBuildServerCatalog() }
    }

    func mergeServerCatalog(_ models: [LLMModel], scope: String, error: String?, into current: inout LoadedState) {
        current.availableModels = models.filter(\.isChatChoice) + manageDeviceModelsUseCase.readyModels
        current.modelCatalogScope = scope
        if current.selectedModel == nil && !current.isDeviceChat {
            resolveInitialSelection(in: &current)
            current.errorMessage = error
            if error != nil { scheduleErrorDismiss() }
        }
        let audio = resolveAudioModelIdsUseCase.execute(from: models)
        current.ttsModelId = audio.ttsModelId
        if current.isDeviceChat || (!current.isRecording && !current.isTranscribing && !current.isStartingRecording) {
            current.transcriptionModelId = audio.transcriptionModelId
        }
        if !current.isDeviceChat || current.deviceToolConsent != nil { refreshContextUsage(in: &current) }
    }

    func updateDeviceModels() {
        guard case .loaded(var current) = state else {
            publishLocalCatalogIfReady()
            return
        }
        let local = manageDeviceModelsUseCase.readyModels
        current.availableModels = current.availableModels.filter { !$0.isOnDevice } + local
        if !current.isStreaming, current.isDeviceChat,
           let id = current.unavailableDeviceID ?? current.selectedModel?.id {
            let previous = current.selectedModel
            current.selectedModel = local.first { $0.id == id }
            current.unavailableDeviceID = current.selectedModel == nil ? id : nil
            if current.messages.isEmpty && getChatPreferencesUseCase.requiresModelSelection {
                current.resolveSelection(preferred: nil, requiresSelection: true)
            }
            if current.deviceToolConsent != nil,
               current.selectedModel?.capabilities.contains(.functionCalling) != true {
                resetSkillSelection()
                current.deviceToolConsent = nil
                cancelMCPDiscovery()
                current.isLoadingMCPTools = false
                clearMCPTools(scope: "", in: &current)
            } else if previous != current.selectedModel {
                refreshContextUsage(in: &current)
            }
        }
        state = .loaded(current)
    }

    func serverToolOffer(for current: LoadedState) -> DeviceToolConsent? {
        guard let model = current.selectedModel, model.isOnDevice,
              model.capabilities.contains(.functionCalling),
              let scope = current.modelCatalogScope,
              let server = preferences.identity.origin(for: .tools, scope: scope) else { return nil }
        return DeviceToolConsent(chatID: current.chatID, modelID: model.id, scope: scope, server: server)
    }

    func allowsServerTools(in current: LoadedState) -> Bool {
        if !current.isDeviceChat { return true }
        guard let consent = current.deviceToolConsent else { return false }
        return consent == serverToolOffer(for: current)
    }

    func setServerTools(_ consent: DeviceToolConsent?) {
        guard case .loaded(let snapshot) = state, snapshot.isDeviceChat,
              snapshot.deviceToolConsent != consent else { return }
        if let consent {
            guard !snapshot.isStreaming, consent == serverToolOffer(for: snapshot) else { return }
        } else {
            resetSkillSelection()
            cancelActiveStreaming()
            cancelMCPDiscovery()
        }
        guard case .loaded(var current) = state else { return }
        current.deviceToolConsent = consent
        current.isWebSearchToolConfigured = !preferences.search.name.isEmpty
        current.isLoadingMCPTools = false
        // Tool availability closures recheck the live chat while estimating the updated context.
        state = .loaded(current)
        clearMCPTools(scope: "", in: &current)
        state = .loaded(current)
        log(.init(.info, "On-device chat server tools enabled=\(consent != nil)"))
        if consent != nil {
            refreshMCPTools()
            refreshSkills()
        }
    }

    func canUseDeviceImages(in current: LoadedState) -> Bool {
        guard current.isDeviceChat, allowsServerTools(in: current) else { return false }
        return current.availableModels.contains { model in
            (model.isVisionSpecialist && preferences.builtIns.isEnabled(.analyzeImages)
                && model.id == preferences.images.visionID)
                || (model.mode == .imageGeneration && model.supportsNativeVision
                    && preferences.builtIns.isEnabled(.editImage)
                    && model.id == preferences.images.generationID)
        }
    }

    func validateDeviceImages(_ attachments: [ChatMessage.Attachment], in current: LoadedState) -> Bool {
        guard current.isDeviceChat, attachments.contains(where: { $0.type == .image }),
              !canUseDeviceImages(in: current) else { return true }
        var update = current
        update.errorMessage = String(
            localized: "This model cannot use images. Remove the image or select a vision model."
        )
        state = .loaded(update)
        scheduleErrorDismiss()
        return false
    }

    struct ReservedModel {
        let model: LLMModel
        let serverScope: String?
    }

    // Reserve the engine synchronously, before mutating drafts or replacing a previous response.
    func reserveModel(_ model: LLMModel, in current: LoadedState, sendingDraft: Bool = false) -> ReservedModel? {
        guard model.isOnDevice else {
            guard !LLMModel.isDeviceID(model.id) else { return nil }
            let scope = preferences.identity.scope
            if model.mode != .imageGeneration, model.capabilities.contains(.functionCalling), scope.isEmpty {
                var update = current
                update.errorMessage = String(localized: "Server tools require access to secure storage.")
                state = .loaded(update)
                scheduleErrorDismiss()
                return nil
            }
            if let catalogScope = current.modelCatalogScope, scope != catalogScope {
                reloadServerCatalog()
                return nil
            }
            if !sendingDraft { provisionalTurn = TurnCheckpoint(original: current, sendingDraft: false) }
            return ReservedModel(model: model, serverScope: scope)
        }
        guard !current.isStreaming, activeAssistantMessageId == nil, manageDeviceModelsUseCase.reserve(model) else {
            log(.init(.warning, "On-device model reservation rejected engine=\(model.providerName)"))
            var update = current
            update.errorMessage = String(
                localized: "The on-device model is busy or unavailable. Check Models and retry."
            )
            state = .loaded(update)
            scheduleErrorDismiss()
            return nil
        }
        provisionalTurn = TurnCheckpoint(original: current, sendingDraft: sendingDraft)
        return ReservedModel(model: model, serverScope: nil)
    }
}

extension ChatViewModel {
    // Keep the original transcript until remote dispatch or local engine acceptance.
    struct TurnCheckpoint {
        let original: LoadedState
        let sendingDraft: Bool
        var provisionalIDs: Set<UUID> = []
        var edit: RejectedEdit?
        var hasProvisionalText = false

        func restoreImageReservation(in current: inout LoadedState) {
            // A native regeneration can clear the prior user message's billable reservation.
            guard !sendingDraft, edit == nil,
                  let index = original.messages.lastIndex(where: { $0.role == .user }) else { return }
            current.messages[index].imageGenerationAttempted = original.messages[index].imageGenerationAttempted
            current.messages[index].imageOperationAttempted = original.messages[index].imageOperationAttempted
        }

        func restoreSummary(in current: inout LoadedState) {
            if let cursor = original.conversation?.contextSummaryCursorMessageId,
               !current.messages.contains(where: { $0.id == cursor }) {
                current.conversation?.contextSummary = nil
                current.conversation?.contextSummaryCursorMessageId = nil
                return
            }
            current.conversation?.contextSummary = original.conversation?.contextSummary
            current.conversation?.contextSummaryCursorMessageId = original.conversation?.contextSummaryCursorMessageId
        }
    }

    struct RejectedEdit: Equatable {
        let messageID: UUID
        let text: String
    }

    func updateDeviceTurn(for event: AgentEvent) {
        guard provisionalTurn != nil else { return }
        // A tool-call marker can invalidate preceding text before the call is validated.
        switch event {
        case .token(let text), .reasoning(let text):
            if !text.isEmpty { provisionalTurn?.hasProvisionalText = true }
        case .responseDiscarded:
            provisionalTurn?.hasProvisionalText = false
        case .usage, .promptUsage:
            break
        case .completed, .toolCallStarted, .toolCallCompleted, .transcriptAppended, .image, .generatedImage:
            provisionalTurn = nil
        }
    }

    func restoreRejectedTurn(in current: inout LoadedState, keepSentMessage: Bool = false) {
        guard let turn = provisionalTurn, current.chatID == turn.original.chatID else { return }
        provisionalTurn = nil
        guard !turn.hasProvisionalText else { return }
        if turn.sendingDraft, keepSentMessage || hasNewerDraft(in: &current, since: turn.original) {
            // Cancellation can close the composer. Retain the sent message and its attachments together.
            current.messages.removeAll { $0.role == .assistant && turn.provisionalIDs.contains($0.id) }
            turn.restoreSummary(in: &current)
            return
        }
        let original = turn.original
        let live = Dictionary(current.messages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let originalIDs = Set(original.messages.map(\.id))
        let concurrent = current.messages.filter {
            !originalIDs.contains($0.id) && !turn.provisionalIDs.contains($0.id)
        }
        current.messages = original.messages.map { message in
            if message.id != turn.edit?.messageID { return live[message.id] ?? message }
            var restored = message
            restored.isFavourite = live[message.id]?.isFavourite ?? message.isFavourite
            return restored
        } + concurrent
        turn.restoreImageReservation(in: &current)
        if let edit = turn.edit { current.rejectedEdit = edit }
        turn.restoreSummary(in: &current)
        if original.conversation == nil && concurrent.isEmpty { current.conversation = nil }
        guard turn.sendingDraft else { return }
        if let name = activeSkillRun?.manual?.name, allowsServerTools(in: current), skills.isCurrent {
            selectedSkill = skills.enabled.first { $0.name == name }
        }
        if original.conversation?.title.isEmpty == true && concurrent.isEmpty { current.conversation?.title = "" }
        current.inputText = original.inputText
        current.inputRevision += 1
        current.pendingAttachments = original.pendingAttachments
        if current.submittedDraft == nil { scheduleDraftSave(current.inputText, for: current) }
        current.submittedDraft = nil
    }

    func reconcilePersistedModel(in current: inout LoadedState) {
        guard let id = current.conversation?.modelId, current.selectedModel?.id != id else { return }
        if LLMModel.isDeviceID(id) {
            guard !current.isStreaming else { return }
            resetSkillSelection()
            cancelMCPDiscovery()
            current.deviceToolConsent = nil
            current.isLoadingMCPTools = false
            current.resolveSelection(preferred: nil)
            clearMCPTools(scope: "", in: &current)
        } else if current.isDeviceChat {
            // A concurrent save must not silently move an open local chat onto a server.
            if let localID = current.selectedModel?.id ?? current.unavailableDeviceID {
                current.conversation?.modelId = localID
            }
        } else if let model = current.availableModels.first(where: { $0.id == id }) {
            resetSkillSelection()
            current.selectedModel = model
        }
    }
}
