//
//  ChatView+ModelSelector.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 03/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI
import TipKit

// MARK: - Model Selector

extension ChatView {
    @ViewBuilder
    func modelSelector(using viewModel: ChatViewModel) -> some View {
        if case .loaded(let loadedState) = viewModel.state,
           !loadedState.availableModels.isEmpty {
            let availableModels = loadedState.availableModels
            let selectedModel = loadedState.selectedModel
            Menu {
                modelChoices(availableModels.filter { !$0.isOnDevice }, in: loadedState)
                let local = availableModels.filter(\.isOnDevice)
                if !local.isEmpty {
                    Section(String(localized: "On Device")) {
                        modelChoices(local, in: loadedState)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    if selectedModel?.isOnDevice == true {
                        Image(systemName: "internaldrive")
                            .accessibilityLabel(String(localized: "On Device"))
                    }
                    Text(
                        selectedModel?.displayName
                        ?? String(localized: "No Model")
                    )
                    .font(.poppins(.semiBold, size: 17, relativeTo: .headline))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 200)

#if os(iOS)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
#endif
                }
            }
            .disabled(loadedState.isStreaming || loadedState.isRecording || loadedState.isStartingRecording
                || loadedState.isTranscribing)
            .popoverTip(availableModels.count > 1 ? AppTips.modelSelector : nil)
        }
    }

    private func modelChoices(_ models: [LLMModel], in current: ChatViewModel.LoadedState) -> some View {
        ForEach(models) { model in
            Button {
                AppTips.modelSelector.invalidate(reason: .actionPerformed)
                if current.isDeviceChat && !model.isOnDevice {
                    serverAction = .switchModel(current.chatID, model)
                } else {
                    viewModel.send(.modelSelected(model))
                }
            } label: {
                HStack {
                    Text(model.displayName)
                    if model == current.selectedModel {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                    }
                }
            }
            .accessibilityAddTraits(model == current.selectedModel ? .isSelected : [])
        }
    }

    @ViewBuilder
    func deviceStatus(_ current: ChatViewModel.LoadedState) -> some View {
        if current.unavailableDeviceID != nil {
            Label(
                String(localized: "On-device model unavailable. Check Models or select another model."),
                systemImage: "exclamationmark.triangle"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal)
        } else if let consent = current.deviceToolConsent {
            Button {
                viewModel.send(.serverToolsChanged(nil))
            } label: {
                Label(String(localized: "Disable server tools: \(consent.server)"), systemImage: "network")
            }
            .font(.footnote)
        } else if let offer = viewModel.serverToolOffer(for: current) {
            Button {
                serverAction = .tools(offer)
            } label: {
                Label(String(localized: "Enable server tools"), systemImage: "network")
            }
            .font(.footnote)
            .disabled(current.isStreaming)
        }
    }

    enum ServerAction {
        case switchModel(UUID, LLMModel)
        case tools(ChatViewModel.DeviceToolConsent)
        case record(ChatViewModel.VoiceConsent)
        case speak(ChatViewModel.VoiceConsent, ChatMessage)

        var explanation: String {
            switch self {
            case .switchModel:
                String(localized: "Future messages may send earlier messages and attachments to the server.")
            case .tools(let consent):
                String(localized: """
                    For this chat, tools on \(consent.server) may receive conversation details, search queries, \
                    prompts or selected images. External services may charge for use.
                    """)
            case .record(let consent), .speak(let consent, _):
                switch consent.destination {
                case .appleSpeech:
                    String(localized: "Apple Speech may send your recording to Apple’s servers for transcription.")
                case .transcription(let server, _):
                    String(localized: "Your recording will be sent to \(server) for transcription.")
                case .synthesis(let server, _):
                    String(localized: "This message will be sent to \(server) for speech synthesis.")
                }
            }
        }
    }

    func requestRecording(in current: ChatViewModel.LoadedState) {
        if current.isDeviceChat {
            guard let consent = viewModel.voiceOffer(for: .record, in: current) else { return }
            serverAction = .record(consent)
        } else {
            viewModel.send(.startRecordingTapped)
        }
    }

    func confirmServerAction(_ action: ServerAction) {
        guard case .loaded(let current) = viewModel.state else { return }
        switch action {
        case .switchModel(let chatID, let model) where current.chatID == chatID:
            viewModel.send(.modelSelected(model))
        case .tools(let consent):
            viewModel.send(.serverToolsChanged(consent))
        case .record(let consent):
            viewModel.startRecording(consent: consent)
        case .speak(let consent, let message):
            viewModel.speakMessage(message, consent: consent)
        default:
            break
        }
    }
}
