//
//  ChatViewModelTests+Transcription.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 01/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
extension ChatViewModelTests {
    func test_send_startRecordingTapped_setsIsRecordingOnlyAfterSuccess() async throws {
        let recorder = MockRecordAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder)

        sut.send(.startRecordingTapped)
        XCTAssertTrue(try audioState().isStartingRecording)
        XCTAssertFalse(try audioState().isRecording)
        await sut.recordingStartTask?.value

        XCTAssertTrue(try audioState().isRecording)
        XCTAssertFalse(try audioState().isStartingRecording)
        XCTAssertEqual(recorder.startRecordingCallCount, 1)
        sut.send(.cancelRecordingTapped)
    }

    func test_send_startRecordingFails_keepsComposerIdleAndShowsError() async throws {
        for error in [AudioRecordingError.permissionDenied, .startFailed] {
            let recorder = MockRecordAudioUseCase()
            recorder.startRecordingError = error
            sut = makeAudioViewModel(recorder: recorder)

            sut.send(.startRecordingTapped)
            await sut.recordingStartTask?.value

            let state = try audioState()
            XCTAssertFalse(state.isRecording)
            XCTAssertFalse(state.isStartingRecording)
            XCTAssertEqual(state.recordingDuration, 0)
            XCTAssertEqual(state.errorMessage, error.localizedDescription)
            XCTAssertNil(sut.durationTrackingTask)
            XCTAssertTrue(recorder.cancelRecordingCalled)
        }
    }

    func test_send_duplicateStart_doesNotRestartRecorder() async throws {
        let recorder = MockRecordAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder)

        sut.send(.startRecordingTapped)
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value
        sut.send(.startRecordingTapped)

        XCTAssertEqual(recorder.startRecordingCallCount, 1)
        XCTAssertTrue(try audioState().isRecording)
        sut.send(.cancelRecordingTapped)
    }

    func test_send_cancelRecordingTapped_clearsRecording() async throws {
        let recorder = MockRecordAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder)
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        sut.send(.cancelRecordingTapped)

        XCTAssertFalse(try audioState().isRecording)
        XCTAssertTrue(recorder.cancelRecordingCalled)
        XCTAssertNil(sut.durationTrackingTask)
    }

    func test_send_stopRecordingTapped_transcribesOnceAndUpdatesDraft() async throws {
        let recorder = MockRecordAudioUseCase()
        recorder.stopRecordingResult = (Data([1, 2, 3]), 2)
        let transcriber = MockTranscribeAudioUseCase()
        transcriber.result = .success("Hello world")
        let haptics = TranscriptionHaptics()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber, haptics: haptics)
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        sut.send(.stopRecordingTapped)
        sut.send(.stopRecordingTapped)
        await sut.transcriptionTask?.value

        XCTAssertTrue(recorder.stopRecordingCalled)
        XCTAssertEqual(transcriber.executeCallCount, 1)
        let state = try audioState()
        XCTAssertFalse(state.isRecording)
        XCTAssertFalse(state.isTranscribing)
        XCTAssertEqual(state.inputText, "Hello world")
        XCTAssertEqual(state.inputRevision, 1)
        XCTAssertEqual(haptics.lightImpacts, 1)
    }

    func test_send_stopRecordingTapped_withoutRecording_doesNotTranscribe() {
        let recorder = MockRecordAudioUseCase()
        let transcriber = MockTranscribeAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber)

        sut.send(.stopRecordingTapped)

        XCTAssertFalse(recorder.stopRecordingCalled)
        XCTAssertFalse(transcriber.executeCalled)
    }

    func test_send_shortRecording_doesNotTranscribe() async throws {
        let recorder = MockRecordAudioUseCase()
        recorder.stopRecordingResult = (Data([1]), 0.2)
        let transcriber = MockTranscribeAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber)
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        sut.send(.stopRecordingTapped)

        XCTAssertFalse(transcriber.executeCalled)
        XCTAssertFalse(try audioState().isTranscribing)
        XCTAssertNil(try audioState().errorMessage)
    }

    func test_send_stopFailure_cleansUpAndShowsError() async throws {
        let recorder = MockRecordAudioUseCase()
        recorder.stopRecordingError = AudioRecordingError.readFailed
        sut = makeAudioViewModel(recorder: recorder)
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        sut.send(.stopRecordingTapped)

        XCTAssertTrue(recorder.cancelRecordingCalled)
        XCTAssertFalse(try audioState().isRecording)
        XCTAssertEqual(try audioState().errorMessage, AudioRecordingError.readFailed.localizedDescription)
        XCTAssertNil(sut.durationTrackingTask)
    }

    func test_send_recordingWithoutData_reportsFailureWithoutTranscription() async throws {
        let recorder = MockRecordAudioUseCase()
        let transcriber = MockTranscribeAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber)
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        sut.send(.stopRecordingTapped)

        XCTAssertFalse(transcriber.executeCalled)
        XCTAssertFalse(try audioState().isRecording)
        XCTAssertEqual(try audioState().errorMessage, AudioRecordingError.readFailed.localizedDescription)
    }

    func test_send_transcriptionFails_preservesDraftAndShowsError() async throws {
        let recorder = MockRecordAudioUseCase()
        recorder.stopRecordingResult = (Data([1]), 2)
        let transcriber = MockTranscribeAudioUseCase()
        transcriber.result = .failure(APIError.serverUnreachable)
        let haptics = TranscriptionHaptics()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber, haptics: haptics)
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        sut.send(.stopRecordingTapped)
        await sut.transcriptionTask?.value

        XCTAssertFalse(try audioState().isTranscribing)
        XCTAssertNotNil(try audioState().errorMessage)
        XCTAssertEqual(try audioState().inputText, "")
        XCTAssertEqual(haptics.lightImpacts, 0)
    }

    func test_refreshRecordingState_usesRecorderDurationAndDetectsInterruption() async throws {
        let recorder = MockRecordAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder)
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value
        recorder.recordingDuration = 1.25

        sut.refreshRecordingState()
        XCTAssertEqual(try audioState().recordingDuration, 1.25)
        recorder.isRecording = false
        sut.refreshRecordingState()

        XCTAssertFalse(try audioState().isRecording)
        XCTAssertEqual(try audioState().recordingDuration, 0)
        XCTAssertEqual(try audioState().errorMessage, AudioRecordingError.interrupted.localizedDescription)
        XCTAssertNil(sut.durationTrackingTask)
    }

    func test_makeLoadedState_noServerTranscriptionModels_usesAppleSpeech() {
        sut = makeAudioViewModel()
        let state = sut.makeLoadedState(models: [LLMModel(id: "gpt-4")], pending: nil)
        XCTAssertEqual(state.transcriptionModelId, LLMModel.appleSpeechRecognition.id)
    }
}

