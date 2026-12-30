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
        if !selectedSkills.isEmpty {
            selectedSkillRow
        }
        if let enabledSkills, !enabledSkills.isEmpty, !state.isStreaming, !isPreparingSkill,
           !state.isRecording, !state.isStartingRecording, !state.isTranscribing, let token = skillToken {
            let prefix = token.dropFirst().lowercased()
            let selectedIDs = Set(selectedSkills.map(\.id))
            let matches = enabledSkills.filter { !selectedIDs.contains($0.id) && $0.name.hasPrefix(prefix) }
            if !matches.isEmpty {
                skillSuggestions(matches, token: token)
            }
        }
    }

    private var selectedSkillRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(selectedSkills) { skill in
                        Button {
                            onRemoveSkill(skill)
                        } label: {
                            HStack(spacing: 6) {
                                Text(verbatim: skill.name)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: 220)
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.quaternary, in: .capsule)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isPreparingSkill
                            ? String(localized: "Cancel preparation and remove \(skill.name)")
                            : String(localized: "Remove \(skill.name) from the next message"))
                    }
                }
                .padding(.horizontal, 12)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
            .onChange(of: selectedSkills.count) { previous, current in
                if current > previous, let last = selectedSkills.last { proxy.scrollTo(last.id) }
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
