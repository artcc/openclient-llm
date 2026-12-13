//
//  SettingsManager+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension SettingsManager {
    func getEnabledSkillIds() -> [String] {
        defaults.stringArray(forKey: Keys.enabledSkillIds) ?? []
    }

    func setEnabledSkillIds(_ ids: [String]) {
        guard Set(getEnabledSkillIds()) != Set(ids) else { return }
        defaults.set(ids.sorted(), forKey: Keys.enabledSkillIds)
        NotificationCenter.default.post(name: .skillSettingsDidChange, object: nil)
    }
}
