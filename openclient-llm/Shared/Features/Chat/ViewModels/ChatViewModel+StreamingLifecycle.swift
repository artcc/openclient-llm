//
//  ChatViewModel+StreamingLifecycle.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

#if os(iOS)
import UIKit
#endif

extension ChatViewModel {
    func cancelActiveStreaming(shouldPersist: Bool = true) {
        cancelSkillPreparation()
        activeSkillRun = nil
        mcpAuthorizationCoordinator.cancelPending()
        if let activeAssistantMessageId {
            flushStreamingTextUpdates(for: activeAssistantMessageId)
            rollbackPendingPreflightCompaction(for: activeAssistantMessageId)
        }
        resetStreamingTextUpdates()
        stopBackgroundPersistenceCheckpoints()
        streamTask?.cancel()
        streamTask = nil
        activeAssistantMessageId = nil
        activeModelConfiguration = nil
        defer { streamingBackgroundUseCase.end(success: false) }
        guard case .loaded(var loadedState) = state else { return }
        guard loadedState.isStreaming else { return }
        restoreRejectedDeviceTurn(in: &loadedState, keepSentMessage: true)
        loadedState.isStreaming = false
        loadedState.isSearchingWeb = false
        loadedState.activeToolCallIds = []
        loadedState.activeToolNamesById = [:]
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
        if shouldPersist && loadedState.hasTurnToPersist {
            scheduleConversationPersistence()
        }
    }

    func stopStreaming() {
        log(.init(.debug, "stopStreaming requested"))
        cancelActiveStreaming()
    }

    func finishSuccessfulResponse(_ assistantMessageId: UUID) async {
        streamingBackgroundUseCase.update(.saving)
        // A completed reply can finish saving after the stream task is cancelled or on the persistence retry.
        let onSaved = reviewRecorder(for: assistantMessageId)
        let didPersist = await persistConversation(onSaved: onSaved)
        guard !Task.isCancelled, isActiveStream(assistantMessageId) else { return }
        let didComplete = isPrivateChat || didPersist
        if didComplete, streamingBackgroundUseCase.shouldSendCompletionNotification {
            notifyStreamingCompletedUseCase.execute()
        }
        if !didComplete { scheduleConversationPersistence(onSaved: onSaved) }
        streamingBackgroundUseCase.end(success: didComplete)
        completeActiveStream(assistantMessageId)
    }

    private func reviewRecorder(for assistantMessageId: UUID) -> ((Conversation) -> Void)? {
        guard let manageAppReviewUseCase, let reviewAttempt else { return nil }
        return { saved in
            // Reconciliation can append another device's turn after the local reply.
            guard let reply = saved.messages.last(where: { $0.id == assistantMessageId }) else { return }
            let hasNewImage = reply.attachments.count > reviewAttempt.initialAttachmentCount
            guard hasNewImage || reply.content.contains(where: { !$0.isWhitespace }) else { return }
            manageAppReviewUseCase.recordSuccessfulResponse(in: saved.id, attempt: reviewAttempt.id)
        }
    }

    func beginStreamingBackground(for assistantMessageId: UUID) {
        if let manageAppReviewUseCase, case .loaded(let current) = state {
            // Regeneration can retain an earlier image without producing any new output.
            reviewAttempt = (manageAppReviewUseCase.attemptID, current.messages.last?.attachments.count ?? 0)
        }
        if let turn = deviceTurn, case .loaded(let current) = state {
            deviceTurn?.provisionalIDs = Set(current.messages.suffix(turn.sendingDraft ? 2 : 1).map(\.id))
        }
        startBackgroundPersistenceCheckpoints(for: assistantMessageId)
        streamingBackgroundUseCase.begin { [weak self] in
            self?.log(.init(.warning, "Background time expired; saving partial response"))
            self?.interruptStreaming(assistantMessageId)
        }
    }

