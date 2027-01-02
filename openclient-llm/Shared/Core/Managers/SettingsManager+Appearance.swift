//
//  SettingsManager+Appearance.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// Different windows use different managers over the same defaults. Invalidate reads without caching values.
@Observable
private final class AppearanceChanges {
    var theme = 0
    var menuBar = 0
    var bubbles = 0
}

extension SettingsManager {
    private static let changes = AppearanceChanges()
    static let appThemeKey = "appTheme"
    private static let showInMenuBarKey = "showInMenuBar"
    static let messageBubbleColorKey = "messageBubbleColor"

    var appTheme: AppTheme {
        get {
            _ = Self.changes.theme
            return defaults.string(forKey: Self.appThemeKey).flatMap(AppTheme.init(rawValue:)) ?? .system
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.appThemeKey)
            Self.changes.theme &+= 1
        }
    }

    var showInMenuBar: Bool {
        get {
            _ = Self.changes.menuBar
            return defaults.object(forKey: Self.showInMenuBarKey) as? Bool ?? true
        }
        set {
            defaults.set(newValue, forKey: Self.showInMenuBarKey)
            Self.changes.menuBar &+= 1
        }
    }

    var messageBubbleColor: MessageBubbleColor {
        get {
            _ = Self.changes.bubbles
            return defaults.string(forKey: Self.messageBubbleColorKey)
                .flatMap(MessageBubbleColor.init(rawValue:)) ?? MessageBubbleColor()
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.messageBubbleColorKey)
            Self.changes.bubbles &+= 1
        }
    }

    func resetAppearance() {
        defaults.removeObject(forKey: Self.appThemeKey)
        defaults.removeObject(forKey: Self.showInMenuBarKey)
        defaults.removeObject(forKey: Self.messageBubbleColorKey)
        Self.changes.theme &+= 1
        Self.changes.menuBar &+= 1
        Self.changes.bubbles &+= 1
    }
}
