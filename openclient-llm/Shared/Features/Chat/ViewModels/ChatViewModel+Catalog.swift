//
//  ChatViewModel+Catalog.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel {
    func publishLocalCatalogIfReady() {
        guard case .loading = state, loadTask != nil else { return }
        let saved = pendingConversation?.modelId ?? ""
        let preferred = saved.isEmpty ? getChatPreferencesUseCase.getSelectedModelId() ?? "" : saved
        let local = manageDeviceModelsUseCase.readyModels
        let awaitingSelection = saved.isEmpty && getChatPreferencesUseCase.requiresModelSelection
        if !local.isEmpty || LLMModel.isDeviceID(preferred) || awaitingSelection {
            publishInitialState(models: local, localOnly: true)
        }
    }

    func fetchAndBuildServerCatalog() async {
        guard fetchModelsUseCase.isConfigured else {
            if case .loading = state {
                publishInitialState(models: manageDeviceModelsUseCase.readyModels, localOnly: true)
            }
            loadTask = nil
            return
        }
        let catalogScope = preferences.identity.scope
        observedMCPAuthorizationScope = catalogScope
        var resolvedModels: [LLMModel] = []
        var modelError: String?

        do {
            resolvedModels = try await fetchModelsUseCase.execute()
        } catch {
            modelError = error.localizedDescription
        }

        guard !Task.isCancelled else { return }
        guard catalogScope == preferences.identity.scope else {
            loadTask = Task { await fetchAndBuildServerCatalog() }
            return
        }
        finishServerCatalog(resolvedModels, scope: catalogScope, error: modelError)
    }

    func finishServerCatalog(_ models: [LLMModel], scope: String, error: String?) {
        if case .loaded(var current) = state {
            mergeServerCatalog(models, scope: scope, error: error, into: &current)
            state = .loaded(current)
        } else {
            publishInitialState(models: models + manageDeviceModelsUseCase.readyModels, error: error)
        }
        loadTask = nil
        refreshMCPTools()
        refreshSkills()
    }
}
