//
//  ChatViewModel+Draft.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel {
    struct SubmittedDraft: Equatable {
        let messageID: UUID
        let revision: Date
    }

    func captureSubmittedDraft(for id: UUID, messageID: UUID, in current: inout LoadedState) {
        flushDraft()
        do {
            guard let record = try manageChatDraftsUseCase.record(for: id),
                  record.text == current.inputText else { return }
            current.submittedDraft = SubmittedDraft(messageID: messageID, revision: record.updatedAt)
        } catch {
            current.errorMessage = String(localized: "The draft could not be loaded.")
        }
    }

    func clearSubmittedDraft(_ draft: SubmittedDraft?, afterSaving saved: Conversation) {
        guard let draft, saved.messages.contains(where: { $0.id == draft.messageID }) else { return }
        do {
            try manageChatDraftsUseCase.clearSubmitted(
                for: saved.id, parentRevision: saved.updatedAt, matchingRevision: draft.revision
            )
        } catch {
            guard case .loaded(var current) = state, current.chatID == saved.id else { return }
            current.errorMessage = String(localized: "The draft could not be saved.")
            state = .loaded(current)
        }
    }

    struct PendingDraft {
        let text: String
        let parentRevision: Date
        var replacingSubmittedRevision: Date?
    }

    // Keep individual keystrokes from invalidating the entire message list.
    var composerText: String {
        guard case .loaded(let loadedState) = state else { return "" }
        return editingText ?? loadedState.inputText
    }

    func editComposerText(_ text: String, for chatID: UUID? = nil) {
        guard !isPreparingAppHandoff, case .loaded(let loadedState) = state,
              chatID == nil || chatID == loadedState.chatID,
              text != (editingText ?? loadedState.inputText) else { return }
        editingText = text
        scheduleDraftSave(text, for: loadedState)
    }

    func commitComposerEdit() {
        guard let editingText, case .loaded(var loadedState) = state else { return }
        loadedState.inputText = editingText
        loadedState.inputRevision += 1
        self.editingText = nil
        state = .loaded(loadedState)
    }

    func scheduleDraftSave(_ text: String, for loadedState: LoadedState) {
        guard let conversation = draftConversation(in: loadedState) else { return }
        pendingDrafts[conversation.id] = PendingDraft(
            text: text, parentRevision: conversation.updatedAt,
            replacingSubmittedRevision: loadedState.submittedDraft?.revision
        )
        draftSaveTask?.cancel()
        draftSaveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            self?.flushDraft()
        }
    }

    func flushDraft() {
        draftSaveTask?.cancel()
        draftSaveTask = nil
        commitComposerEdit()
        for (id, draft) in pendingDrafts {
            do {
                try manageChatDraftsUseCase.save(
                    text: draft.text, for: id, parentRevision: draft.parentRevision,
                    replacingSubmittedRevision: draft.replacingSubmittedRevision
                )
                pendingDrafts.removeValue(forKey: id)
            } catch {
                guard case .loaded(var loadedState) = state else { continue }
                loadedState.errorMessage = String(localized: "The draft could not be saved.")
                state = .loaded(loadedState)
            }
        }
    }

    func restoreDraft(in loadedState: inout LoadedState) {
        guard let id = draftConversation(in: loadedState)?.id else { return }
        do {
            if let pending = pendingDrafts[id] {
                loadedState.inputText = pending.text
            } else {
                let record = try manageChatDraftsUseCase.record(for: id)
                if let submitted = loadedState.submittedDraft, submitted.revision == record?.updatedAt { return }
                loadedState.submittedDraft = nil
                loadedState.inputText = record?.text ?? ""
            }
        } catch {
            loadedState.errorMessage = String(localized: "The draft could not be loaded.")
        }
    }

    func observeDraftChanges() async {
        guard !isPrivateChat else { return }
        for await id in manageChatDraftsUseCase.changes() {
            guard !Task.isCancelled else { return }
            refreshDraft(for: id)
        }
    }

    func refreshDraft(for changedId: UUID? = nil) {
        guard case .loaded(var loadedState) = state, let id = draftConversation(in: loadedState)?.id,
              changedId == nil || changedId == id, pendingDrafts[id] == nil else { return }
        let previous = loadedState
        restoreDraft(in: &loadedState)
        let changed = loadedState.inputText != previous.inputText
            || loadedState.submittedDraft != previous.submittedDraft
        guard changed || loadedState.errorMessage != previous.errorMessage else { return }
        if changed { loadedState.inputRevision += 1 }
        state = .loaded(loadedState)
    }

    func hasNewerDraft(in current: inout LoadedState, since original: LoadedState) -> Bool {
        if editingText != nil || current.inputRevision != original.inputRevision + 1
            || !current.inputText.isEmpty || !current.pendingAttachments.isEmpty { return true }
        // A different window may have saved a new revision before its notification reaches this chat.
        guard current.submittedDraft != nil else { return false }
        restoreDraft(in: &current)
        return current.submittedDraft == nil
    }

    func draftConversation(in loadedState: LoadedState) -> Conversation? {
        // New Chat may allocate an ID before the first message is sent.
        guard !isPrivateChat, !loadedState.messages.isEmpty else { return nil }
        return loadedState.conversation
    }
}
