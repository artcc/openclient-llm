//
//  ModelsView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct ModelsView: View {
    // MARK: - Properties

    @Environment(\.tabListLayout) private var listLayout
    @State private var viewModel = ModelsViewModel()
    @State private var isPullRefreshing = false
    @State private var ttsCustomVoiceTexts: [String: String] = [:]
    @State private var ttsCustomModeActive: Set<String> = []
    @State private var modelForDetail: ModelDetailSelection?

    // MARK: - View

    var body: some View {
#if os(iOS)
        NavigationStack { content }
#else
        content
#endif
    }
}

// MARK: - Private

private extension ModelsView {
    var content: some View {
        modelsList(viewModel.state)
#if os(iOS)
        .background {
            if UIDevice.current.userInterfaceIdiom == .pad {
                Color(uiColor: .systemGroupedBackground)
                    .ignoresSafeArea()
            }
        }
#endif
        .navigationTitle(String(localized: "Models"))
        .toolbar {
            ToolbarItem(placement: .automatic) {
                let showsProgress = viewModel.state != .loading && viewModel.isLoadingModels && !isPullRefreshing
                ToolbarRefreshButton(isRefreshing: showsProgress) {
                    viewModel.send(.refreshTapped)
                }
                .disabled(viewModel.state == .loading || isPullRefreshing)
            }
        }
        .task {
            guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
            viewModel.send(.viewAppeared)
        }
        .onReceive(NotificationCenter.default.publisher(for: .appDataDidReset)) { _ in
            modelForDetail = nil
            ttsCustomVoiceTexts.removeAll()
            ttsCustomModeActive.removeAll()
        }
        .onChange(of: viewModel.deviceModels.isResetting) { _, resetting in
            if resetting, case .device? = modelForDetail { modelForDetail = nil }
        }
        .sheet(item: $modelForDetail) { selection in
            switch selection {
            case .device(let modelID):
                DeviceModelDetailView(viewModel: viewModel, modelID: modelID)
            case .server(let model, let serverBaseURL):
                ModelDetailView(model: model) { capabilities in
                    viewModel.send(.modelCapabilitiesChanged(model.id, capabilities, serverBaseURL: serverBaseURL))
                }
            }
        }
    }

    func modelsList(_ state: ModelsViewModel.State) -> some View {
#if os(iOS)
        List { sections(state) }
            .refreshable {
                isPullRefreshing = true
                defer { isPullRefreshing = false }
                await viewModel.refreshAsync()
            }
            .contentMargins(.horizontal, listLayout.margin, for: .scrollContent)
            .frame(maxWidth: listLayout.maximumWidth)
            .frame(maxWidth: .infinity)
#else
        Form { sections(state) }
            .formStyle(.grouped)
            .frame(maxWidth: .infinity)
#endif
    }

    @ViewBuilder
    func sections(_ state: ModelsViewModel.State) -> some View {
        selectedChatModelSection(state)
        DeviceModelsSection(
            viewModel: viewModel,
            showsServerProgress: state == .loading && !isPullRefreshing
        ) { modelID in
            modelForDetail = .device(modelID: modelID)
        }
        if case .loaded(let loaded) = state {
            if let error = loaded.errorMessage {
                Section("Server") {
                    Label(error, systemImage: "exclamationmark.triangle")
                    Button("Retry") { viewModel.send(.refreshTapped) }
                }
            } else if !loaded.isServerConfigured {
                Section("Server") {
                    Text("Add a server in Settings to use server models.").foregroundStyle(.secondary)
                }
            } else if !loaded.isRefreshing && !loaded.models.contains(where: { !$0.isAppleNative }) {
                Section("Server") {
                    Text("The server returned no models.").foregroundStyle(.secondary)
                }
            }
            if !loaded.models.isEmpty { modelSections(loaded) }
        }
    }

    @ViewBuilder
    func selectedChatModelSection(_ state: ModelsViewModel.State) -> some View {
        if let modelID = viewModel.selectedModelID, LLMModel.isDeviceID(modelID),
           let entry = viewModel.deviceModels.entries.first(where: { $0.id == modelID }),
           entry.offer == nil || entry.installation != nil {
            Section {
                SelectedChatModelCard(model: entry.model, isUnavailable: !entry.isReady) {
                    modelForDetail = .device(modelID: modelID)
                }
            }
        } else if case .loaded(let loaded) = state, let modelID = loaded.selectedModelId,
                  let model = loaded.models.first(where: { $0.id == modelID && $0.isChatChoice }) {
            Section {
                SelectedChatModelCard(model: model, isUnavailable: false) {
                    modelForDetail = .server(model: model, serverBaseURL: loaded.serverBaseURL)
                }
            }
        }
    }

