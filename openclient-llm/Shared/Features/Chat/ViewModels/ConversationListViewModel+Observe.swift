//
//  ConversationListViewModel+Observe.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 17/07/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

extension ConversationListViewModel {
    func observeAppDataReset(_ events: AppDataResetEventsUseCaseProtocol) {
        resetObservation = Task { [weak self] in
            let notifications = events.resets()
            for await _ in notifications {
                guard !Task.isCancelled, let self else { return }
                hasStartedInitialLoad = false
                loadData()
            }
        }
    }

    func observeConversationUpdated() {
        Task { [weak self] in
            let notifications = NotificationCenter.default
                .notifications(named: .conversationDidUpdate)
            for await _ in notifications {
                guard let self else { return }
                await self.reloadConversations()
            }
        }
    }

}
