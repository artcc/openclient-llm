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
            guard let scope = current.modelCatalogScope, !scope.isEmpty,
                  scope == settingsManager.getMCPAuthorizationScope(),
                  let url = URLComponents(string: settingsManager.getServerBaseURL()),
                  let scheme = url.scheme, ["http", "https"].contains(scheme.lowercased()),
                  let host = url.host, !host.isEmpty else { return nil }
            let server = "\(scheme)://\(host)" + (url.port.map { ":\($0)" } ?? "")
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
        guard let consent else { return !current.isDeviceChat }
        return consent == voiceOffer(for: action, in: current)
    }
}
