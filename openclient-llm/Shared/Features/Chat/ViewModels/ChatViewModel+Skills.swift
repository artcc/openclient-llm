//
//  ChatViewModel+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel {
    var canUseSkills: Bool {
        guard case .loaded(let current) = state, let model = current.selectedModel,
              model.mode != .imageGeneration else { return false }
        return allowsServerTools(in: current)
    }

    var isPreparingSkill: Bool { skillPreparation != nil }

    func refreshSkills() {
        guard canUseSkills else { return }
        skills.refresh(requester: skillRequester)
    }

    func selectSkill(_ skill: SkillInfo?, replacingPrefix prefix: String? = nil) {
        guard let skill else {
            cancelSkillPreparation()
            selectedSkill = nil
            return
        }
        guard canUseSkills, skills.isCurrent, skills.isEnabled(skill), !isPreparingSkill else { return }
        if let prefix {
            let text = composerText
            guard prefix.hasPrefix("/"), text.hasPrefix(prefix),
                  ("/" + skill.name).hasPrefix(prefix.lowercased()) else { return }
            let remainder = text.dropFirst(prefix.count)
            guard remainder.first?.isWhitespace != false else { return }
            updateInput(String(remainder))
        }
        selectedSkill = skill
    }

    func cancelSkillPreparation() {
        guard let preparation = skillPreparation else { return }
        preparation.cancel()
        finishSkillPreparation()
    }

    func resetSkillSelection() {
        cancelSkillPreparation()
        selectedSkill = nil
        skills.withdraw(skillRequester)
    }

    func observeSkills() {
        skillObserver = NotificationCenter.default.addObserver(
            forName: .skillCatalogDidChange, object: nil, queue: .main
        ) { [weak self] notification in
            guard let changed = notification.object as? SkillCatalog else { return }
            MainActor.assumeIsolated {
                guard let self, changed === self.skills else { return }
                self.skillsChanged()
            }
        }
    }

    func makeSkillRun(in current: LoadedState) -> SkillRun? {
        guard let model = current.selectedModel, model.mode != .imageGeneration,
              allowsServerTools(in: current), !skills.permissions.isEmpty,
              skills.scope == settingsManager.getMCPAuthorizationScope() else { return nil }
        let chatID = current.chatID
        return SkillRun(catalog: skills, chatID: chatID) { [weak self] in
            guard let self, case .loaded(let live) = self.state, live.chatID == chatID,
                  live.selectedModel == model else { return false }
            return self.allowsServerTools(in: live)
        }
    }

    func prepareSkillSend(_ skill: SkillInfo, text: String, model: LLMModel, snapshot: LoadedState) {
        guard !isPreparingSkill, !snapshot.isStreaming else { return }
        let finishingTurn = streamTask
        let configuration = effectiveModelConfiguration(for: snapshot)
        guard let run = makeSkillRun(in: snapshot) else {
            showSkillFailure(SkillHubError.unavailable)
            return
        }
        skillPreparation = Task { [weak self] in
            defer { if !Task.isCancelled { self?.finishSkillPreparation() } }
            do {
                try await run.select(skill)
                // A finished response can still be saving or scheduling its persistence retry.
                await finishingTurn?.value
                try run.validate()
                guard let self, let current = unchangedDraft(snapshot, skill: skill) else { return }
                try await validateSkillContext(
                    run, text: text, model: model, current: current, window: configuration.contextWindowTokens
                )
                try run.validate()
                guard var ready = unchangedDraft(current, skill: skill) else { return }
                guard validateDeviceImages(ready.pendingAttachments, in: ready),
                      reserveModel(model, in: ready, sendingDraft: true) else { return }
                if pendingPreflightCompaction?.assistantMessageId == skillRequester {
                    pendingPreflightCompaction = nil
                }
                activeSkillRun = run
                selectedSkill = nil
                performSend(text: text, model: model, loadedState: &ready, capturedConfiguration: configuration)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                self?.showSkillFailure(error)
            }
        }
    }
}

private extension ChatViewModel {
    func finishSkillPreparation() {
        skillPreparation = nil
        guard pendingPreflightCompaction?.assistantMessageId == skillRequester else { return }
        rollbackPendingPreflightCompaction(for: skillRequester)
        // The queued write can still succeed. Serialize the restored snapshot behind it.
        scheduleConversationPersistence()
    }

    func skillsChanged() {
        if activeSkillRun?.isCurrent() == false { cancelActiveStreaming() }
        if let selectedSkill, !skills.isEnabled(selectedSkill) {
            cancelSkillPreparation()
            self.selectedSkill = nil
            showSkillFailure(SkillHubError.unavailable)
        }
        guard canUseSkills, case .loaded(var current) = state, !current.isStreaming else { return }
        refreshContextUsage(in: &current)
        state = .loaded(current)
    }

    func showSkillFailure(_ error: Error) {
        guard case .loaded(var current) = state else { return }
        if error is ChatContextError || error is CompactConversationError {
            current.errorMessage = (error as? ChatContextError) == .automaticCompactionFailed
                ? ChatContextError.automaticCompactionFailed.localizedDescription
                : String(localized: "The skill and message could not fit in the context window.")
        } else {
            current.errorMessage = String(localized: "Could not load the selected skill. Review it and try again.")
        }
        state = .loaded(current)
        scheduleErrorDismiss()
    }

