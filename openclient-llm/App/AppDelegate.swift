//
//  AppDelegate.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 06/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    // MARK: - Properties

    private let conversationCloudObserver = ConversationCloudObserver.shared

    // MARK: - UIApplication

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.shortcutItems = [
            UIApplicationShortcutItem(
                type: ShortcutAction.newChat.rawValue,
                localizedTitle: String(localized: "New Chat"),
                localizedSubtitle: String(localized: "Start a new conversation"),
                icon: UIApplicationShortcutIcon(type: .compose)
            ),
            UIApplicationShortcutItem(
                type: ShortcutAction.newPrivateChat.rawValue,
                localizedTitle: String(localized: "New Private Chat"),
                localizedSubtitle: String(localized: "Chat without saving history"),
                icon: UIApplicationShortcutIcon(systemImageName: "lock.fill")
            ),
            UIApplicationShortcutItem(
                type: ShortcutAction.search.rawValue,
                localizedTitle: String(localized: "Search"),
                localizedSubtitle: String(localized: "Find a conversation"),
                icon: UIApplicationShortcutIcon(type: .search)
            )
        ]

        conversationCloudObserver.start()

        return true
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        conversationCloudObserver.start()
    }

    // MARK: - Scene Configuration

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self

        return config
    }
}
