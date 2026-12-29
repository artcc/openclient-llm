//
//  ModelsViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import Foundation

@Observable
@MainActor
final class ModelsViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case refreshTapped
        case deviceModelAction(DeviceModelEntry.Action, DeviceModelEntry)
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
        var isServerConfigured = true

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

    var deviceEntries: [DeviceModelEntry] { manageDeviceModelsUseCase.entries }
    var deviceInventoryError: String? { manageDeviceModelsUseCase.inventoryError }
    var deviceStorageBytes: Int64? { manageDeviceModelsUseCase.totalBytes }
    var isResettingDeviceModels: Bool { manageDeviceModelsUseCase.isResetting }

    func isDeviceModelInUse(_ modelID: String) -> Bool { manageDeviceModelsUseCase.isInUse(modelID) }

    var isLoadingModels: Bool {
        guard case .loaded(let loaded) = state else { return true }
        return loaded.isRefreshing || deviceTask != nil
    }

    var selectedModelID: String? {
        guard case .loaded(let loaded) = state else { return loadingSelection }
        return loaded.selectedModelId
    }

    private let fetchModelsUseCase: FetchModelsUseCaseProtocol
    private let manageDeviceModelsUseCase: ManageDeviceModelsUseCaseProtocol
    private let settingsManager: SettingsManagerProtocol
    private var loadingSelection: String?
    @ObservationIgnored private var serverTask: Task<Void, Never>?
    private var deviceTask: Task<Void, Never>?
    @ObservationIgnored private var configurationChanges: AnyCancellable?
    @ObservationIgnored private var modelRemovals: AnyCancellable?
    @ObservationIgnored private var selectionChanges: AnyCancellable?
    private var hasStartedInitialLoad = false

    // MARK: - Init

    init(
        state: State = .loading,
        fetchModelsUseCase: FetchModelsUseCaseProtocol = FetchModelsUseCase(),
        settingsManager: SettingsManagerProtocol = SettingsManager(),
        manageDeviceModelsUseCase: ManageDeviceModelsUseCaseProtocol = ManageDeviceModelsUseCase()
    ) {
        self.state = state
        self.fetchModelsUseCase = fetchModelsUseCase
        self.settingsManager = settingsManager
        self.manageDeviceModelsUseCase = manageDeviceModelsUseCase
        selectionChanges = NotificationCenter.default.publisher(for: .selectedModelDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.reloadSelection() }
        modelRemovals = manageDeviceModelsUseCase.modelRemovals.sink { [weak self] id in
            guard let self, self.selectedModelID == id else { return }
            self.reloadSelection()
        }
        configurationChanges = NotificationCenter.default.publisher(for: .serverConfigurationDidChange)
            .merge(with: NotificationCenter.default.publisher(for: .appDataDidReset))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.hasStartedInitialLoad else { return }
                self.refreshDeviceModels()
                self.loadModels()
            }
    }

    isolated deinit {
        serverTask?.cancel()
        deviceTask?.cancel()
    }

    // MARK: - Input functions

    func send(_ event: Event) {
        switch event {
        case .viewAppeared, .refreshTapped:
            refreshModels(for: event)
        case .deviceModelAction(let action, let entry):
            manageDeviceModelsUseCase.perform(action, for: entry)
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
        if serverTask == nil { send(.refreshTapped) }
        let server = serverTask
        await deviceTask?.value
        await server?.value
    }
}

// MARK: - Private

private extension ModelsViewModel {
    func refreshModels(for event: Event) {
        refreshDeviceModels()
        if case .refreshTapped = event {
            refreshServer()
        } else if !hasStartedInitialLoad {
            loadModels()
        } else {
            reloadSelection()
        }
    }

    func reloadSelection() {
        switch state {
        case .loading:
            loadingSelection = settingsManager.getSelectedModelId()
        case .loaded(var loaded):
            loaded.selectedModelId = settingsManager.getSelectedModelId()
            state = .loaded(loaded)
        }
    }

    func refreshDeviceModels() {
        deviceTask?.cancel()
        deviceTask = Task { [weak self, manageDeviceModelsUseCase] in
            guard !Task.isCancelled else { return }
            await manageDeviceModelsUseCase.refresh()
            guard !Task.isCancelled else { return }
            self?.deviceTask = nil
        }
    }

    func loadModels() {
        hasStartedInitialLoad = true
        loadingSelection = settingsManager.getSelectedModelId()
        state = .loading
        refreshServer()
    }

    func refreshServer() {
        if case .loaded(var loadedState) = state {
            loadedState.isRefreshing = true
            loadedState.errorMessage = nil
            state = .loaded(loadedState)
        }
        serverTask?.cancel()
        serverTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            await self?.performRefresh()
            guard !Task.isCancelled else { return }
            self?.serverTask = nil
        }
    }

    func selectModel(_ model: LLMModel) {
        if LLMModel.isDeviceID(model.id) {
            guard model.isOnDevice, manageDeviceModelsUseCase.readyModels.contains(model) else { return }
        }
        switch state {
        case .loading:
            guard model.isOnDevice else { return }
            loadingSelection = model.id
        case .loaded(var loadedState):
            loadedState.selectedModelId = model.id
            state = .loaded(loadedState)
        }
        settingsManager.setSelectedModelId(model.id)
    }

    func updateModelCapabilities(_ capabilities: [LLMModel.Capability]?, for modelId: String, serverBaseURL: String) {
        guard !LLMModel.isDeviceID(modelId) else { return }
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
        guard fetchModelsUseCase.isConfigured else {
            state = .loaded(LoadedState(
                selectedModelId: settingsManager.getSelectedModelId(), isServerConfigured: false
            ))
            return
        }
        let serverBaseURL = settingsManager.getServerBaseURL()
        do {
            let models = try await fetchModelsUseCase.execute()
            guard !Task.isCancelled, settingsManager.getServerBaseURL() == serverBaseURL else { return }
            state = .loaded(loadedState(from: models, serverBaseURL: serverBaseURL))
        } catch {
            guard !Task.isCancelled, settingsManager.getServerBaseURL() == serverBaseURL else { return }
            var failed = LoadedState(
                serverBaseURL: serverBaseURL,
                selectedModelId: settingsManager.getSelectedModelId(),
                selectedVisionModelId: settingsManager.getSelectedVisionModelId(),
                selectedImageGenerationModelId: settingsManager.getSelectedImageGenerationModelId()
            )
            if case .loaded(let current) = state, current.serverBaseURL == serverBaseURL {
                failed = current
            }
            failed.isRefreshing = false
            failed.errorMessage = String(localized: "Could not load server models. Check your connection and settings.")
            state = .loaded(failed)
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
}