    @ViewBuilder
    func modelSections(_ loadedState: ModelsViewModel.LoadedState) -> some View {
        let generalModels = loadedState.models.filter {
            $0.mode != .audioSpeech && $0.mode != .audioTranscription && $0.mode != .realtime
        }
        let localModels = generalModels.filter { $0.provider == .local }
        let cloudModels = generalModels.filter { $0.provider == .cloud }
        if !localModels.isEmpty {
            Section {
                ExpandableModelRows(models: localModels) { model in
                    modelRow(model, loadedState: loadedState)
                }
            } header: {
                modelSectionHeader(String(localized: "Local"), systemImage: "desktopcomputer", count: localModels.count)
            }
        }
        if !cloudModels.isEmpty {
            Section {
                ExpandableModelRows(models: cloudModels) { model in
                    modelRow(model, loadedState: loadedState)
                }
            } header: {
                modelSectionHeader(String(localized: "Cloud"), systemImage: "cloud", count: cloudModels.count)
            }
        }
        ImageAndVisionSection(loadedState: loadedState, sendEvent: viewModel.send)
        audioSections(loadedState)
    }

    @ViewBuilder
    func audioSections(_ loadedState: ModelsViewModel.LoadedState) -> some View {
        audioSection(
            String(localized: "Text to Speech"), systemImage: "waveform",
            models: loadedState.models.filter { $0.mode == .audioSpeech },
            footer: "Choose the model and voice used to read text aloud."
        ) { model in
            ttsModelRow(model, loadedState: loadedState)
        }
        audioSection(
            String(localized: "Realtime"), systemImage: "waveform",
            models: loadedState.models.filter { $0.mode == .realtime },
            footer: "Choose a default model for live audio."
        ) { model in
            HStack(spacing: 0) {
                audioModelRow(model, selectedId: loadedState.selectedRealtimeModelId, symbol: "waveform") {
                    viewModel.send(.realtimeModelTapped(model))
                }
#if os(iOS)
                .buttonStyle(.plain)
#endif
                modelInfoButton(model, serverBaseURL: loadedState.serverBaseURL)
            }
        }
        audioSection(
            String(localized: "Speech to Text"), systemImage: "waveform.badge.mic",
            models: loadedState.models.filter { $0.mode == .audioTranscription },
            footer: "Choose Apple speech recognition or a server model to turn your recordings into text."
        ) { model in
            audioModelRow(model, selectedId: loadedState.selectedSTTModelId, symbol: "waveform.badge.mic") {
                viewModel.send(.sttModelTapped(model))
            }
        }
    }

    @ViewBuilder
    func audioSection<Row: View>(
        _ title: String,
        systemImage: String,
        models: [LLMModel],
        footer: LocalizedStringResource,
        @ViewBuilder row: @escaping (LLMModel) -> Row
    ) -> some View {
        if !models.isEmpty {
            Section {
                ExpandableModelRows(models: models, row: row)
            } header: {
                modelSectionHeader(title, systemImage: systemImage, count: models.count)
            } footer: {
                Text(footer)
            }
        }
    }

    @ViewBuilder
    func modelSectionHeader(_ title: String, systemImage: String, count: Int) -> some View {
#if os(iOS)
        Text(title)
#else
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
            Text(title)
            Spacer()
            Text(count, format: .number)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
#endif
    }

    func modelRow(_ model: LLMModel, loadedState: ModelsViewModel.LoadedState) -> some View {
        let isSelected = model.id == loadedState.selectedModelId

        return HStack(spacing: 0) {
            Button {
                viewModel.send(.modelTapped(model))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        ModelProviderLogo(model: model)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.displayName)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            if !model.providerName.isEmpty {
                                Text(model.providerName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    capabilityTags(model.capabilities.isEmpty ? [.text] : model.capabilities)
                        .padding(.leading, 44)
                }
#if os(iOS)
                .padding(.vertical, 6)
#else
                .padding(.vertical, 4)
#endif
                .contentShape(Rectangle())
            }
#if os(iOS)
            .buttonStyle(.plain)
#else
            .buttonStyle(.borderless)
#endif
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.appAccent)
                    .font(.body.weight(.semibold))
                    .frame(width: 24)
                    .accessibilityHidden(true)
            }

            modelInfoButton(model, serverBaseURL: loadedState.serverBaseURL)
        }
    }

    func modelInfoButton(_ model: LLMModel, serverBaseURL: String) -> some View {
        Button {
            modelForDetail = .server(model: model, serverBaseURL: serverBaseURL)
        } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .font(.body)
#if os(iOS)
                .frame(width: 50, height: 50)
#else
                .frame(width: 30, height: 30)
#endif
                .contentShape(Rectangle())
        }
#if os(iOS)
        .buttonStyle(.plain)
#else
        .buttonStyle(.borderless)
