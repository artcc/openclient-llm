//
//  ChatViewModel+SpeechConsent.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ChatViewModel {
    enum VoiceAction {
        case record
        case speak
    }

    enum VoiceDestination: Equatable {
        case appleSpeech
        case transcription(server: String, scope: String)
        case synthesis(server: String, scope: String)
    }

    struct VoiceConsent: Equatable {
        let chatID: UUID
        let modelID: String
        let audioModelID: String
        let destination: VoiceDestination
    }

    func voiceOffer(for action: VoiceAction, in current: LoadedState) -> VoiceConsent? {
        guard current.isDeviceChat, let modelID = current.selectedModel?.id ?? current.unavailableDeviceID,
              let audioModelID = action == .record ? current.transcriptionModelId : current.ttsModelId else {
            return nil
        }

        let destination: VoiceDestination
        if action == .record && audioModelID == LLMModel.appleSpeechRecognition.id {
            destination = .appleSpeech
        } else {
            guard let scope = current.modelCatalogScope,
                  let server = preferences.identity.origin(for: .voice, scope: scope) else { return nil }
            destination = action == .record
                ? .transcription(server: server, scope: scope)
                : .synthesis(server: server, scope: scope)
        }
        return VoiceConsent(
            chatID: current.chatID, modelID: modelID, audioModelID: audioModelID, destination: destination
        )
    }

    func allowsVoice(_ action: VoiceAction, consent: VoiceConsent?) -> Bool {
        guard case .loaded(let current) = state else { return false }
        guard let consent else {
            guard !current.isDeviceChat else { return false }
            if action == .record, current.transcriptionModelId == LLMModel.appleSpeechRecognition.id { return true }
            // A server change may already be committed while its catalog notification is still queued.
            guard let scope = current.modelCatalogScope else { return true }
            return !scope.isEmpty && scope == preferences.identity.scope
        }
        return consent == voiceOffer(for: action, in: current)
    }
}
