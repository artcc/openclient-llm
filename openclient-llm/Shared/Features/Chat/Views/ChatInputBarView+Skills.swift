//
//  ChatInputBarView+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

extension ChatInputBarView {
    func skillsButton(enabledCount: Int) -> some View {
        Button(action: onSkillsButtonTapped) {
            Image(systemName: "books.vertical")
                .font(.title2)
                .foregroundStyle(enabledCount > 0 ? Color.appAccent : .secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Skills")
        .accessibilityValue(Text("\(enabledCount) enabled"))
        .help("Skills")
    }

    @ViewBuilder
    var skillControls: some View {
        if let selectedSkill {
            HStack {
                Label(
                    isPreparingSkill
                        ? String(localized: "Preparing skill: \(selectedSkill.name)...")
                        : String(localized: "Next message: \(selectedSkill.name)"),
                    systemImage: "books.vertical"
                )
                .font(.subheadline)
                .lineLimit(2)
                .truncationMode(.middle)
                Spacer(minLength: 0)
                Button {
                    onSelectSkill(nil, nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPreparingSkill
                    ? String(localized: "Cancel preparation and remove \(selectedSkill.name)")
                    : String(localized: "Remove \(selectedSkill.name) from the next message"))
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
        } else if let enabledSkills, !enabledSkills.isEmpty, !state.isStreaming,
                  !state.isRecording, !state.isStartingRecording, !state.isTranscribing,
                  let token = skillToken {
            let prefix = token.dropFirst().lowercased()
            let matches = enabledSkills.filter { $0.name.hasPrefix(prefix) }
            if !matches.isEmpty {
                skillSuggestions(matches, token: token)
            }
        }
    }

    private var skillToken: String? {
        guard inputText.first == "/" else { return nil }
        // A portable name is at most 64 ASCII bytes. Avoid scanning a whole pasted path.
        let token = inputText.prefix(66).prefix { !$0.isWhitespace }
        guard token.utf8.count <= 65 else { return nil }
        return String(token)
    }

    private func skillSuggestions(_ skills: [SkillInfo], token: String) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(skills) { skill in
                    Button {
                        guard token == skillToken else { return }
                        onSelectSkill(skill, token)
                        isInputFocused = true
                    } label: {
                        Text(verbatim: "/\(skill.name)")
                            .font(.callout.weight(.medium))
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Use \(skill.name) for the next message")
                    .accessibilityHint("Replaces \(token) with a removable skill selection.")
                }
            }
            .padding(.horizontal, 12)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Skill suggestions")
    }
}
