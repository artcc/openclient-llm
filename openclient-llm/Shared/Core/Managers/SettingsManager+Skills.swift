//
//  SettingsManager+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

protocol SkillSettingsProtocol: SettingsManagerProtocol {
    var skillPreferences: [String: [String: String]] { get nonmutating set }
}

extension SettingsManager: SkillSettingsProtocol {
    static let skillPreferencesKey = "skillPreferences"

    // Both dictionary keys and values are opaque digests. Never store names, paths or package content.
    var skillPreferences: [String: [String: String]] {
        get { defaults.dictionary(forKey: Self.skillPreferencesKey) as? [String: [String: String]] ?? [:] }
        set { defaults.set(newValue, forKey: Self.skillPreferencesKey) }
    }
}
