//
//  SettingsManager+Appearance.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension SettingsManager {
    static let appThemeKey = "appTheme"
    static let messageBubbleColorKey = "messageBubbleColor"

    var appTheme: AppTheme {
        get { defaults.string(forKey: Self.appThemeKey).flatMap(AppTheme.init(rawValue:)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Self.appThemeKey) }
    }

    var messageBubbleColor: MessageBubbleColor {
        get {
            defaults.string(forKey: Self.messageBubbleColorKey)
                .flatMap(MessageBubbleColor.init(rawValue:)) ?? MessageBubbleColor()
        }
        set { defaults.set(newValue.rawValue, forKey: Self.messageBubbleColorKey) }
    }

    func resetAppearance() {
        defaults.removeObject(forKey: Self.appThemeKey)
        defaults.removeObject(forKey: Self.messageBubbleColorKey)
    }
}
