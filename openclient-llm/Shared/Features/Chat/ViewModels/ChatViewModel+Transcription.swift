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
    /// Minimum recording duration in seconds required to attempt transcription.
    private static let minimumRecordingDuration: TimeInterval = 0.3

    func startRecording(consent: VoiceConsent? = nil) {
        guard !isPreparingAppHandoff, allowsVoice(.record, consent: consent) else { return }
        commitComposerEdit()
        guard case .loaded(var loadedState) = state,
              !loadedState.isStartingRecording, !loadedState.isRecording,
              !loadedState.isTranscribing, !loadedState.isStreaming,
              !loadedState.isPreparingAttachment,
              loadedState.selectedModel != nil, loadedState.transcriptionModelId != nil else { return }
        loadedState.isStartingRecording = true
        loadedState.recordingConsent = consent
        loadedState.errorMessage = nil
        state = .loaded(loadedState)
        let generation = audioGeneration
        let useCase = recordAudioUseCase
        recordingStartTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                guard self?.allowsActiveRecording(consent) == true else { throw CancellationError() }
                try await useCase.startRecording()
                guard !Task.isCancelled, let self, audioGeneration == generation else { return }
                recordingStartTask = nil
                guard case .loaded(var currentState) = state, allowsActiveRecording(consent) else {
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
        let consent = loadedState.recordingConsent
        loadedState.recordingConsent = nil
        loadedState.isRecording = false
        loadedState.recordingDuration = 0
        state = .loaded(loadedState)
        do {
            let result = try recordAudioUseCase.stopRecording()
            guard let data = result.data else { throw AudioRecordingError.readFailed }
            transcribeAudio(data: data, duration: result.duration, consent: consent)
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
        loadedState.recordingConsent = nil
        loadedState.isStartingRecording = false
        loadedState.isRecording = false
        loadedState.recordingDuration = 0
        loadedState.isTranscribing = false
        state = .loaded(loadedState)
    }

    private func transcribeAudio(data: Data, duration: TimeInterval, consent: VoiceConsent?) {
        guard case .loaded(var loadedState) = state, !loadedState.isTranscribing else { return }
        guard duration >= Self.minimumRecordingDuration, !data.isEmpty else { return }
        guard allowsActiveRecording(consent) else {
            showAudioErrorMessage(String(localized: "Voice settings changed. Please record again."))
            return
        }
        guard let modelId = consent?.audioModelID ?? loadedState.transcriptionModelId else {
            showAudioErrorMessage(String(localized: "No speech-to-text model is available."))
            return
        }
        loadedState.isTranscribing = true
        state = .loaded(loadedState)
        let generation = audioGeneration
        let inputText = loadedState.inputText
        let inputRevision = loadedState.inputRevision
        let useCase = transcriptionUseCase(modelID: modelId, chatID: loadedState.chatID)
        transcriptionTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                guard self?.allowsActiveRecording(consent) == true else { throw CancellationError() }
                let text = try await useCase.execute(
                    audioData: data, model: modelId, language: nil, fileName: "recording.m4a"
                )
                guard !Task.isCancelled, let self, audioGeneration == generation else { return }
                guard allowsActiveRecording(consent) else { throw CancellationError() }
                finishTranscription(text, inputText: inputText, inputRevision: inputRevision)
            } catch {
                guard !Task.isCancelled, let self, audioGeneration == generation,
                      case .loaded(var currentState) = state else { return }
                transcriptionTask = nil
                currentState.isTranscribing = false
                state = .loaded(currentState)
                if !(error is CancellationError) {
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
    func allowsActiveRecording(_ consent: VoiceConsent?) -> Bool {
        // A late server catalog can change the next offer, never redirect an accepted Apple recording.
        guard let consent, consent.destination == .appleSpeech else {
            return allowsVoice(.record, consent: consent)
        }
        guard case .loaded(var current) = state else { return false }
        current.transcriptionModelId = LLMModel.appleSpeechRecognition.id
        return consent == voiceOffer(for: .record, in: current)
    }

    func finishTranscription(_ text: String, inputText: String, inputRevision: Int) {
        guard case .loaded(var current) = state else { return }
        transcriptionTask = nil
        current.isTranscribing = false
        state = .loaded(current)
        guard editingText == nil, current.inputText == inputText, current.inputRevision == inputRevision else {
            showAudioErrorMessage(String(localized: "The draft changed during transcription. Please record again."))
            return
        }
        updateInput(text)
        triggerHapticFeedbackUseCase.lightImpact()
    }

    func transcriptionUseCase(modelID: String, chatID: UUID) -> any TranscribeAudioUseCaseProtocol {
        if let transcribeAudioUseCase { return transcribeAudioUseCase }
        if modelID == LLMModel.appleSpeechRecognition.id { return TranscribeAudioUseCase() }
        return TranscribeAudioUseCase(repository: AudioTranscriptionRepository(
            apiClient: makeChatAPIClient(chatID: chatID)
        ))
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