#endif
        .padding(.leading, 4)
        .accessibilityLabel(String(localized: "Model Info"))
    }

    func capabilityTags(_ capabilities: [LLMModel.Capability]) -> some View {
        FlowLayout(spacing: 4) {
            ForEach(capabilities.sorted {
                $0.label.localizedStandardCompare($1.label) == .orderedAscending
            }, id: \.self) { capability in
                HStack(spacing: 4) {
                    Image(systemName: capability.icon)
                        .font(.caption2)
                    Text(capability.label)
                        .font(.caption2)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .foregroundStyle(capability.color)
                .background(capability.color.opacity(0.12), in: .capsule)
            }
        }
    }

    func ttsModelRow(_ model: LLMModel, loadedState: ModelsViewModel.LoadedState) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            audioModelRow(
                model, selectedId: loadedState.selectedTTSModelId, symbol: "waveform.circle.fill", verticalPadding: 0
            ) {
                viewModel.send(.ttsModelTapped(model))
            }
            if model.id == loadedState.selectedTTSModelId {
                voicePicker(model: model, loadedState: loadedState)
            }
        }
        .padding(.vertical, 4)
    }

    func audioModelRow(
        _ model: LLMModel,
        selectedId: String?,
        symbol: String,
        verticalPadding: CGFloat = 4,
        onSelect: @escaping () -> Void
    ) -> some View {
        let isSelected = model.id == selectedId

        return Button(action: onSelect) {
            HStack(spacing: 12) {
                ModelProviderLogo(model: model)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.displayName)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if !model.providerName.isEmpty {
                        Text(model.providerName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isSelected {
                    Image(systemName: symbol)
                        .foregroundStyle(Color.appAccent)
                        .font(.body.weight(.semibold))
                        .frame(width: 24)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, verticalPadding)
            .contentShape(Rectangle())
        }
#if os(macOS)
        .buttonStyle(.borderless)
#endif
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    func voicePicker(model: LLMModel, loadedState: ModelsViewModel.LoadedState) -> some View {
        let voicePresets = TTSVoice.presets.map(\.rawValue)
        let currentVoice = loadedState.selectedTTSVoices[model.id] ?? TTSVoice.alloy.rawValue
        let isPresetVoice = voicePresets.contains(currentVoice)
        let showCustomInput = ttsCustomModeActive.contains(model.id) || !isPresetVoice

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(String(localized: "Voice"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                voiceMenu(
                    model: model,
                    voicePresets: voicePresets,
                    currentVoice: currentVoice,
                    isPresetVoice: isPresetVoice
                )
            }
            if showCustomInput {
                voiceCustomField(model: model, currentVoice: currentVoice, isPresetVoice: isPresetVoice)
            }
        }
        .padding(.top, 8)
        .padding(.leading, 44)
#if os(macOS)
        .controlSize(.small)
#endif
    }

    func voiceMenu(
        model: LLMModel,
        voicePresets: [String],
        currentVoice: String,
        isPresetVoice: Bool
    ) -> some View {
        Menu {
            ForEach(voicePresets, id: \.self) { preset in
                Button {
                    viewModel.send(.voiceSelected(preset, forModelId: model.id))
                    ttsCustomVoiceTexts.removeValue(forKey: model.id)
                    ttsCustomModeActive.remove(model.id)
                } label: {
                    if currentVoice == preset {
                        Label(preset.capitalized, systemImage: "checkmark")
                    } else {
                        Text(preset.capitalized)
                    }
                }
                .accessibilityAddTraits(currentVoice == preset ? .isSelected : [])
            }
            Divider()
            Button(String(localized: "Custom...")) {
                ttsCustomModeActive.insert(model.id)
                if !isPresetVoice {
                    ttsCustomVoiceTexts[model.id] = currentVoice
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(isPresetVoice && !ttsCustomModeActive.contains(model.id)
                     ? currentVoice.capitalized
                     : String(localized: "Custom..."))
                .font(.subheadline.weight(.medium))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(Color.appAccent)
#if os(iOS)
            .frame(minHeight: 44)
#endif
        }
    }

    func voiceCustomField(model: LLMModel, currentVoice: String, isPresetVoice: Bool) -> some View {
        let draft = Binding(
            get: { ttsCustomVoiceTexts[model.id] ?? (isPresetVoice ? "" : currentVoice) },
            set: { ttsCustomVoiceTexts[model.id] = $0 }
        )
        return TextField(String(localized: "Voice ID"), text: draft)
            .textFieldStyle(.roundedBorder)
            .font(.subheadline)
            .onSubmit {
                viewModel.send(.voiceSelected(draft.wrappedValue, forModelId: model.id))
                ttsCustomVoiceTexts.removeValue(forKey: model.id)
                ttsCustomModeActive.remove(model.id)
            }
    }
}

#Preview { ModelsView() }

#Preview("Realtime") {
    ModelsView().modelsList(.loaded(.init(
        models: [
            LLMModel(id: "voice-a", mode: .realtime, providerName: "OpenAI"),
            LLMModel(id: "voice-b", mode: .realtime, providerName: "Azure")
        ],
        selectedRealtimeModelId: "voice-b"
    )))
}