    private func interruptStreaming(_ assistantMessageId: UUID) {
        guard activeAssistantMessageId == assistantMessageId else { return }
        activeSkillRun = nil
        stopBackgroundPersistenceCheckpoints()
        mcpAuthorizationCoordinator.cancelPending()
        flushStreamingTextUpdates(for: assistantMessageId)
        resetStreamingTextUpdates()
        streamTask?.cancel()
        streamTask = nil
        rollbackPendingPreflightCompaction(for: assistantMessageId)
        activeAssistantMessageId = nil
        activeModelConfiguration = nil
        guard case .loaded(var current) = state else { return }
        let wasGenerating = current.isStreaming
        if deviceTurn?.hasProvisionalText == true { deviceTurn = nil }
        if deviceTurn?.edit != nil {
            restoreRejectedDeviceTurn(in: &current)
        } else if wasGenerating, let index = current.messages.firstIndex(where: { $0.id == assistantMessageId }) {
            deviceTurn?.restoreSummary(in: &current)
            current.messages[index].responseInterruption = .backgroundTaskEnded
        }
        deviceTurn = nil
        current.isStreaming = false
        current.isSearchingWeb = false
        current.activeToolCallIds = []
        current.activeToolNamesById = [:]
        refreshContextUsage(in: &current)
        state = .loaded(current)
        scheduleConversationPersistence()
        if wasGenerating { notifyStreamingCompletedUseCase.executeExpired() }
    }

    private func startBackgroundPersistenceCheckpoints(for assistantMessageId: UUID) {
        stopBackgroundPersistenceCheckpoints()
        backgroundPersistenceFingerprint = nil
        #if os(iOS)
        backgroundPersistenceObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isActiveStream(assistantMessageId) else { return }
                if case .loaded(let current) = self.state, let model = current.selectedModel,
                   model.isOnDevice, model.id != LLMModel.appleDeviceID {
                    // A normal iOS background task does not grant access to Metal.
                    self.interruptStreaming(assistantMessageId)
                    self.streamingBackgroundUseCase.end(success: false)
                    Task { await MLXChatRepository.reset() }
                } else {
                    self.persistBackgroundCheckpoint(for: assistantMessageId)
                }
            }
        }
        backgroundPersistenceCheckpointTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    return
                }
                guard let self, self.isActiveStream(assistantMessageId) else { return }
                self.persistBackgroundCheckpoint(for: assistantMessageId)
            }
        }
        #endif
    }

    func stopBackgroundPersistenceCheckpoints() {
        backgroundPersistenceCheckpointTask?.cancel()
        backgroundPersistenceCheckpointTask = nil
        if let backgroundPersistenceObserver {
            NotificationCenter.default.removeObserver(backgroundPersistenceObserver)
            self.backgroundPersistenceObserver = nil
        }
        backgroundPersistenceFingerprint = nil
    }

    private func persistBackgroundCheckpoint(for assistantMessageId: UUID) {
        #if os(iOS)
        guard isActiveStream(assistantMessageId), UIApplication.shared.applicationState == .background else { return }
        guard persistenceTask == nil else { return }
        flushStreamingTextUpdates(for: assistantMessageId)
        guard case .loaded(let loadedState) = state else { return }
        let fingerprint = backgroundCheckpointFingerprint(for: loadedState)
        guard fingerprint != backgroundPersistenceFingerprint else { return }
        guard let persistence = scheduleConversationPersistence() else { return }
        Task { @MainActor [weak self] in
            let result = await persistence.value
            guard result.didPersist, let self, self.isActiveStream(assistantMessageId),
                  case .loaded(let currentState) = self.state,
                  self.backgroundCheckpointFingerprint(for: currentState) == fingerprint else { return }
            self.backgroundPersistenceFingerprint = fingerprint
        }
        #endif
    }

    private func backgroundCheckpointFingerprint(for state: LoadedState) -> Int {
        var hasher = Hasher()
        hasher.combine(state.messages.count)
        for message in state.messages {
            hasher.combine(message.id)
            hasher.combine(message.content.count)
            hasher.combine(message.reasoningContent?.count)
            hasher.combine(message.attachments.count)
            hasher.combine(message.tokenUsage?.totalTokens)
        }
        return hasher.finalize()
    }
}
