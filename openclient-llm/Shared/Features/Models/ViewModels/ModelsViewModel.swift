//
//  ModelsViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class ModelsViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case refreshTapped
        case modelTapped(LLMModel)
        case ttsModelTapped(LLMModel)
        case sttModelTapped(LLMModel)
        case realtimeModelTapped(LLMModel)
        case visionModelSelected(String?)
        case imageGenerationModelSelected(String?)
        case voiceSelected(String, forModelId: String)
        case modelCapabilitiesChanged(String, [LLMModel.Capability]?, serverBaseURL: String)
    }

    enum State: Equatable {
        case loading
        case loaded(LoadedState)
    }

    struct LoadedState: Equatable {
        var models: [LLMModel] = []
        var serverBaseURL: String = ""
        var selectedModelId: String?
        var selectedTTSModelId: String?
        var selectedSTTModelId: String?
        var selectedRealtimeModelId: String?
        var selectedVisionModelId: String?
        var selectedImageGenerationModelId: String?
        var selectedTTSVoices: [String: String] = [:]
        var errorMessage: String?
        var isRefreshing: Bool = false

        var visionModels: [LLMModel] {
            models.filter(\.isVisionSpecialist)
        }

        var imageGenerationModels: [LLMModel] {
            models.filter(\.isImageGenerationSpecialist)
        }

        var isSelectedVisionModelUnavailable: Bool {
            guard let selectedVisionModelId else { return false }
            return !visionModels.contains { $0.id == selectedVisionModelId }
        }

        var isSelectedImageModelUnavailable: Bool {
            guard let selectedImageGenerationModelId else { return false }
            return !imageGenerationModels.contains { $0.id == selectedImageGenerationModelId }
        }

        var isSelectedVisionSpecialistUnsupported: Bool {
            models.contains { $0.id == selectedVisionModelId && $0.supportsNativeVision && !$0.isVisionSpecialist }
        }

        var isSelectedImageSpecialistUnsupported: Bool {
            models.contains {
                $0.id == selectedImageGenerationModelId && $0.supportsNativeImageGeneration &&
                    !$0.isImageGenerationSpecialist
            }
        }
    }

    private(set) var state: State

    private let fetchModelsUseCase: FetchModelsUseCaseProtocol
    private let settingsManager: SettingsManagerProtocol
    private var errorDismissTask: Task<Void, Never>?
    private var hasStartedInitialLoad = false

    // MARK: - Init

    init(
        state: State = .loading,
        fetchModelsUseCase: FetchModelsUseCaseProtocol = FetchModelsUseCase(),
        settingsManager: SettingsManagerProtocol = SettingsManager()
    ) {
        self.state = state
        self.fetchModelsUseCase = fetchModelsUseCase
        self.settingsManager = settingsManager
        observeAppDataReset()
    }

    // MARK: - Input functions

    func send(_ event: Event) {
        switch event {
        case .viewAppeared:
            loadModels()
        case .refreshTapped:
            refreshModels()
        case .modelTapped(let model):
            selectModel(model)
        case .ttsModelTapped(let model):
            selectTTSModel(model)
        case .sttModelTapped(let model):
            selectSTTModel(model)
        case .realtimeModelTapped(let model):
            selectRealtimeModel(model)
        case .visionModelSelected(let modelId):
            selectVisionModel(modelId)
        case .imageGenerationModelSelected(let modelId):
            selectImageGenerationModel(modelId)
        case .voiceSelected(let voice, let modelId):
            selectVoice(voice, forModelId: modelId)
        case .modelCapabilitiesChanged(let modelId, let capabilities, let serverBaseURL):
            updateModelCapabilities(capabilities, for: modelId, serverBaseURL: serverBaseURL)
        }
    }

    func refreshAsync() async {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.isRefreshing = true
        loadedState.errorMessage = nil
        state = .loaded(loadedState)
        await performRefresh()
    }
}

// MARK: - Private

private extension ModelsViewModel {
    func loadModels() {
        guard !hasStartedInitialLoad else { return }
        hasStartedInitialLoad = true
        state = .loading

        Task {
            do {
                let serverBaseURL = settingsManager.getServerBaseURL()
                let models = try await fetchModelsUseCase.execute()
                state = .loaded(loadedState(from: models, serverBaseURL: serverBaseURL))
            } catch {
                state = .loaded(LoadedState(
                    selectedVisionModelId: settingsManager.getSelectedVisionModelId(),
                    selectedImageGenerationModelId: settingsManager.getSelectedImageGenerationModelId(),
                    errorMessage: error.localizedDescription
                ))
                scheduleErrorDismiss()
            }
        }
    }

    func refreshModels() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.isRefreshing = true
        loadedState.errorMessage = nil
        state = .loaded(loadedState)

