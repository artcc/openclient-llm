//
//  DeviceModelDetailView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct DeviceModelDetailView: View {
    let viewModel: ModelsViewModel
    let modelID: String

    @Environment(\.dismiss) private var dismiss
    @State private var removal: DeviceModelManager.Entry?

    var body: some View {
        NavigationStack {
            Form {
                if let entry = viewModel.deviceModels.entries.first(where: { $0.id == modelID }) {
                    DeviceModelDetails(entry: entry)
                    if entry.isReady {
                        Button {
                            viewModel.send(.modelTapped(entry.model))
                        } label: {
                            if viewModel.selectedModelID == modelID {
                                Label("Default Model", systemImage: "checkmark")
                            } else {
                                Text("Set as Default")
                            }
                        }
                        .disabled(viewModel.selectedModelID == modelID)
                    }
                    if entry.offer != nil {
                        downloadSection(entry)
                    }
                } else {
                    Text("This model is no longer available.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Model Info")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog(
                "Remove model files?", isPresented: Binding(
                    get: { removal != nil },
                    set: { if !$0 { removal = nil } }
                ), titleVisibility: .visible, presenting: removal
            ) { entry in
                Button("Remove Files", role: .destructive) {
                    let action: DeviceModelManager.Action = entry.installation == nil ? .discard : .remove
                    viewModel.deviceModels.send(action, for: entry)
                }
                Button("Cancel", role: .cancel) {}
            } message: { entry in
                Text("This deletes the files for \(entry.model.displayName) on this device. Your chats will be kept.")
            }
        }
#if os(macOS)
        .frame(width: 600, height: 560)
#endif
    }

    @ViewBuilder
    private func downloadSection(_ entry: DeviceModelManager.Entry) -> some View {
        let manager = viewModel.deviceModels
        let compatible = entry.unavailableReason == nil
        Section {
            if entry.installation != nil {
                if manager.isInUse(modelID) {
                    Text("Wait until this model finishes responding before removing it.")
                        .foregroundStyle(.secondary)
                }
                Button("Remove Model", role: .destructive) { removal = entry }
                    .disabled(manager.isInUse(modelID) || entry.phase == .removing)
            } else {
                switch entry.phase {
                case .available:
                    Button("Check Download Size and License") { manager.send(.prepare, for: entry) }
                        .disabled(!compatible)
                    Text("OpenClient will request release details from Hugging Face before you confirm the download.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .downloading:
                    Button("Pause") { manager.send(.pause, for: entry) }
                    cancelButton(entry)
                case .awaitingConfirmation:
                    Button("Confirm Download") { manager.send(.install, for: entry) }
                        .disabled(!compatible)
                    cancelButton(entry)
                case .paused:
                    Button("Resume Download") { manager.send(.install, for: entry) }
                        .disabled(!compatible)
                    cancelButton(entry)
                case .failed:
                    Button("Retry") { manager.send(entry.plan == nil ? .prepare : .install, for: entry) }
                        .disabled(!compatible)
                    cancelButton(entry)
                case .preparing, .verifying:
                    cancelButton(entry)
                case .removing, .installed, .pausing, .discarding:
                    EmptyView()
                }
            }
        }
    }

    private func cancelButton(_ entry: DeviceModelManager.Entry) -> some View {
        Button("Cancel Download", role: .destructive) { removal = entry }
    }
}

private struct DeviceModelDetails: View {
    let entry: DeviceModelManager.Entry

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: entry.model.displayName)
                    .font(.headline)
                DeviceModelStatusView(entry: entry)
            }
            if let offer = entry.offer {
                source(offer)
            } else {
                Text("Apple Intelligence is managed by the system. This model runs on your device.")
                    .foregroundStyle(.secondary)
            }
        }
        Section("Capabilities") {
            ForEach(entry.model.capabilities.sorted {
                $0.label.localizedStandardCompare($1.label) == .orderedAscending
            }, id: \.self) { capability in
                Label(capability.label, systemImage: capability.icon)
            }
            if let declared = entry.declaredContext?.positions ?? entry.model.maxInputTokens {
                LabeledContent("Context Window", value: declared.formatted())
                if let effective = entry.model.maxInputTokens, effective < declared {
                    LabeledContent("Context on this device", value: effective.formatted())
                }
            }
            if let output = entry.model.maxOutputTokens {
                LabeledContent("Output tokens", value: output.formatted())
            }
        }
        if let plan = entry.plan {
            Section("Download") {
                LabeledContent("License", value: plan.license ?? String(localized: "Unknown"))
                LabeledContent("Download size", value: deviceModelBytes(plan.totalBytes))
                if entry.installation != nil {
                    LabeledContent("Installed model files", value: deviceModelBytes(plan.totalBytes))
                }
                if entry.unavailableReason == nil {
                    Label("Compatible with this device", systemImage: "checkmark.circle")
                }
            }
        }
    }

    @ViewBuilder
    private func source(_ offer: DeviceModelOffer) -> some View {
        LabeledContent("Runtime", value: entry.model.providerName)
        if offer.hasValidFormat, let publisher = offer.repoID.split(separator: "/").first {
            if offer.isConversion {
                if let plan = entry.plan, plan.hasTrustedSource, plan.originalRepository != offer.repoID,
                   let original = plan.originalRepository.split(separator: "/").first {
                    LabeledContent("Original developer", value: String(original))
                }
                LabeledContent("Converted by", value: String(publisher))
            } else {
                LabeledContent("Provider", value: String(publisher))
            }
            if let hub = URL(string: "https://huggingface.co") {
                let release = hub.appending(path: offer.repoID).appending(path: "tree").appending(path: offer.revision)
                Link(destination: release) {
                    Label {
                        Text(verbatim: offer.repoID)
                    } icon: {
                        Image(systemName: "arrow.up.right.square")
                    }
                }
            }
            LabeledContent("Revision") {
                Text(verbatim: offer.revision)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
        }
    }
}

#Preview("Download details") {
    let offer = DeviceModelOffer(
        name: "Example", repoID: "Qwen/Example-MLX-4bit", revision: String(repeating: "a", count: 40)
    )
    Form {
        DeviceModelDetails(entry: .init(
            model: .mlxDeviceModel(offer: offer, contextSize: nil),
            offer: offer, plan: nil, installation: nil, phase: .available, unavailableReason: nil
        ))
    }
    .formStyle(.grouped)
}
