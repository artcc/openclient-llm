//
//  OpenClientApp.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

@main
struct OpenClientApp: App {
    // MARK: - Properties

    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private let appearance = ManageAppearanceUseCase()
    @State private var isObscured = false

    @Environment(\.scenePhase) private var scenePhase

    private let displayPreferences = ManageDisplayPreferencesUseCase()

    // MARK: - Init

    init() {
        AppTips.configure()
        RevenueCatManager.configure()
    }

    // MARK: - View

    var body: some Scene {
        WindowGroup {
            LaunchView()
                .overlay {
                    if isObscured {
                        PrivacyScreenView()
                            .animation(.easeInOut(duration: 0.2), value: isObscured)
                    }
                }
                .preferredColorScheme(appearance.theme.colorScheme)
                .onChange(of: scenePhase) { _, newPhase in
                    guard displayPreferences.isPrivacyScreenEnabled else { return }
                    switch newPhase {
                    case .active:
                        isObscured = false
                    case .inactive, .background:
                        isObscured = true
                    @unknown default:
                        break
                    }
                }
        }
    }
}

private extension AppTheme {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
