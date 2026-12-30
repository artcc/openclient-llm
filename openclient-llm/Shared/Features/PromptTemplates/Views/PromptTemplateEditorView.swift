//
//  PromptTemplateEditorView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 04/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct PromptTemplateEditorView: View {
    // MARK: - Properties

    @Bindable var editor: PromptTemplatesViewModel.Editor
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss

    // MARK: - View

    var body: some View {
        Group {
            #if os(macOS)
            macOSBody
            #else
            NavigationStack {
                fields
                    .navigationTitle(editor.isNew
                        ? String(localized: "New Template")
                        : String(localized: "Edit Template"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(String(localized: "Cancel")) {
                                dismiss()
                            }
                            .disabled(editor.isSaving)
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button(String(localized: "Save"), action: onSave)
                                .disabled(!editor.canSave)
                        }
                    }
            }
            #endif
        }
        .interactiveDismissDisabled(editor.isSaving)
        #if os(macOS)
        .frame(width: 500, height: 460)
        #endif
    }
}

// MARK: - Private

private extension PromptTemplateEditorView {
    #if os(macOS)
    var macOSBody: some View {
        VStack(spacing: 0) {
            HStack {
                Button(String(localized: "Cancel")) {
                    dismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(editor.isSaving)

                Spacer()

                Text(editor.isNew
                    ? String(localized: "New Template")
                    : String(localized: "Edit Template"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                Spacer()

                Button(String(localized: "Save"), action: onSave)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!editor.canSave)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            fields
        }
    }
    #endif

    var fields: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Title"))
                    .font(.headline)
                    .padding(.horizontal)

                TextField(String(localized: "e.g. Coding Assistant"), text: $editor.title)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(String(localized: "Title"))
                    .padding(.horizontal)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Prompt"))
                    .font(.headline)
                    .padding(.horizontal)

                TextEditor(text: $editor.content)
                    .font(.body)
                    .accessibilityLabel(String(localized: "Prompt"))
                    .frame(minHeight: 160, maxHeight: .infinity)
                    #if os(macOS)
                    .frame(minHeight: 200)
                    #endif
                    .padding(.horizontal)
            }
        }
        .padding(.vertical)
        .disabled(editor.isSaving)
        .safeAreaInset(edge: .bottom) {
            if let message = editor.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .padding()
            }
        }
    }
}

#Preview {
    PromptTemplateEditorView(editor: .init(original: nil)) {}
}
