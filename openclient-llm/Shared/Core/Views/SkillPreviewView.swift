//
//  SkillPreviewView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct SkillPreviewView: View {
    let skill: SkillInfo
    let loadInstructions: @MainActor () async throws -> String
    let loadResources: @MainActor () async throws -> [String]

    @State private var instructions: String?
    @State private var resources: [String]?
    @State private var instructionsError: String?
    @State private var resourcesError: String?
    @State private var instructionAttempt = 0
    @State private var resourceAttempt = 0

    var body: some View {
        Form {
            Section {
                SkillSummary(skill: skill, expanded: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } footer: {
                Text("Previewing a skill does not enable it or send its contents to the model.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            resourceList
            Section("Instructions") {
                if let instructions {
                    Text(verbatim: instructions)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(nil)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                } else if let instructionsError {
                    retry(instructionsError) { instructionAttempt += 1 }
                } else {
                    ProgressView("Loading instructions...")
                }
            }
        }
#if os(macOS)
        .formStyle(.grouped)
#else
        .navigationTitle("Skill Preview")
        .navigationBarTitleDisplayMode(.inline)
#endif
        .task(id: instructionAttempt) {
            instructionsError = nil
            do {
                let text = try await loadInstructions()
                let displayText = await Self.displayInstructions(text)
                try Task.checkCancellation()
                instructions = displayText
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                instructionsError = (error as? SkillHubError)?.errorDescription
                    ?? String(localized: "Unable to load the instructions.")
            }
        }
        .task(id: resourceAttempt) {
            guard resourceAttempt > 0 else { return }
            resourcesError = nil
            do {
                let paths = try await loadResources()
                try Task.checkCancellation()
                resources = paths
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                resourcesError = (error as? SkillHubError)?.errorDescription
                    ?? String(localized: "Unable to inspect the skill package.")
            }
        }
    }

    @ViewBuilder
    private var resourceList: some View {
        if let resources {
            Section("Text Resources (\(resources.count))") {
                if resources.isEmpty {
                    Text("This skill has no readable text resources.")
                        .foregroundStyle(.secondary)
                }
                ForEach(resources, id: \.self) { path in
                    Text(verbatim: MCPDisplayText.escapedForCodeDisplay(path))
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            Section {
                if let resourcesError {
                    retry(resourcesError) { resourceAttempt += 1 }
                } else if resourceAttempt == 0 {
                    Button("Inspect Text Resources", systemImage: "doc.on.doc") { resourceAttempt += 1 }
                } else {
                    ProgressView("Inspecting resources...")
                }
            } footer: {
                Text("Downloads the package to list its readable files. No code runs and no links open.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @concurrent
    private static func displayInstructions(_ text: String) async -> String {
        MCPDisplayText.escapedForCodeDisplay(text)
    }

    private func retry(_ message: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
            Button("Retry", action: action)
        }
    }
}

#Preview("Instructions") {
    let preview = SkillPreviewView(
        skill: SkillInfo(id: "1", name: "review", description: "Review a document.", version: "2"),
        loadInstructions: { "# Review\nUse [the checklist](checklist.md) when reviewing a draft." },
        loadResources: { ["checklist.md", "examples/review.txt"] }
    )
#if os(macOS)
    AppSheet(title: Text("Skill Preview")) { preview }
#else
    NavigationStack { preview }
        .frame(width: 320)
#endif
}
