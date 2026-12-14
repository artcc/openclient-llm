//
//  DeviceModelsSection.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct DeviceModelsSection: View {
    let viewModel: ModelsViewModel
    let showsServerProgress: Bool
    let onShowDetail: (String) -> Void

    var body: some View {
        let manager = viewModel.deviceModels
        let entries = manager.entries
        Section {
            ExpandableModelRows(models: entries) { entry in
                let installed = entry.offer == nil || entry.installation != nil
                DeviceModelRow(entry: entry, isSelected: installed && entry.id == viewModel.selectedModelID) {
                    if entry.isReady {
                        viewModel.send(.modelTapped(entry.model))
                    } else {
                        onShowDetail(entry.id)
                    }
                } showDetail: {
                    onShowDetail(entry.id)
                }
            }
            if let error = manager.inventoryError {
                Label(error, systemImage: "exclamationmark.triangle")
                Button("Retry") { viewModel.send(.refreshTapped) }
            }
        } header: {
#if os(macOS)
            HStack(spacing: 7) {
                Image(systemName: "cpu")
                    .foregroundStyle(.secondary)
                Text("On Device")
                Spacer()
                Text(entries.count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
#else
            Text("On Device")
#endif
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Choose a ready model as the default for new chats. Text generation runs on this device.")
                if let bytes = manager.totalBytes {
                    Text("Model storage including partial downloads: \(deviceModelBytes(bytes))")
                } else if manager.inventoryError == nil {
                    Text("Checking on-device models...")
                }
                if showsServerProgress {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                        .accessibilityLabel("Loading...")
                }
            }
        }
    }
}

private struct DeviceModelRow: View {
    let entry: DeviceModelManager.Entry
    let isSelected: Bool
    let select: () -> Void
    let showDetail: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: select) {
                HStack(spacing: 12) {
                    Image(systemName: entry.offer == nil ? "apple.logo" : "cpu")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 32)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: entry.model.displayName)
                            .font(.body.weight(.medium))
                        DeviceModelStatusView(entry: entry)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.appAccent)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityHint(entry.isReady ? Text("Set as default model") : Text("Show model details"))
            Button(action: showDetail) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
#if os(iOS)
                    .frame(width: 50, height: 50)
#else
                    .frame(width: 30, height: 30)
#endif
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Model Info: \(entry.model.displayName)")
        }
        .buttonStyle(.plain)
    }
}

struct DeviceModelStatusView: View {
    let entry: DeviceModelManager.Entry

    var body: some View {
        Group {
            switch entry.phase {
            case .available:
                if entry.unavailableReason == nil {
                    status(Text("Available to download"), systemImage: "arrow.down.circle")
                }
            case .preparing:
                Text("Checking download...")
            case .awaitingConfirmation:
                Text("Awaiting download confirmation")
            case .downloading(let bytes):
                if let plan = entry.plan {
                    ProgressView(value: Double(bytes), total: Double(plan.totalBytes)) {
                        Text("Downloading: \(deviceModelBytes(bytes)) of \(deviceModelBytes(plan.totalBytes))")
                            .monospacedDigit()
                    }
                }
            case .verifying:
                Text("Verifying files...")
            case .pausing:
                Text("Pausing...")
            case .paused:
                Text("Download paused")
            case .discarding:
                Text("Cancelling download...")
            case .installed:
                if entry.isReady {
                    status(Text("Ready"), systemImage: "checkmark.circle")
                }
            case .removing:
                Text("Removing model...")
            case .failed(let message):
                status(Text(message), systemImage: "exclamationmark.triangle")
            }
            if let reason = entry.unavailableReason {
                Text(reason)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func status(_ text: Text, systemImage: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .accessibilityHidden(true)
            text
        }
    }
}

func deviceModelBytes(_ count: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
}

#Preview("On Device") {
    List {
        DeviceModelRow(
            entry: .init(
                model: .appleDeviceModel(contextSize: 4_096),
                offer: nil, plan: nil, installation: nil, phase: .installed, unavailableReason: nil
            ),
            isSelected: true, select: {}, showDetail: {}
        )
    }
}
