//
//  ChatViewModel+WebSearch.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 05/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - Web Search helpers

extension ChatViewModel {
    func makeSearchTool(for state: LoadedState) -> WebSearchTool {
        let useCase = webSearchUseCase ?? WebSearchUseCase(
            apiClient: makeChatAPIClient(chatID: state.chatID), settingsManager: settingsManager
        )
        guard let consent = state.deviceToolConsent else { return WebSearchTool(webSearchUseCase: useCase) }
        let name = settingsManager.getWebSearchToolName()
        return WebSearchTool(webSearchUseCase: useCase) { [weak self] in
            guard let self, case .loaded(let current) = self.state else { return false }
            return current.deviceToolConsent == consent && current.effectiveSearch
                && !name.isEmpty && self.settingsManager.getWebSearchToolName() == name
                && self.allowsServerTools(in: current)
        }
    }

    func toggleWebSearch() {
        guard case .loaded(var loadedState) = state,
              allowsServerTools(in: loadedState),
              loadedState.selectedModel?.capabilities.contains(.functionCalling) == true,
              settingsManager.getIsBuiltInToolEnabled(.webSearch),
              loadedState.isWebSearchToolConfigured else { return }
        let newValue = !loadedState.isWebSearchEnabled
        setWebSearchEnabledUseCase.execute(newValue)
        loadedState.isWebSearchEnabled = newValue
        if loadedState.isDeviceChat { state = .loaded(loadedState) }
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
        log(.init(.debug, "webSearch toggled: \(newValue)"))
    }
}
