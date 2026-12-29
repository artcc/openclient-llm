//
//  ChatViewModel+SpeechPlayback.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

enum ChatSpeechPlayback: Equatable {
    case idle
    case preparing(UUID)
    case playing(UUID)

    var messageID: UUID? {
        switch self {
        case .idle: nil
        case .preparing(let id), .playing(let id): id
        }
    }
}

extension ChatViewModel.LoadedState {
    func generatingMessageID(activeID: UUID?) -> UUID? {
        isStreaming ? (activeID ?? messages.last?.id) : nil
    }
}

extension ChatViewModel {
    struct SpeechOperation {
        let id = UUID()
        let text: String
    }

    func speakMessage(_ message: ChatMessage, consent: VoiceConsent? = nil) {
        guard !isPreparingAppHandoff, allowsVoice(.speak, consent: consent),
              case .loaded(var current) = state, let model = current.ttsModelId,
              let source = current.messages.first(where: { $0.id == message.id }),
              source.role == .assistant, !source.content.isEmpty,
              consent == nil || source.content == message.content,
              current.generatingMessageID(activeID: activeAssistantMessageId) != source.id else { return }

        cancelSpeech(in: &current)
        let operation = SpeechOperation(text: source.content)
        speechOperation = operation
        current.speechPlayback = .preparing(source.id)
        state = .loaded(current)

        let synthesis = speechSynthesis(chatID: current.chatID, consent: consent)
        let voice = getChatPreferencesUseCase.getSelectedTTSVoice(forModelId: model)
        let reading = ReadAloudUseCase(synthesis: synthesis, player: playAudioUseCase, model: model, voice: voice)
        speechTask = Task { [weak self, messageID = source.id] in
            do {
                try await reading.execute(text: operation.text, messageID: messageID) { [weak self] phase in
                    guard let self, speechOperation?.id == operation.id, case .loaded(var current) = state else {
                        return
                    }
                    let playback: ChatSpeechPlayback = phase == .playing ? .playing(messageID) : .preparing(messageID)
                    guard current.speechPlayback != playback else { return }
                    current.speechPlayback = playback
                    state = .loaded(current)
                }
                self?.finishSpeech(operationID: operation.id)
            } catch {
                self?.finishSpeech(operationID: operation.id, error: error)
            }
        }
    }

    private func speechSynthesis(chatID: UUID, consent: VoiceConsent?) -> any SynthesizeSpeechUseCaseProtocol {
        let synthesis = synthesizeSpeechUseCase ?? preferences.media.speech(chatID: chatID)
        let scope = consent == nil ? preferences.identity.scope : nil
        return AuthorizedSpeechSynthesis(synthesis: synthesis) { [weak self] in
            guard let self, allowsVoice(.speak, consent: consent) else { return false }
            guard let scope else { return true }
            return !scope.isEmpty && scope == preferences.identity.scope
        }
    }

    func stopSpeaking(messageID: UUID? = nil) {
        guard speechOperation != nil, case .loaded(var current) = state,
              messageID == nil || current.speakingMessageId == messageID else { return }
        cancelSpeech(in: &current)
        state = .loaded(current)
    }

    func cancelSpeechIfSourceChanged(in current: inout LoadedState) {
        guard let speechOperation, let messageID = current.speakingMessageId,
              !current.messages.contains(where: {
                  $0.id == messageID && $0.role == .assistant && $0.content == speechOperation.text
              }) else { return }
        cancelSpeech(in: &current)
    }

    func cancelSpeech(in current: inout LoadedState) {
        guard speechOperation != nil else { return }
        speechOperation = nil
        speechTask?.cancel()
        speechTask = nil
        playAudioUseCase.stop()
        current.speechPlayback = .idle
    }

    private func finishSpeech(operationID: UUID, error: (any Error)? = nil) {
        guard speechOperation?.id == operationID, case .loaded(var current) = state else { return }
        speechOperation = nil
        speechTask = nil
        current.speechPlayback = .idle
        if let error, !(error is CancellationError) {
            current.errorMessage = error.localizedDescription
            state = .loaded(current)
            scheduleErrorDismiss()
        } else {
            state = .loaded(current)
        }
    }
}

// Read Aloud can request further clips after playback starts. Revalidate each one against the original consent.
@MainActor
private struct AuthorizedSpeechSynthesis: SynthesizeSpeechUseCaseProtocol {
    let synthesis: any SynthesizeSpeechUseCaseProtocol
    let isAuthorized: @MainActor @Sendable () -> Bool

    func execute(text: String, model: String, voice: String) async throws -> Data {
        guard isAuthorized() else { throw CancellationError() }
        let data = try await synthesis.execute(text: text, model: model, voice: voice)
        guard isAuthorized() else { throw CancellationError() }
        return data
    }
}
