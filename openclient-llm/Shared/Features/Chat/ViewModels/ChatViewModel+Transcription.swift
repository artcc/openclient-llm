//
//  ChatViewModel+Transcription.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 01/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - Audio Recording & Transcription

extension ChatViewModel {
    struct RecordingContext: Equatable {
        let chatID: UUID
        let modelID: String
        let audioModelID: String
        let consent: VoiceConsent?
        let serverScope: String?
    }

    /// Minimum recording duration in seconds required to attempt transcription.
    private static let minimumRecordingDuration: TimeInterval = 0.3

    func startRecording(consent: VoiceConsent? = nil) {
        guard !isPreparingAppHandoff, allowsVoice(.record, consent: consent) else { return }
        commitComposerEdit()
        guard case .loaded(var loadedState) = state,
              !loadedState.isStartingRecording, !loadedState.isRecording,
              !loadedState.isTranscribing, !loadedState.isStreaming,
              !loadedState.isPreparingAttachment,
              let modelID = loadedState.selectedModel?.id,
              let audioModelID = loadedState.transcriptionModelId else { return }
        // Device chats already bind the destination through explicit consent.
        let needsScope = consent == nil && audioModelID != LLMModel.appleSpeechRecognition.id
        let context = RecordingContext(
            chatID: loadedState.chatID, modelID: modelID, audioModelID: audioModelID,
            consent: consent, serverScope: needsScope ? preferences.identity.scope : nil
        )
        guard context.serverScope?.isEmpty != true else {
            showAudioErrorMessage(String(localized: "Voice settings changed. Please record again."))
            return
        }
        loadedState.isStartingRecording = true
        loadedState.recordingContext = context
        loadedState.errorMessage = nil
        state = .loaded(loadedState)
        let generation = audioGeneration
        let useCase = recordAudioUseCase
        recordingStartTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                guard self?.allowsActiveRecording(context) == true else { throw CancellationError() }
                try await useCase.startRecording()
                guard !Task.isCancelled, let self, audioGeneration == generation else { return }
                recordingStartTask = nil
                guard case .loaded(var currentState) = state, allowsActiveRecording(context) else {
                    cancelRecording()
                    return
                }
                currentState.isStartingRecording = false
                currentState.isRecording = true
                currentState.recordingDuration = 0
                state = .loaded(currentState)
                startDurationTracking()
            } catch {
                guard !Task.isCancelled, let self, audioGeneration == generation else { return }
                cancelRecording()
                if !(error is CancellationError) { showAudioError(error) }
            }
        }
    }

    func stopRecording() {
        guard case .loaded(var loadedState) = state else { return }
        if loadedState.isStartingRecording {
            cancelRecording()
            return
        }
        guard loadedState.isRecording else { return }
        durationTrackingTask?.cancel()
        durationTrackingTask = nil
        let context = loadedState.recordingContext
        loadedState.recordingContext = nil
        loadedState.isRecording = false
        loadedState.recordingDuration = 0
        state = .loaded(loadedState)
        do {
            let result = try recordAudioUseCase.stopRecording()
            guard let data = result.data else { throw AudioRecordingError.readFailed }
            transcribeAudio(data: data, duration: result.duration, context: context)
        } catch {
            recordAudioUseCase.cancelRecording()
            showAudioError(error)
        }
    }

    /// Invalidates the entire audio operation, including permission and transcription completions.
    func cancelRecording() {
        audioGeneration += 1
        recordingStartTask?.cancel()
        recordingStartTask = nil
        transcriptionTask?.cancel()
        transcriptionTask = nil
        durationTrackingTask?.cancel()
        durationTrackingTask = nil
        recordAudioUseCase.cancelRecording()
        guard case .loaded(var loadedState) = state else { return }
        loadedState.recordingContext = nil
        loadedState.isStartingRecording = false
        loadedState.isRecording = false
        loadedState.recordingDuration = 0
        loadedState.isTranscribing = false
        state = .loaded(loadedState)
    }

    private func transcribeAudio(data: Data, duration: TimeInterval, context: RecordingContext?) {
        guard case .loaded(var loadedState) = state, !loadedState.isTranscribing else { return }
        guard duration >= Self.minimumRecordingDuration, !data.isEmpty else { return }
        guard let context else {
            showAudioErrorMessage(String(localized: "No speech-to-text model is available."))
            return
        }
        guard allowsActiveRecording(context) else {
            showAudioErrorMessage(String(localized: "Voice settings changed. Please record again."))
            return
        }
        loadedState.isTranscribing = true
        loadedState.recordingContext = context
        state = .loaded(loadedState)
        let generation = audioGeneration
        let inputText = loadedState.inputText
        let inputRevision = loadedState.inputRevision
        let useCase = transcriptionUseCase(modelID: context.audioModelID, chatID: context.chatID)
        transcriptionTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                guard self?.allowsActiveRecording(context) == true else { throw CancellationError() }
                let text = try await useCase.execute(
                    audioData: data, model: context.audioModelID, language: nil, fileName: "recording.m4a"
                )
                guard !Task.isCancelled, let self, audioGeneration == generation else { return }
                guard allowsActiveRecording(context) else { throw CancellationError() }
                finishTranscription(text, inputText: inputText, inputRevision: inputRevision)
            } catch {
                guard !Task.isCancelled, let self, audioGeneration == generation,
                      case .loaded(var currentState) = state else { return }
                transcriptionTask = nil
                currentState.isTranscribing = false
                currentState.recordingContext = nil
                state = .loaded(currentState)
                if !(error is CancellationError), allowsActiveRecording(context) {
                    let message = (error as? AppleSpeechError)?.localizedDescription
                        ?? String(localized: "Audio transcription failed. Please try again.")
                    showAudioErrorMessage(message)
                }
            }
        }
    }

    func handleRecordingEvent(_ event: Event) {
        switch event {
        case .startRecordingTapped: startRecording()
        case .stopRecordingTapped: stopRecording()
        case .cancelRecordingTapped: cancelRecording()
        default: break
        }
    }

    func refreshRecordingState() {
        guard case .loaded(var loadedState) = state, loadedState.isRecording else { return }
        guard recordAudioUseCase.isRecording else {
            cancelRecording()
            showAudioError(AudioRecordingError.interrupted)
            return
        }
        loadedState.recordingDuration = recordAudioUseCase.recordingDuration
        state = .loaded(loadedState)
    }
}

