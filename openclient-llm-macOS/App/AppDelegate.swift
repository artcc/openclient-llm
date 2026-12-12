//
//  AppDelegate.swift
//  openclient-llm-macOS
//
//  Created by Arturo Carretero Calvo on 10/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import AppKit

// MARK: - Delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // MARK: - Properties

    private let menuBarManager = MenuBarManager()
    private let conversationCloudObserver = ConversationCloudObserver.shared

    // MARK: - NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarManager.setUp()
        conversationCloudObserver.start()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        conversationCloudObserver.start()

        if WidgetControlStore.consumePendingNewChat() {
            ShortcutManager.shared.pendingAction = .newChat
        }
    }

    func setOpenMainWindowAction(_ action: @escaping @MainActor () -> Void) {
        menuBarManager.setOpenMainWindowAction(action)
    }
}
