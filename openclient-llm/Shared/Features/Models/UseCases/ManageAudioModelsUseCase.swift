//
//  ManageAudioModelsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

struct AudioModelPreferences {
    let speech: String?
    let transcription: String
    let realtime: String?
    let voices: [String: String]
}

@MainActor
protocol ManageAudioModelsUseCaseProtocol {
    func restoreDefaults(from models: [LLMModel]) -> AudioModelPreferences
    func selectSpeech(_ id: String)
    func selectTranscription(_ id: String)
    func selectRealtime(_ id: String)
    func normalizedVoice(_ voice: String) -> String?
    func selectVoice(_ voice: String, for modelID: String)
}

struct ManageAudioModelsUseCase: ManageAudioModelsUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    func selectSpeech(_ id: String) { settings.setSelectedTTSModelId(id) }
    func selectTranscription(_ id: String) { settings.setSelectedSTTModelId(id) }
    func selectRealtime(_ id: String) { settings.setSelectedRealtimeModelId(id) }
    func normalizedVoice(_ voice: String) -> String? { SettingsManager.normalizedTTSVoiceId(voice) }
    func selectVoice(_ voice: String, for modelID: String) {
        settings.setSelectedTTSVoice(voice, forModelId: modelID)
    }

    // Only the Models screen persists missing defaults. Chat resolves them without writing.
    func restoreDefaults(from models: [LLMModel]) -> AudioModelPreferences {
        let resolved = ResolveAudioModelIdsUseCase(settingsManager: settings).execute(from: models)
        if let id = resolved.ttsModelId, id != settings.getSelectedTTSModelId() { selectSpeech(id) }
        if resolved.transcriptionModelId != settings.getSelectedSTTModelId() {
            selectTranscription(resolved.transcriptionModelId)
        }

        let saved = settings.getSelectedRealtimeModelId()
        let realtime = models.first { $0.mode == .realtime && $0.id == saved } ?? models.first { $0.mode == .realtime }
        if let id = realtime?.id, id != saved { selectRealtime(id) }

        var voices: [String: String] = [:]
        for model in models where model.mode == .audioSpeech {
            voices[model.id] = settings.getSelectedTTSVoice(forModelId: model.id)
        }
        return AudioModelPreferences(
            speech: resolved.ttsModelId, transcription: resolved.transcriptionModelId,
            realtime: realtime?.id, voices: voices
        )
    }
}
