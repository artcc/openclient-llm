//
//  MessageBubbleView+SpeechPlayback.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

extension MessageBubbleView {
    var speakButton: some View {
        let isActive = speechPlayback != .idle
        let actionLabel = isActive ? String(localized: "Stop") : String(localized: "Listen")
        let status: String? = switch speechPlayback {
        case .idle: nil
        case .preparing: String(localized: "Preparing audio...")
        case .playing: String(localized: "Playing audio")
        }

        return Button {
            if isActive {
                onStopSpeakingTapped?()
            } else {
                onSpeakTapped?()
            }
        } label: {
            HStack(spacing: 4) {
                if let status {
                    Text(status)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: isActive ? "stop.circle.fill" : "speaker.wave.2")
                    .foregroundStyle(isActive ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            }
            .font(.caption)
#if os(iOS)
            .frame(minWidth: 44, minHeight: 44)
#else
            .frame(minWidth: 28, minHeight: 28)
#endif
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(actionLabel)
        .accessibilityValue(status ?? "")
        .help(actionLabel)
    }
}