extension ChatViewModelTests {
    func test_startRecording_serverChatWithoutScope_doesNotStartRemoteRecording() async throws {
        let settings = MockSettingsManager()
        settings.mcpAuthorizationScope = ""
        let recorder = MockRecordAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder, settings: settings)

        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        XCTAssertFalse(recorder.startRecordingCalled)
        XCTAssertFalse(try audioState().isStartingRecording)
        XCTAssertNotNil(try audioState().errorMessage)
    }

    func test_startRecording_serverCredentialsChangeDuringPermission_cancelsCapture() async throws {
        let settings = MockSettingsManager()
        let recorder = MockRecordAudioUseCase()
        recorder.startRecordingHandler = { settings.setAPIKey("replacement") }
        sut = makeAudioViewModel(recorder: recorder, settings: settings)

        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        XCTAssertTrue(recorder.startRecordingCalled)
        XCTAssertTrue(recorder.cancelRecordingCalled)
        XCTAssertFalse(try audioState().isStartingRecording)
        XCTAssertFalse(try audioState().isRecording)
        XCTAssertNil(sut.durationTrackingTask)
    }

    func test_stopRecording_serverChangesDuringCapture_rejectsOldAudioAndAllowsNewRecording() async throws {
        let settings = MockSettingsManager()
        settings.setServerBaseURL("https://first.test")
        let recorder = MockRecordAudioUseCase()
        recorder.stopRecordingResult = (Data([1]), 2)
        let transcriber = MockTranscribeAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber, settings: settings)
        sut.send(.inputChanged("Draft"))
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value
        XCTAssertTrue(recorder.isRecording)

        settings.setServerBaseURL("https://second.test")
        sut.send(.stopRecordingTapped)
        await sut.transcriptionTask?.value

        XCTAssertFalse(recorder.isRecording)
        XCTAssertFalse(transcriber.executeCalled)
        XCTAssertEqual(try audioState().inputText, "Draft")
        XCTAssertFalse(try audioState().isTranscribing)
        XCTAssertNotNil(try audioState().errorMessage)

        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value
        sut.send(.stopRecordingTapped)
        await sut.transcriptionTask?.value
        XCTAssertEqual(transcriber.executeCallCount, 1)
        XCTAssertEqual(transcriber.receivedModel, "whisper-1")
        XCTAssertEqual(try audioState().inputText, "Transcribed text")
        XCTAssertNil(try audioState().errorMessage)
    }

    func test_stopRecording_credentialsChangeBeforeDispatch_skipsUpload() async throws {
        let settings = MockSettingsManager()
        let recorder = MockRecordAudioUseCase()
        recorder.stopRecordingResult = (Data([1]), 2)
        let transcriber = MockTranscribeAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber, settings: settings)
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        sut.send(.stopRecordingTapped)
        let task = try XCTUnwrap(sut.transcriptionTask)
        settings.setAPIKey("replacement")
        await task.value

        XCTAssertFalse(transcriber.executeCalled)
        XCTAssertFalse(try audioState().isTranscribing)
        XCTAssertNil(sut.transcriptionTask)
    }

    func test_stopRecording_credentialsChangeDuringRequest_discardsLateSuccessAndFailure() async throws {
        for fails in [false, true] {
            let settings = MockSettingsManager()
            let recorder = MockRecordAudioUseCase()
            recorder.stopRecordingResult = (Data([1]), 2)
            let transcriber = MockTranscribeAudioUseCase()
            transcriber.executeHandler = {
                settings.setAPIKey("replacement")
                if fails { throw APIError.unauthorized }
                return "Old transcription"
            }
            sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber, settings: settings)
            sut.send(.inputChanged("Draft"))
            sut.send(.startRecordingTapped)
            await sut.recordingStartTask?.value

            sut.send(.stopRecordingTapped)
            await sut.transcriptionTask?.value

            XCTAssertEqual(transcriber.executeCallCount, 1)
            XCTAssertEqual(try audioState().inputText, "Draft")
            XCTAssertFalse(try audioState().isTranscribing)
            XCTAssertNil(try audioState().errorMessage)
            XCTAssertNil(sut.transcriptionTask)
        }
    }

    func test_stopRecording_serverChatWithAppleSpeech_ignoresScopeChanges() async throws {
        let settings = MockSettingsManager()
        settings.mcpAuthorizationScope = ""
        let recorder = MockRecordAudioUseCase()
        recorder.stopRecordingResult = (Data([1]), 2)
        let transcriber = MockTranscribeAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber, settings: settings)
        sut.state = .loaded(.init(
            selectedModel: LLMModel(id: "gpt-4"), transcriptionModelId: LLMModel.appleSpeechRecognition.id
        ))
        sut.send(.startRecordingTapped)
        await sut.recordingStartTask?.value

        settings.setServerBaseURL("https://second.test")
        mockFetchModels.result = .success([LLMModel(id: "gpt-4")])
        NotificationCenter.default.post(name: .mcpToolSettingsDidChange, object: nil)
        await waitUntil {
            guard case .loaded(let current) = self.sut.state else { return false }
            return current.modelCatalogScope == settings.mcpAuthorizationScope
        }
        XCTAssertTrue(recorder.isRecording)
        sut.send(.stopRecordingTapped)
        await sut.transcriptionTask?.value

        XCTAssertEqual(transcriber.receivedModel, LLMModel.appleSpeechRecognition.id)
        XCTAssertEqual(try audioState().inputText, "Transcribed text")
        XCTAssertNil(try audioState().errorMessage)
    }

    func test_startRecording_deviceChatWithAppleSpeech_requiresConfirmationWithoutConfiguredServer() async throws {
        let recorder = MockRecordAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder)
        let current = ChatViewModel.LoadedState(
            selectedModel: .appleDeviceModel(contextSize: 4_096),
            transcriptionModelId: LLMModel.appleSpeechRecognition.id
        )
        sut.state = .loaded(current)
        let consent = try XCTUnwrap(sut.voiceOffer(for: .record, in: current))
        XCTAssertEqual(consent.destination, .appleSpeech)

        sut.send(.startRecordingTapped)
        XCTAssertNil(sut.recordingStartTask)
        sut.startRecording(consent: consent)
        await sut.recordingStartTask?.value

        XCTAssertTrue(recorder.isRecording)
        sut.send(.cancelRecordingTapped)
    }

    func test_stopRecording_deviceChatChangesServerDuringCapture_doesNotUploadRecording() async throws {
        let settings = MockSettingsManager()
        settings.setServerBaseURL("https://first.test")
        let recorder = MockRecordAudioUseCase()
        recorder.stopRecordingResult = (Data([1]), 2)
        let transcriber = MockTranscribeAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber, settings: settings)
        let current = ChatViewModel.LoadedState(
            inputText: "Draft", selectedModel: .appleDeviceModel(contextSize: 4_096),
            modelCatalogScope: settings.getMCPAuthorizationScope(), transcriptionModelId: "whisper-1"
        )
        sut.state = .loaded(current)
        let consent = try XCTUnwrap(sut.voiceOffer(for: .record, in: current))
        sut.startRecording(consent: consent)
        await sut.recordingStartTask?.value
        XCTAssertTrue(recorder.isRecording)

        settings.setServerBaseURL("https://second.test")
        sut.send(.stopRecordingTapped)
        await sut.transcriptionTask?.value

        XCTAssertFalse(recorder.isRecording)
        XCTAssertFalse(transcriber.executeCalled)
        XCTAssertEqual(try audioState().inputText, "Draft")
        XCTAssertFalse(try audioState().isTranscribing)
        XCTAssertNotNil(try audioState().errorMessage)
    }

    func test_stopRecording_catalogArrivesDuringAppleCapture_usesServerOnlyForNextOffer() async throws {
        let settings = MockSettingsManager()
        settings.setServerBaseURL("https://example.test")
        let whisper = LLMModel(id: "whisper-1", mode: .audioTranscription)
        settings.selectedSTTModelId = whisper.id
        let recorder = MockRecordAudioUseCase()
        recorder.stopRecordingResult = (Data([1]), 2)
        let transcriber = MockTranscribeAudioUseCase()
        sut = makeAudioViewModel(recorder: recorder, transcriber: transcriber, settings: settings)
        let model = LLMModel.appleDeviceModel(contextSize: 4_096)
        let current = sut.makeLoadedState(models: [model], pending: Conversation(modelId: model.id), localOnly: true)
        sut.state = .loaded(current)
        let consent = try XCTUnwrap(sut.voiceOffer(for: .record, in: current))
        XCTAssertEqual(consent.destination, .appleSpeech)
        sut.startRecording(consent: consent)
        await sut.recordingStartTask?.value
        XCTAssertTrue(recorder.isRecording)

        let scope = settings.getMCPAuthorizationScope()
        sut.finishServerCatalog([whisper], scope: scope, error: nil)
        sut.send(.stopRecordingTapped)
        await sut.transcriptionTask?.value

        XCTAssertEqual(transcriber.receivedModel, LLMModel.appleSpeechRecognition.id)
        let finished = try audioState()
        XCTAssertEqual(finished.inputText, "Transcribed text")
        let next = try XCTUnwrap(sut.voiceOffer(for: .record, in: finished))
        XCTAssertEqual(next.audioModelID, whisper.id)
        XCTAssertEqual(next.destination, .transcription(server: "https://example.test", scope: scope))
        sut.startRecording(consent: consent)
        XCTAssertNil(sut.recordingStartTask)
    }

    // MARK: - Helpers

    func audioState() throws -> ChatViewModel.LoadedState {
        try XCTUnwrap({
            if case .loaded(let state) = sut.state { return state }
            return nil
        }(), "Expected loaded state")
    }

    func makeAudioViewModel(
        recorder: MockRecordAudioUseCase = MockRecordAudioUseCase(),
        transcriber: MockTranscribeAudioUseCase = MockTranscribeAudioUseCase(),
        settings: MockSettingsManager = MockSettingsManager(),
        haptics: HapticManagerProtocol = TranscriptionHaptics()
    ) -> ChatViewModel {
        ChatViewModel(
            isPrivateChat: true,
            state: .loaded(.init(selectedModel: LLMModel(id: "gpt-4"), transcriptionModelId: "whisper-1")),
            fetchModelsUseCase: mockFetchModels,
            streamMessageUseCase: mockStreamMessage,
            saveConversationUseCase: mockSaveConversation,
            transcribeAudioUseCase: transcriber,
            getChatPreferencesUseCase: mockGetChatPreferences,
            fetchMCPToolsUseCase: mockFetchMCPTools,
            preferences: .make(settings: settings),
            resolveAudioModelIdsUseCase: ResolveAudioModelIdsUseCase(settingsManager: settings),
            getConversationStartersUseCase: mockGetConversationStarters,
            recordAudioUseCase: recorder,
            triggerHapticFeedbackUseCase: TriggerHapticFeedbackUseCase { haptics }
        )
    }
}

@MainActor
private final class TranscriptionHaptics: HapticManagerProtocol {
    private(set) var lightImpacts = 0

    func lightImpact() { lightImpacts += 1 }
    func mediumImpact() { XCTFail("Unexpected medium impact") }
    func heavyImpact() { XCTFail("Unexpected heavy impact") }
}
