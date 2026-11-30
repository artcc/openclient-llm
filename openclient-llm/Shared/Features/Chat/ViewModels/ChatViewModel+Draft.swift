//
//  ChatViewModel+Draft.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel {
    struct PendingDraft {
        let text: String
        let parentRevision: Date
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
        pendingDrafts[conversation.id] = PendingDraft(text: text, parentRevision: conversation.updatedAt)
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
                try draftStore.save(text: draft.text, for: id, parentRevision: draft.parentRevision)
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
            loadedState.inputText = try pendingDrafts[id]?.text ?? draftStore.record(for: id)?.text ?? ""
        } catch {
            loadedState.errorMessage = String(localized: "The draft could not be loaded.")
        }
    }

    func refreshDraft(for changedId: UUID? = nil) {
        guard case .loaded(var loadedState) = state, let id = draftConversation(in: loadedState)?.id,
              changedId == nil || changedId == id, pendingDrafts[id] == nil else { return }
        let previousText = loadedState.inputText
        let previousError = loadedState.errorMessage
        restoreDraft(in: &loadedState)
        guard loadedState.inputText != previousText || loadedState.errorMessage != previousError else { return }
        if loadedState.inputText != previousText { loadedState.inputRevision += 1 }
        state = .loaded(loadedState)
    }

    func draftConversation(in loadedState: LoadedState) -> Conversation? {
        // New Chat may allocate an ID before the first message is sent.
        guard !isPrivateChat, !loadedState.messages.isEmpty else { return nil }
        return loadedState.conversation
    }
}
