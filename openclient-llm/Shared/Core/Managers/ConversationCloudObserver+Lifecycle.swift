//
//  ConversationCloudObserver+Lifecycle.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 11/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ConversationCloudObserver {
    func observeLifecycleChanges() {
        let intentObserver = notificationCenter.addObserver(
            forName: .cloudSyncIntentDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            // Settings coordinates its own transition with account approval and the conflict handler.
            guard notification.object as? CloudSyncIntentSource != .settings else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.settingsManager.getIsCloudSyncEnabled() {
                    self.start()
                } else {
                    self.stop()
                }
            }
        }
        let identityObserver = notificationCenter.addObserver(
            forName: NSNotification.Name.NSUbiquityIdentityDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.metadataReadiness.reset()
                self.stop()
                self.start()
            }
        }
        let draftObserver = notificationCenter.addObserver(
            forName: .chatDraftDidChangeLocally,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.settingsManager.getIsCloudSyncEnabled() else { return }
                self.handleMetadataChange()
            }
        }
        lifecycleObservers = [intentObserver, identityObserver, draftObserver]
    }
}
