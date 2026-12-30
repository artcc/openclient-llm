//
//  ChatViewModel+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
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

    func selectSkill(_ skill: SkillInfo, replacingPrefix prefix: String? = nil) {
        guard canUseSkills, skills.isCurrent, skills.isEnabled(skill), !isPreparingSkill,
              !selectedSkills.contains(where: { $0.id == skill.id }) else { return }
        if let prefix {
            let text = composerText
            guard prefix.hasPrefix("/"), text.hasPrefix(prefix),
                  ("/" + skill.name).hasPrefix(prefix.lowercased()) else { return }
            let remainder = text.dropFirst(prefix.count)
            guard remainder.first?.isWhitespace != false else { return }
            updateInput(String(remainder))
        }
        selectedSkills.append(skill)
    }

    func removeSkill(_ skill: SkillInfo) {
        guard let index = selectedSkills.firstIndex(of: skill) else { return }
        cancelSkillPreparation()
        selectedSkills.remove(at: index)
    }

    func cancelSkillPreparation() {
        guard let preparation = skillPreparation else { return }
        preparation.cancel()
        finishSkillPreparation()
    }

    func resetSkillSelection() {
        cancelSkillPreparation()
        selectedSkills.removeAll()
        skills.withdraw(skillRequester)
    }

    func observeSkills() {
        skillObserver = skills.changes.sink { [weak self] in self?.skillsChanged() }
    }

    func makeSkillRun(in current: LoadedState) -> SkillRun? {
        guard let model = current.selectedModel, model.mode != .imageGeneration,
              allowsServerTools(in: current), skills.hasPermissions,
              skills.scope == preferences.identity.scope else { return nil }
        let chatID = current.chatID
        return skills.makeRun(chatID: chatID) { [weak self] in
            guard let self, case .loaded(let live) = self.state, live.chatID == chatID,
                  live.selectedModel == model else { return false }
            return self.allowsServerTools(in: live)
        }
    }

    func prepareSkillSend(_ selection: [SkillInfo], text: String, model: LLMModel, snapshot: LoadedState) {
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
                try await run.select(selection)
                // A finished response can still be saving or scheduling its persistence retry.
                await finishingTurn?.value
                try run.validate()
                guard let self, let current = unchangedDraft(snapshot, selection: selection) else { return }
                try await validateSkillContext(
                    run, text: text, model: model, current: current, window: configuration.contextWindowTokens
                )
                try run.validate()
                guard var ready = unchangedDraft(current, selection: selection) else { return }
                guard validateDeviceImages(ready.pendingAttachments, in: ready),
                      let reservation = reserveModel(model, in: ready, sendingDraft: true) else { return }
                if pendingPreflightCompaction?.assistantMessageId == skillRequester {
                    pendingPreflightCompaction = nil
                }
                activeSkillRun = run
                selectedSkills.removeAll()
                performSend(
                    text: text, reservation: reservation, loadedState: &ready, capturedConfiguration: configuration
                )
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
        let valid = selectedSkills.filter(skills.isEnabled)
        if valid.count != selectedSkills.count {
            cancelSkillPreparation()
            showSkillFailure(SkillHubError.unavailable)
            selectedSkills = valid
        }
        guard canUseSkills, case .loaded(var current) = state, !current.isStreaming else { return }
        refreshContextUsage(in: &current)
        state = .loaded(current)
    }

    func showSkillFailure(_ error: Error) {
        guard case .loaded(var current) = state else { return }
        let multiple = selectedSkills.count > 1
        if (error as? ChatContextError) == .automaticCompactionFailed {
            current.errorMessage = ChatContextError.automaticCompactionFailed.localizedDescription
        } else if error is ChatContextError || error is CompactConversationError {
            current.errorMessage = multiple
                ? String(localized: "The selected skills and message could not fit in the context window.")
                : String(localized: "The skill and message could not fit in the context window.")
        } else {
            current.errorMessage = multiple
                ? String(localized: "Could not load all selected skills. Review them and try again.")
                : String(localized: "Could not load the selected skill. Review it and try again.")
        }
        state = .loaded(current)
        scheduleErrorDismiss()
    }

    func unchangedDraft(_ expected: LoadedState, selection: [SkillInfo]) -> LoadedState? {
        guard case .loaded(let live) = state, live.chatID == expected.chatID, !live.isStreaming,
              activeAssistantMessageId == nil, !live.isPreparingAttachment, !live.isStartingRecording,
              !live.isRecording, !live.isTranscribing, live.inputRevision == expected.inputRevision,
              composerText == expected.inputText, live.pendingAttachments == expected.pendingAttachments,
              live.messages.elementsEqual(expected.messages, by: { $0.hasSameRequestContent(as: $1) }),
              live.systemPrompt == expected.systemPrompt, live.modelConfiguration == expected.modelConfiguration,
              selectedSkills == selection, canUseSkills else { return nil }
        return live
    }

    func validateSkillContext(
        _ run: SkillRun, text: String, model: LLMModel, current: LoadedState, window override: Int?
    ) async throws {
        // Local document projection and engine validation use the existing reversible device checkpoint.
        if model.isOnDevice { return }
        let selection = selectedSkills
        let supportsTools = model.capabilities.contains(.functionCalling)
        let suffix = try run.manualSuffix(supportsTools: supportsTools)
        let user = ChatMessage(role: .user, content: text, attachments: current.pendingAttachments)
        // The estimator counts UTF-8 bytes. Reserve the exact cost without exposing material to compaction.
        let messages = reservingSkillBytes(suffix.utf8.count, in: current.messages + [user])
        let window = override ?? model.maxInputTokens
        var candidate: CompactedConversation?
        while true {
            try run.validate()
            guard let live = unchangedDraft(current, selection: selection) else { throw CancellationError() }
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
                try await persistSkillSummary(final, expected: current, selection: selection)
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
        let useCase = compactConversationUseCase ?? preferences.turns.compactSkillHistory(chatID: chatID)
        guard let next = try await useCase.execute(
            messages: ImageAttachmentContext.messagesForModel(messages, model: model), configuration: configuration
        ), next.cursorMessageId != messages.last?.id, compactionCursorAdvanced(
            from: configuration.summaryCursorMessageId, to: next.cursorMessageId, in: messages
        ) else { throw ChatContextError.automaticCompactionFailed }
        return next
    }

    func persistSkillSummary(
        _ next: CompactedConversation, expected: LoadedState, selection: [SkillInfo]
    ) async throws {
        guard var current = unchangedDraft(expected, selection: selection), current.conversation != nil,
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