        Task {
            await performRefresh()
        }
    }

    func selectModel(_ model: LLMModel) {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.selectedModelId = model.id
        state = .loaded(loadedState)
        settingsManager.setSelectedModelId(model.id)
    }

    func updateModelCapabilities(_ capabilities: [LLMModel.Capability]?, for modelId: String, serverBaseURL: String) {
        settingsManager.setModelCapabilityOverride(capabilities, for: modelId, serverBaseURL: serverBaseURL)
        guard case .loaded(var loadedState) = state,
              MCPToolInfo.normalizedServerURL(loadedState.serverBaseURL)
                == MCPToolInfo.normalizedServerURL(serverBaseURL),
              let index = loadedState.models.firstIndex(where: { $0.id == modelId }) else { return }
        loadedState.models[index].capabilityOverride = capabilities
        state = .loaded(loadedState)
    }

    func selectTTSModel(_ model: LLMModel) {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.selectedTTSModelId = model.id
        state = .loaded(loadedState)
        settingsManager.setSelectedTTSModelId(model.id)
    }

    func selectSTTModel(_ model: LLMModel) {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.selectedSTTModelId = model.id
        state = .loaded(loadedState)
        settingsManager.setSelectedSTTModelId(model.id)
    }

    func selectRealtimeModel(_ model: LLMModel) {
        guard case .loaded(var loadedState) = state,
              loadedState.models.contains(where: { $0.id == model.id && $0.mode == .realtime }) else { return }
        loadedState.selectedRealtimeModelId = model.id
        state = .loaded(loadedState)
        settingsManager.setSelectedRealtimeModelId(model.id)
    }

    func selectVoice(_ voice: String, forModelId modelId: String) {
        guard case .loaded(var loadedState) = state,
              let voiceId = SettingsManager.normalizedTTSVoiceId(voice) else { return }
        loadedState.selectedTTSVoices[modelId] = voiceId
        state = .loaded(loadedState)
        settingsManager.setSelectedTTSVoice(voiceId, forModelId: modelId)
    }

    func selectVisionModel(_ modelId: String?) {
        guard case .loaded(var loadedState) = state else { return }
        if let modelId {
            guard loadedState.visionModels.contains(where: { $0.id == modelId }) else { return }
        }
        loadedState.selectedVisionModelId = modelId
        state = .loaded(loadedState)
        settingsManager.setSelectedVisionModelId(modelId)
    }

    func selectImageGenerationModel(_ modelId: String?) {
        guard case .loaded(var loadedState) = state else { return }
        if let modelId {
            guard loadedState.imageGenerationModels.contains(where: { $0.id == modelId }) else { return }
        }
        loadedState.selectedImageGenerationModelId = modelId
        state = .loaded(loadedState)
        settingsManager.setSelectedImageGenerationModelId(modelId)
    }

    func performRefresh() async {
        do {
            let serverBaseURL = settingsManager.getServerBaseURL()
            let models = try await fetchModelsUseCase.execute()
            state = .loaded(loadedState(from: models, serverBaseURL: serverBaseURL))
        } catch {
            guard case .loaded(var currentState) = state else { return }
            currentState.isRefreshing = false
            currentState.errorMessage = error.localizedDescription
            state = .loaded(currentState)
            scheduleErrorDismiss()
        }
    }

    func loadedState(from models: [LLMModel], serverBaseURL: String) -> LoadedState {
        let allModels = [LLMModel.appleSpeechRecognition] + models
        return LoadedState(
            models: allModels,
            serverBaseURL: serverBaseURL,
            selectedModelId: settingsManager.getSelectedModelId(),
            selectedTTSModelId: selectDefaultModel(
                from: models, mode: .audioSpeech, savedModelId: settingsManager.getSelectedTTSModelId(),
                save: settingsManager.setSelectedTTSModelId
            ),
            selectedSTTModelId: resolveSelectedSTTModelId(from: allModels),
            selectedRealtimeModelId: selectDefaultModel(
                from: models, mode: .realtime, savedModelId: settingsManager.getSelectedRealtimeModelId(),
                save: settingsManager.setSelectedRealtimeModelId
            ),
            selectedVisionModelId: settingsManager.getSelectedVisionModelId(),
            selectedImageGenerationModelId: settingsManager.getSelectedImageGenerationModelId(),
            selectedTTSVoices: buildTTSVoices(from: models)
        )
    }

    func selectDefaultModel(
        from models: [LLMModel], mode: LLMModel.Mode, savedModelId: String?, save: (String?) -> Void
    ) -> String? {
        if let savedModelId, models.contains(where: { $0.id == savedModelId && $0.mode == mode }) {
            return savedModelId
        }
        guard let model = models.first(where: { $0.mode == mode }) else { return nil }
        save(model.id)
        return model.id
    }

    func resolveSelectedSTTModelId(from models: [LLMModel]) -> String {
        let savedModelId = settingsManager.getSelectedSTTModelId()
        if let savedModelId, models.contains(where: {
            $0.id == savedModelId && $0.mode == .audioTranscription
        }) {
            return savedModelId
        }

        let defaultModelId = LLMModel.appleSpeechRecognition.id
        settingsManager.setSelectedSTTModelId(defaultModelId)
        return defaultModelId
    }

    func buildTTSVoices(from models: [LLMModel]) -> [String: String] {
        var voices: [String: String] = [:]
        for model in models where model.mode == .audioSpeech {
            voices[model.id] = settingsManager.getSelectedTTSVoice(forModelId: model.id)
        }
        return voices
    }

    func scheduleErrorDismiss() {
        errorDismissTask?.cancel()
        errorDismissTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, case .loaded(var currentState) = state else { return }
            currentState.errorMessage = nil
            state = .loaded(currentState)
        }
    }

    func observeAppDataReset() {
        Task { [weak self] in
            let notifications = NotificationCenter.default
                .notifications(named: .appDataDidReset)
            for await _ in notifications {
                guard let self else { return }
                await MainActor.run {
                    self.hasStartedInitialLoad = false
                    self.loadModels()
                }
            }
        }
    }
}
