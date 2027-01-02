//
//  OpenClientApp.swift
//  openclient-llm-macOS
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

@main
struct OpenClientApp: App {
    // MARK: - Properties

    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    private let appearance = ManageAppearanceUseCase()

    // MARK: - Init

    init() {
        AppTips.configure()
        RevenueCatManager.configure()
    }

    // MARK: - View

    var body: some Scene {
        Window(String(localized: "OpenClient"), id: "main") {
            MainWindowContent(appDelegate: appDelegate)
        }
        .defaultSize(width: 800, height: 600)
        .onChange(of: appearance.theme, initial: true) { _, theme in
            appDelegate.applyTheme(theme)
        }
        .onChange(of: appearance.showInMenuBar, initial: true) { _, enabled in
            appDelegate.setMenuBarEnabled(enabled)
        }
        .commands {
            AppCommands()
        }
    }
}

// MARK: - MainWindowContent

private struct MainWindowContent: View {
    @Environment(\.openWindow) private var openWindow

    let appDelegate: AppDelegate

    var body: some View {
        LaunchView()
            .frame(minWidth: 800, minHeight: 600)
            .onAppear {
                appDelegate.setOpenMainWindowAction {
                    openWindow(id: "main")
                }
            }
            .onOpenURL { url in appDelegate.handle(url: url) }
    }
}
