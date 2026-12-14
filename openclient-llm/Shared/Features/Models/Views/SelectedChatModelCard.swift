//
//  SelectedChatModelCard.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct SelectedChatModelCard: View {
    let model: LLMModel
    let isUnavailable: Bool
    let showDetail: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: showDetail) {
            HStack(spacing: 12) {
                logo
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center) {
                        modelInfo
                        Spacer(minLength: 8)
                        badge
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        modelInfo
                        badge
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .contentShape(.rect)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.id)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
#if os(macOS)
        // Grouped Form ignores listRowBackground. Extend the fill through its row insets.
        .background {
            gradient
                .clipShape(.rect(cornerRadius: 12))
                .padding(-10)
        }
#else
        .listRowBackground(gradient)
#endif
        .accessibilityHint("Show model details")
    }

    private var gradient: LinearGradient {
        LinearGradient(
            colors: [Color.appAccent.opacity(0.16), Color.appAccent.opacity(0.04)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    @ViewBuilder
    private var logo: some View {
        if model.isOnDevice {
            Image(systemName: model.id == LLMModel.appleDeviceID ? "apple.logo" : "cpu")
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
        } else {
            ModelProviderLogo(model: model)
        }
    }

    private var modelInfo: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: model.displayName)
                .font(.headline)
            Text("Default for new chats")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if isUnavailable {
                Text("Unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var badge: some View {
        HStack(spacing: 4) {
            Image(systemName: model.isOnDevice ? "cpu" : model.provider.icon)
                .accessibilityHidden(true)
            Text(model.provider.label)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.appAccent.opacity(0.18), in: .capsule)
    }
}

#Preview("Chat models") {
    Form {
        Section {
            SelectedChatModelCard(model: .appleDeviceModel(contextSize: 4_096), isUnavailable: false) {}
        }
        Section {
            SelectedChatModelCard(
                model: LLMModel(id: "llama3.2", provider: .local, providerName: "Ollama"),
                isUnavailable: false
            ) {}
        }
        Section {
            SelectedChatModelCard(model: LLMModel(id: "gpt-5.4", providerName: "OpenAI"), isUnavailable: false) {}
        }
    }
    .formStyle(.grouped)
}

#Preview("Compact, dark") {
    Form {
        SelectedChatModelCard(model: .appleDeviceModel(contextSize: 4_096), isUnavailable: true) {}
    }
    .formStyle(.grouped)
    .frame(width: 360)
    .environment(\.dynamicTypeSize, .accessibility2)
    .preferredColorScheme(.dark)
}