// MARK: - Private

private extension ChatViewModel {
    func allowsActiveRecording(_ context: RecordingContext) -> Bool {
        guard case .loaded(var current) = state, current.chatID == context.chatID else { return false }
        if let consent = context.consent {
            // A late server catalog can change the next offer, never redirect an accepted Apple recording.
            if consent.destination == .appleSpeech {
                current.transcriptionModelId = LLMModel.appleSpeechRecognition.id
            }
            return consent == voiceOffer(for: .record, in: current)
        }
        guard !current.isDeviceChat else { return false }
        if context.audioModelID == LLMModel.appleSpeechRecognition.id {
            // A server refresh temporarily clears the selection. Apple Speech never uses that server.
            return current.selectedModel?.id == context.modelID || (current.selectedModel == nil && loadTask != nil)
        }
        guard current.selectedModel?.id == context.modelID else { return false }
        return current.transcriptionModelId == context.audioModelID && context.serverScope == preferences.identity.scope
    }

    func finishTranscription(_ text: String, inputText: String, inputRevision: Int) {
        guard case .loaded(var current) = state else { return }
        transcriptionTask = nil
        current.isTranscribing = false
        current.recordingContext = nil
        state = .loaded(current)
        guard editingText == nil, current.inputText == inputText, current.inputRevision == inputRevision else {
            showAudioErrorMessage(String(localized: "The draft changed during transcription. Please record again."))
            return
        }
        updateInput(text)
        triggerHapticFeedbackUseCase.lightImpact()
    }

    func transcriptionUseCase(modelID: String, chatID: UUID) -> any TranscribeAudioUseCaseProtocol {
        transcribeAudioUseCase ?? preferences.media.transcription(modelID: modelID, chatID: chatID)
    }

    func startDurationTracking() {
        durationTrackingTask?.cancel()
        durationTrackingTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard !Task.isCancelled, let self else { return }
                refreshRecordingState()
            }
        }
    }

    func showAudioError(_ error: Error) {
        let recordingError = error as? AudioRecordingError ?? .startFailed
        showAudioErrorMessage(recordingError.localizedDescription)
    }

    func showAudioErrorMessage(_ message: String) {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.errorMessage = message
        state = .loaded(loadedState)
        scheduleErrorDismiss()
    }
}
