//
//  SettingsManager+ModelConfiguration.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/10/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension SettingsManager {
    private static let selectedModelKey = "selectedModelId"
    private static let modelConfigurationKey = "globalChatModelConfiguration"

    var requiresModelSelection: Bool {
        defaults.dictionary(forKey: Self.selectedModelKey)?["requiresSelection"] as? Bool == true
    }

    func getSelectedModelId() -> String? {
        if let id = defaults.dictionary(forKey: Self.selectedModelKey)?["onDevice"] as? String,
           LLMModel.isDeviceID(id) { return id }
        return serverSelection(forKey: Self.selectedModelKey)
    }

    func setSelectedModelId(_ value: String?) {
        defer { NotificationCenter.default.post(name: .selectedModelDidChange, object: nil) }
        // An explicitly cleared default must not behave like a fresh install with automatic server selection.
        guard let value else {
            defaults.set(["requiresSelection": true], forKey: Self.selectedModelKey)
            return
        }
        if LLMModel.isDeviceID(value) {
            defaults.set(["onDevice": value], forKey: Self.selectedModelKey)
        } else {
            defaults.set(LLMModel.serverWireID(for: value), forKey: Self.selectedModelKey)
        }
    }

    func resetSelectedModel() {
        defaults.removeObject(forKey: Self.selectedModelKey)
    }

    func getGlobalChatModelConfiguration() -> ChatModelConfiguration {
        guard let data = defaults.data(forKey: Self.modelConfigurationKey) else { return .default }
        do {
            return try JSONDecoder().decode(ChatModelConfiguration.self, from: data)
        } catch {
            LogManager.error("Unable to decode global chat model configuration")
            return .default
        }
    }

    func setGlobalChatModelConfiguration(_ configuration: ChatModelConfiguration) {
        do {
            let data = try JSONEncoder().encode(configuration)
            defaults.set(data, forKey: Self.modelConfigurationKey)
            NotificationCenter.default.post(name: .chatModelConfigurationDidChange, object: nil)
        } catch {
            LogManager.error("Unable to encode global chat model configuration")
        }
    }

    func resetGlobalChatModelConfiguration() {
        defaults.removeObject(forKey: Self.modelConfigurationKey)
        NotificationCenter.default.post(name: .chatModelConfigurationDidChange, object: nil)
    }
}
