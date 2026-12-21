//
//  SkillsSheet.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct SkillsSheet: View {
    let catalog: SkillCatalog
    let onRefresh: () -> Void
    var hasAccess: () -> Bool = { true }
    var onSelect: ((SkillInfo) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var preview: SkillInfo?

    var body: some View {
        Group {
            if hasAccess() {
                NavigationStack {
                    content
#if os(macOS)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
#endif
                        .navigationTitle("Skills")
#if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
#endif
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                ToolbarRefreshButton(isRefreshing: catalog.isLoading, action: onRefresh)
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { dismiss() }
                            }
                        }
                        .navigationDestination(isPresented: Binding(
                            get: { preview != nil },
                            set: { if !$0 { preview = nil } }
                        )) {
                            if let preview, isCurrent(preview) {
                                SkillPreviewView(
                                    skill: preview,
                                    loadInstructions: {
                                        guard isCurrent(preview) else { throw CancellationError() }
                                        let text = try await catalog.preview(preview, isAuthorized: hasAccess)
                                        guard isCurrent(preview) else { throw CancellationError() }
                                        return text
                                    },
                                    loadResources: {
                                        guard isCurrent(preview) else { throw CancellationError() }
                                        let paths = try await catalog.resources(preview, isAuthorized: hasAccess)
                                        guard isCurrent(preview) else { throw CancellationError() }
                                        return paths
                                    }
                                )
                            }
                        }
                }
                .onChange(of: preview.map(isCurrent)) { _, current in
                    if current == false { preview = nil }
                }
            } else {
                Color.clear.onAppear {
                    preview = nil
                    dismiss()
                }
            }
        }
#if os(macOS)
        .frame(width: 520, height: 480)
#endif
    }

    @ViewBuilder
    private var content: some View {
        if catalog.isLoading {
            ProgressView("Loading skills...")
        } else if let message = catalog.errorMessage {
            ContentUnavailableView {
                Label("Skills Unavailable", systemImage: "exclamationmark.triangle")
            } description: {
                Text(verbatim: message)
            } actions: {
                Button("Retry", action: onRefresh)
            }
        } else if catalog.items.isEmpty {
            ContentUnavailableView(
                "No Skills",
                systemImage: "books.vertical",
                description: Text("No skills are available for this account on the configured server.")
            )
        } else {
            SkillsList(
                items: catalog.items,
                enabledIDs: Set(catalog.enabled.map(\.id)),
                onEnable: { enabled, skills in
                    guard hasAccess(), !catalog.isLoading, catalog.errorMessage == nil else { return }
                    catalog.setEnabled(enabled, for: skills)
                },
                onPreview: { if isCurrent($0) { preview = $0 } },
                onSelect: selectionAction
            )
        }
    }

    private func isCurrent(_ skill: SkillInfo) -> Bool {
        hasAccess() && !catalog.isLoading && catalog.errorMessage == nil
            && skill.isPortable && catalog.items.contains(skill)
    }

    private var selectionAction: ((SkillInfo) -> Void)? {
        guard let onSelect else { return nil }
        return { skill in
            guard isCurrent(skill), catalog.isEnabled(skill) else { return }
            onSelect(skill)
            dismiss()
        }
    }
}

private struct SkillsList: View {
    private enum Filter { case all, enabled, disabled }

    let items: [SkillInfo]
    let enabledIDs: Set<String>
    let onEnable: (Bool, [SkillInfo]) -> Void
    let onPreview: (SkillInfo) -> Void
    let onSelect: ((SkillInfo) -> Void)?
    @State private var query = ""
    @State private var filter = Filter.all

