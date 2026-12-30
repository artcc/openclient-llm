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
    var selectedIDs: Set<String> = []
    var onSelect: ((SkillInfo, Bool) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var preview: SkillInfo?

    var body: some View {
        Group {
            if hasAccess() {
                catalogView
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
    }

    private var catalogView: some View {
        AppSheet(title: Text("Skills"), isRefreshing: catalog.isLoading, onRefresh: onRefresh) {
            content
#if os(iOS)
                .navigationDestination(isPresented: Binding(
                    get: { preview != nil },
                    set: { if !$0 { preview = nil } }
                )) {
                    if let preview { previewContent(preview) }
                }
#endif
        }
#if os(macOS)
        .sheet(item: $preview) { skill in
            AppSheet(title: Text("Skill Preview")) {
                previewContent(skill)
            }
        }
#endif
    }

    @ViewBuilder
    private func previewContent(_ skill: SkillInfo) -> some View {
        if isCurrent(skill) {
            SkillPreviewView(
                skill: skill,
                loadInstructions: {
                    guard isCurrent(skill) else { throw CancellationError() }
                    let text = try await catalog.preview(skill, isAuthorized: hasAccess)
                    guard isCurrent(skill) else { throw CancellationError() }
                    return text
                },
                loadResources: {
                    guard isCurrent(skill) else { throw CancellationError() }
                    let paths = try await catalog.resources(skill, isAuthorized: hasAccess)
                    guard isCurrent(skill) else { throw CancellationError() }
                    return paths
                }
            )
        }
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
                selectedIDs: selectedIDs,
                onSelect: selectionAction
            )
        }
    }

    private func isCurrent(_ skill: SkillInfo) -> Bool {
        hasAccess() && !catalog.isLoading && catalog.errorMessage == nil
            && skill.isPortable && catalog.items.contains(skill)
    }

    private var selectionAction: ((SkillInfo, Bool) -> Void)? {
        guard let onSelect else { return nil }
        return { skill, selected in
            guard isCurrent(skill), catalog.isEnabled(skill) else { return }
            onSelect(skill, selected)
        }
    }
}

private struct SkillsList: View {
    private enum Filter { case all, enabled, disabled }

    let items: [SkillInfo]
    let enabledIDs: Set<String>
    let onEnable: (Bool, [SkillInfo]) -> Void
    let onPreview: (SkillInfo) -> Void
    var selectedIDs: Set<String> = []
    let onSelect: ((SkillInfo, Bool) -> Void)?
    @State private var query = ""
    @State private var filter = Filter.all
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        let visible = filteredItems
        let eligible = visible.filter(\.isPortable)
#if os(macOS)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                searchField
                filterPicker
                    .labelsHidden()
                    .fixedSize()
                bulkActions(eligible)
                    .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            enabledCount
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .accessibilityAddTraits(.isHeader)
            Divider()
            if visible.isEmpty {
                noMatches
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visible) { skill in
                    row(skill)
                }
                .listStyle(.inset)
            }
            Divider()
            guidance
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
#else
        List {
            Section {
                filterPicker
                bulkActions(eligible)
            } footer: {
                guidance
            }
            Section {
                if visible.isEmpty {
                    noMatches
                        .frame(maxWidth: .infinity)
                }
                ForEach(visible) { skill in
                    row(skill)
                }
            } header: {
                enabledCount
            }
        }
        .searchFocused($isSearchFocused)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search skills")
        .scrollDismissesKeyboard(.interactively)
#endif
    }

#if os(macOS)
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search skills", text: $query)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .onExitCommand {
                    query = ""
                    isSearchFocused = false
                }
            if !query.isEmpty {
                Button("Clear Search", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.quaternary, in: .capsule)
    }
