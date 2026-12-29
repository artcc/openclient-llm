//
//  ConversationListViewModel+Observe.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 17/07/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

extension ConversationListViewModel.LoadedState {
    mutating func reconcileSelection() {
        guard let selected = selectedConversation else { return }
        selectedConversation = conversations.first { $0.id == selected.id }
    }
}

extension ConversationListViewModel {
    func refresh() { runUntilReset { [self] in await refreshAsync() } }

    func refreshAsync() async { await synchronizeAndReloadConversations() }

    func invalidateRetries() {
        syncGeneration += 1
        cloudRetryTask?.cancel()
        cloudRetryTask = nil
    }

    func scheduleCloudRetry(for result: ConversationSyncResult, attempt: Int) {
        if attempt == 0 { cloudRetryTask?.cancel() }
        cloudRetryTask = nil
        guard result == .pendingDownload, attempt < cloudRetryDelays.count, cloudSettings.isEnabled else { return }
        let delay = cloudRetryDelays[attempt]
        let generation = syncGeneration
        cloudRetryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, generation == syncGeneration, cloudSettings.isEnabled else { return }
            await synchronizeAndReloadConversations(retryAttempt: attempt + 1)
        }
    }

    func observeConversationUpdated() -> Task<Void, Never> {
        let notifications = NotificationCenter.default.notifications(named: .conversationDidUpdate)
        return Task { [weak self] in
            for await _ in notifications {
                guard let self else { return }
                await self.reloadConversations()
            }
        }
    }

}