    var body: some View {
        let visible = filteredItems
        let eligible = visible.filter(\.isPortable)
        List {
            Section {
                Picker("Show", selection: $filter) {
                    Text("All Skills").tag(Filter.all)
                    Text("Enabled").tag(Filter.enabled)
                    Text("Disabled").tag(Filter.disabled)
                }
                .pickerStyle(.menu)
                bulkActions(eligible)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if onSelect != nil {
                        Text("Choose a skill for your next message here or type / in the message field.")
                    }
                    Text("""
                        When a skill is used, the model receives its instructions. Models with tool support \
                        also receive a list of text files, can read them and can choose enabled skills automatically.
                        """)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                if visible.isEmpty {
                    ContentUnavailableView(
                        "No Matching Skills",
                        systemImage: "magnifyingglass",
                        description: Text("Change the search or filter to see more skills.")
                    )
                }
                ForEach(visible) { skill in
                    row(skill)
                }
            } header: {
                Text("Skills enabled: \(enabledIDs.count) of \(items.count(where: \.isPortable))")
            }
        }
        .searchable(text: $query, prompt: "Search skills")
    }

    private var filteredItems: [SkillInfo] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { skill in
            if filter == .enabled && !enabledIDs.contains(skill.id) { return false }
            if filter == .disabled && (!skill.isPortable || enabledIDs.contains(skill.id)) { return false }
            return search.isEmpty || skill.name.localizedStandardContains(search)
                || skill.description?.localizedStandardContains(search) == true
        }
    }

    private func bulkActions(_ eligible: [SkillInfo]) -> some View {
        Menu {
            Button("Enable All Shown") { onEnable(true, eligible) }
                .disabled(eligible.allSatisfy { enabledIDs.contains($0.id) })
            Button("Disable All Shown") { onEnable(false, eligible) }
                .disabled(!eligible.contains { enabledIDs.contains($0.id) })
        } label: {
            Label("Manage Shown Skills (\(eligible.count))", systemImage: "checklist")
        }
        .disabled(eligible.isEmpty)
    }

    private func row(_ skill: SkillInfo) -> some View {
        let enabled = enabledIDs.contains(skill.id)
        return VStack(alignment: .leading, spacing: 6) {
            if skill.isPortable {
                Toggle(isOn: Binding(get: { enabled }, set: { onEnable($0, [skill]) })) {
                    SkillSummary(skill: skill)
                }
                .toggleStyle(.switch)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { actions(skill, enabled: enabled) }
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading) { actions(skill, enabled: enabled) }
                }
                .buttonStyle(.bordered)
                .font(.subheadline)
            } else {
                SkillSummary(skill: skill)
                Label("Unavailable: this skill has no portable package.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func actions(_ skill: SkillInfo, enabled: Bool) -> some View {
        Button("Preview") { onPreview(skill) }
            .accessibilityLabel("Preview \(skill.name)")
        if let onSelect, enabled {
            Button("Use for Next Message") { onSelect(skill) }
                .accessibilityLabel("Use \(skill.name) for the next message")
        }
    }
}

struct SkillSummary: View {
    let skill: SkillInfo
    var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: MCPDisplayText.escapedForCodeDisplay(skill.name))
                .font(.headline)
                .foregroundStyle(Color.primary)
            if let description = skill.description, !description.isEmpty {
                Text(verbatim: MCPDisplayText.escapedForCodeDisplay(description))
                    .lineLimit(expanded ? nil : 3)
            }
            if let version = skill.version, !version.isEmpty {
                Text("Version: \(MCPDisplayText.escapedForCodeDisplay(version))")
            }
            if !skill.visibility.isEmpty {
                Text("Visibility: \(MCPDisplayText.escapedForCodeDisplay(skill.visibility))")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview("Chat skills – compact") {
    NavigationStack {
        SkillsList(
            items: [
                SkillInfo(id: "1", name: "review", description: "Review a document for clarity.", version: "2"),
                SkillInfo(id: "2", name: "external", isPortable: false)
            ],
            enabledIDs: ["1"], onEnable: { _, _ in }, onPreview: { _ in }, onSelect: { _ in }
        )
        .navigationTitle("Skills")
    }
    .frame(width: 320)
}

#Preview("Settings skills – wide") {
    NavigationStack {
        SkillsList(
            items: [SkillInfo(id: "1", name: "review", version: "2", visibility: "private")],
            enabledIDs: [], onEnable: { _, _ in }, onPreview: { _ in }, onSelect: nil
        )
        .navigationTitle("Skills")
    }
    .frame(width: 520)
}

#Preview("Empty catalog") {
    SkillsSheet(catalog: SkillCatalog(), onRefresh: {})
}