#endif

    private var filterPicker: some View {
        Picker("Show", selection: $filter) {
            Text("All Skills").tag(Filter.all)
            Text("Enabled").tag(Filter.enabled)
            Text("Disabled").tag(Filter.disabled)
        }
        .pickerStyle(.menu)
    }

    private var guidance: some View {
        VStack(alignment: .leading, spacing: 4) {
            if onSelect != nil {
                Text("Choose skills for your next message here or type / in the message field.")
            }
            Text("""
                When a skill is used, the model receives its instructions. Models with tool support \
                also receive a list of text files, can read them and can choose enabled skills automatically.
                """)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var enabledCount: some View {
        Text("Skills enabled: \(enabledIDs.count) of \(items.count(where: \.isPortable))")
    }

    private var noMatches: some View {
        ContentUnavailableView(
            "No Matching Skills",
            systemImage: "magnifyingglass",
            description: Text("Change the search or filter to see more skills.")
        )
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
        let isEnabled = Binding(get: { enabled }, set: { onEnable($0, [skill]) })
        return VStack(alignment: .leading, spacing: 6) {
            if skill.isPortable {
#if os(macOS)
                HStack(spacing: 12) {
                    SkillSummary(skill: skill)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    actions(skill, enabled: enabled)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                    Toggle(isOn: isEnabled) {
                        Text(verbatim: MCPDisplayText.escapedForCodeDisplay(skill.name))
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                .padding(.vertical, 4)
#else
                Toggle(isOn: isEnabled) {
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
#endif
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
        Button("Preview") {
            isSearchFocused = false
            onPreview(skill)
        }
        .accessibilityLabel("Preview \(skill.name)")
        if let onSelect, enabled {
            let selected = selectedIDs.contains(skill.id)
            Toggle(isOn: Binding(get: { selected }, set: { onSelect(skill, $0) })) {
                Label("Use for Next Message", systemImage: selected ? "checkmark.circle.fill" : "circle")
            }
            .toggleStyle(.button)
            .accessibilityLabel("Use \(skill.name) for the next message")
        }
    }
}

struct SkillSummary: View {
    let skill: SkillInfo
    var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: MCPDisplayText.escapedForCodeDisplay(skill.name))
                .font(expanded ? .title3.weight(.semibold) : .headline)
                .foregroundStyle(Color.primary)
            if let description = skill.description, !description.isEmpty {
                Text(verbatim: MCPDisplayText.escapedForCodeDisplay(description))
                    .font(expanded ? .body : .subheadline)
                    .lineLimit(expanded ? nil : 3)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { metadata }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 3) { metadata }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var metadata: some View {
        if let version = skill.version, !version.isEmpty {
            Text("Version: \(MCPDisplayText.escapedForCodeDisplay(version))")
        }
        if !skill.visibility.isEmpty {
            Text("Visibility: \(MCPDisplayText.escapedForCodeDisplay(skill.visibility))")
        }
    }
}

#if os(iOS)
#Preview("Chat skills – compact") {
    AppSheet(title: Text("Skills"), onRefresh: {}, content: {
        SkillsList(
            items: [
                SkillInfo(id: "1", name: "review", description: "Review a document for clarity.", version: "2"),
                SkillInfo(id: "2", name: "external", isPortable: false)
            ],
            enabledIDs: ["1"], onEnable: { _, _ in }, onPreview: { _ in },
            selectedIDs: ["1"], onSelect: { _, _ in }
        )
    })
    .frame(width: 320)
}
#endif

#Preview("Settings skills – wide") {
    let list = SkillsList(
        items: [
            SkillInfo(id: "1", name: "review", description: "Review a document.", version: "2", visibility: "private"),
            SkillInfo(id: "2", name: "summarize", description: "Summarize a report.", version: "1"),
            SkillInfo(id: "3", name: "external", isPortable: false)
        ],
        enabledIDs: ["1"], onEnable: { _, _ in }, onPreview: { _ in }, onSelect: nil
    )
    AppSheet(title: Text("Skills"), onRefresh: {}, content: { list })
#if os(iOS)
        .frame(width: 700)
#endif
}

#Preview("Empty catalog") {
    SkillsSheet(catalog: SkillCatalog(), onRefresh: {})
}
