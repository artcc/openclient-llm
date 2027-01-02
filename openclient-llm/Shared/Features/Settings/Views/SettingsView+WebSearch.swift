//
//  SettingsView+WebSearch.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

// MARK: - Web Search

extension SettingsView {
    func webSearchBlock(_ loadedState: SettingsViewModel.LoadedState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            webSearchLoadButton(loadedState)
            if !loadedState.availableSearchTools.isEmpty {
                webSearchPicker(loadedState)
            }
            webSearchResults(loadedState)
            IntegrationStatusView(status: loadedState.webSearchStatus)
        }
    }

    func webSearchResults(_ loadedState: SettingsViewModel.LoadedState) -> some View {
        HStack {
            Label("Web Results", systemImage: "list.number")
#if os(iOS)
                .lineLimit(1)
                .truncationMode(.middle)
#else
                .fixedSize(horizontal: false, vertical: true)
#endif
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            Text("\(loadedState.webSearchMaxResults)")
                .foregroundStyle(.secondary)
                .fixedSize()
                .accessibilityHidden(true)
            Stepper(
                "Web Results",
                value: Binding(
                    get: { loadedState.webSearchMaxResults },
                    set: { viewModel.send(.webSearchMaxResultsChanged($0)) }
                ),
                in: 1...20
            )
            .labelsHidden()
            .fixedSize()
            .accessibilityValue(Text("\(loadedState.webSearchMaxResults)"))
        }
#if os(iOS)
        .frame(minHeight: 44)
#endif
    }

    func webSearchPicker(_ loadedState: SettingsViewModel.LoadedState) -> some View {
        HStack {
            Label("Search Tool", systemImage: "magnifyingglass")
                .accessibilityHidden(true)
            Spacer()
            Picker(
                String(localized: "Search Tool"),
                selection: Binding(
                    get: { loadedState.webSearchToolName },
                    set: { viewModel.send(.webSearchToolNameChanged($0)) }
                )
            ) {
                ForEach(loadedState.availableSearchTools) { tool in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tool.searchToolName)
                        Text(tool.searchProvider)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(tool.searchToolName)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityLabel("Search Tool")
        }
#if os(iOS)
        .frame(minHeight: 44)
#endif
    }

    func webSearchLoadButton(_ loadedState: SettingsViewModel.LoadedState) -> some View {
        Button {
            viewModel.send(.fetchSearchToolsTapped)
        } label: {
            Label(
                loadedState.availableSearchTools.isEmpty
                    ? String(localized: "Load Web Search Tools")
                    : String(localized: "Refresh Web Search Tools"),
                systemImage: "arrow.clockwise"
            )
            .fixedSize(horizontal: false, vertical: true)
            .integrationActionLabel()
        }
#if os(macOS)
        .buttonStyle(.bordered)
#else
        .buttonStyle(.plain)
#endif
        .disabled(loadedState.isLoadingSearchTools || loadedState.integrationServer == .unconfigured)
    }
}