    func unchangedDraft(_ expected: LoadedState, skill: SkillInfo) -> LoadedState? {
        guard case .loaded(let live) = state, live.chatID == expected.chatID, !live.isStreaming,
              activeAssistantMessageId == nil, !live.isPreparingAttachment, !live.isStartingRecording,
              !live.isRecording, !live.isTranscribing, live.inputRevision == expected.inputRevision,
              composerText == expected.inputText, live.pendingAttachments == expected.pendingAttachments,
              live.messages.elementsEqual(expected.messages, by: { $0.hasSameRequestContent(as: $1) }),
              live.systemPrompt == expected.systemPrompt, live.modelConfiguration == expected.modelConfiguration,
              selectedSkill == skill, canUseSkills else { return nil }
        return live
    }

    func validateSkillContext(
        _ run: SkillRun, text: String, model: LLMModel, current: LoadedState, window override: Int?
    ) async throws {
        // Local document projection and engine validation use the existing reversible device checkpoint.
        if model.isOnDevice { return }
        let supportsTools = model.capabilities.contains(.functionCalling)
        let suffix = try run.manualSuffix(supportsTools: supportsTools)
        let user = ChatMessage(role: .user, content: text, attachments: current.pendingAttachments)
        // The estimator counts UTF-8 bytes. Reserve the exact cost without exposing material to compaction.
        let messages = reservingSkillBytes(suffix.utf8.count, in: current.messages + [user])
        let window = override ?? model.maxInputTokens
        var candidate: CompactedConversation?
        while true {
            try run.validate()
            guard let skill = selectedSkill, let live = unchangedDraft(current, skill: skill) else {
                throw CancellationError()
            }
            let summary = (
                text: candidate?.summary ?? live.conversation?.contextSummary,
                cursorMessageId: candidate?.cursorMessageId ?? live.conversation?.contextSummaryCursorMessageId
            )
            let tools = supportsTools ? makeToolRegistry(
                webSearchEnabled: live.effectiveSearch, loadedState: live,
                messages: current.messages + [user], skills: run
            ).definitions : []
            let prompt = requestSystemPrompt(
                current.systemPrompt, modelCapabilities: model.capabilities,
                webSearchEnabled: tools.contains { $0.function.name == BuiltInTool.webSearch.rawValue }
            )
            let context = try buildRequestContext(
                messages: messages, systemPrompt: prompt,
                configuration: RequestContextConfiguration(
                    selectedModel: model, contextWindowTokens: window, summary: summary.text,
                    summaryCursorMessageId: summary.cursorMessageId, tools: tools
                )
            )
            guard !isPrivateChat, (window ?? 0) > 0 else { return }
            if context.excludedMessages.isEmpty {
                guard let final = candidate else { return }
                // Persist only the final summary, then recheck the live tools before accepting the draft.
                try await persistSkillSummary(final, expected: current, skill: skill)
                candidate = nil
                continue
            }
            guard pendingPreflightCompaction == nil else { throw ChatContextError.automaticCompactionFailed }
            let configuration = makeCompactionConfiguration(
                summary: summary, model: model, contextWindowTokens: window, systemPrompt: prompt, tools: tools
            )
            candidate = try await compactSkillHistory(
                messages, model: model, chatID: current.chatID, configuration: configuration
            )
        }
    }

    func compactSkillHistory(
        _ messages: [ChatMessage], model: LLMModel, chatID: UUID, configuration: CompactionConfiguration
    ) async throws -> CompactedConversation {
        let useCase = compactConversationUseCase ?? CompactConversationUseCase(
            repository: makeChatRepository(chatID: chatID), attachmentRepository: attachmentRepository
        )
        guard let next = try await useCase.execute(
            messages: ImageAttachmentContext.messagesForModel(messages, model: model), configuration: configuration
        ), next.cursorMessageId != messages.last?.id, compactionCursorAdvanced(
            from: configuration.summaryCursorMessageId, to: next.cursorMessageId, in: messages
        ) else { throw ChatContextError.automaticCompactionFailed }
        return next
    }

    func persistSkillSummary(
        _ next: CompactedConversation, expected: LoadedState, skill: SkillInfo
    ) async throws {
        guard var current = unchangedDraft(expected, skill: skill), current.conversation != nil,
              current.conversation?.contextSummary == expected.conversation?.contextSummary,
              current.conversation?.contextSummaryCursorMessageId
                == expected.conversation?.contextSummaryCursorMessageId
        else { throw CancellationError() }
        let pending = PendingPreflightCompaction(
            assistantMessageId: skillRequester,
            previousSummary: current.conversation?.contextSummary,
            previousCursorMessageId: current.conversation?.contextSummaryCursorMessageId,
            attemptedSummary: next.summary, attemptedCursorMessageId: next.cursorMessageId
        )
        current.conversation?.contextSummary = next.summary
        current.conversation?.contextSummaryCursorMessageId = next.cursorMessageId
        refreshContextUsage(in: &current)
        state = .loaded(current)
        try await savePendingSummary(pending, awaitingSend: true)
        guard case .loaded(let saved) = state, saved.conversation?.contextSummary == next.summary,
              saved.conversation?.contextSummaryCursorMessageId == next.cursorMessageId else {
            throw CancellationError()
        }
    }
}
