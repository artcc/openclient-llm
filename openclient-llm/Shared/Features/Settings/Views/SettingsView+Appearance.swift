//
//  SettingsView+Appearance.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 26/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI
#if os(iOS)
import TipKit
#endif

extension SettingsView {
    func appearanceSection(_ loadedState: SettingsViewModel.LoadedState) -> some View {
        AppearanceSettingsSection(
            loadedState: loadedState,
            theme: Binding(
                get: { viewModel.storedTheme },
                set: { viewModel.send(.appThemeSelected($0)) }
            ),
            showInMenuBar: Binding(
                get: { viewModel.showInMenuBar },
                set: { viewModel.send(.showInMenuBarToggled($0)) }
            ),
            bubbleSelection: Binding(
                get: { loadedState.messageBubbleColor.selection },
                set: { viewModel.send(.messageBubbleColorSelected($0)) }
            ),
            textColor: Binding(
                get: { loadedState.messageBubbleColor.textColor },
                set: { viewModel.send(.messageTextColorSelected($0)) }
            ),
            onCustomColorChanged: { viewModel.send(.customBubbleColorChanged($0)) },
            onSelectIcon: { viewModel.send(.appIconSelected($0)) }
        )
    }
}

private struct AppearanceSettingsSection: View {
    @Environment(\.locale) private var locale
    let loadedState: SettingsViewModel.LoadedState
    @Binding var theme: AppTheme
    @Binding var showInMenuBar: Bool
    @Binding var bubbleSelection: MessageBubbleColor.Selection
    @Binding var textColor: MessageBubbleColor.TextColor
    let onCustomColorChanged: (MessageBubbleColor) -> Void
    let onSelectIcon: (AppIcon) -> Void

#if os(iOS)
    @ScaledMetric(relativeTo: .body) private var appIconSize: CGFloat = 20
    @State private var isShowingSelection = false
#endif

    private var themeSymbol: String {
        switch theme {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.stars.fill"
        }
    }

    var body: some View {
        let options = AppearanceOptions(locale: locale)
        Section {
            ForEach(options.rows) { row in
                appearanceRow(row, options: options)
            }
        } header: {
            Text(String(localized: "Appearance"))
        } footer: {
#if os(iOS)
            Text(String(localized: "Customize the icon and appearance of OpenClient."))
#else
            Text(String(localized: "Choose light or dark mode, or match the system appearance."))
#endif
        }
        .pickerStyle(.menu)
    }

    @ViewBuilder
    private func appearanceRow(
        _ row: AppearanceOptions.Item<AppearanceOptions.Row>,
        options: AppearanceOptions
    ) -> some View {
        switch row.id {
#if os(iOS)
        case .appIcon:
            appIconButton(row.title)
#elseif os(macOS)
        case .menuBar:
            Toggle(isOn: $showInMenuBar) {
                Label(row.title, systemImage: "menubar.rectangle")
            }
#endif
        case .theme:
            Picker(selection: $theme) {
                Text("System").tag(AppTheme.system)
                Text("Light").tag(AppTheme.light)
                Text("Dark").tag(AppTheme.dark)
            } label: {
                Label(row.title, systemImage: themeSymbol)
            }
        case .messageColors:
#if os(macOS)
            VStack(alignment: .leading, spacing: 12) {
                messageColors(title: row.title, options: options)
            }
#else
            messageColors(title: row.title, options: options)
#endif
        }
    }

    @ViewBuilder
    private func messageColors(title: String, options: AppearanceOptions) -> some View {
        Picker(selection: $bubbleSelection) {
            ForEach(options.bubbleColors) { Text(verbatim: $0.title).tag($0.id) }
        } label: {
            Label(title, systemImage: "bubble.right")
        }
        .menuOrder(.fixed)
        .listRowSeparator(.hidden, edges: .bottom)

        if bubbleSelection == .custom {
            CustomBubbleColorPicker(color: loadedState.messageBubbleColor, onChange: onCustomColorChanged)
                .listRowSeparator(.hidden)
        }

        Picker(selection: $textColor) {
            ForEach(options.textColors) { Text(verbatim: $0.title).tag($0.id) }
        } label: {
            Label("Message Text Color", systemImage: "textformat")
        }
        .menuOrder(.fixed)
        .listRowSeparator(.hidden)

        BubbleColorPreview(color: loadedState.messageBubbleColor)
            .listRowSeparator(.hidden, edges: .top)
    }

#if os(iOS)
    private func appIconButton(_ title: String) -> some View {
        Button {
            AppTips.appIconSelection.invalidate(reason: .actionPerformed)
            isShowingSelection = true
        } label: {
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title)
                        Text(loadedState.selectedAppIcon.localizedName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    AppIconPreviewImage(icon: loadedState.selectedAppIcon, fallbackPadding: 0)
                        .frame(width: appIconSize, height: appIconSize)
                        .clipShape(.rect(cornerRadius: appIconSize * 0.225))
                        .accessibilityHidden(true)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .popoverTip(loadedState.canChangeAppIcon ? AppTips.appIconSelection : nil)
        .sheet(isPresented: $isShowingSelection) {
            AppIconSelectionView(
                selectedIcon: loadedState.selectedAppIcon,
                canChangeIcon: loadedState.canChangeAppIcon,
                isChangingIcon: loadedState.isChangingAppIcon,
                errorMessage: loadedState.appIconError,
                categories: loadedState.visibleAppIconCategories,
                onSelect: onSelectIcon
            )
        }
    }
#endif
}

private struct BubbleColorPreview: View {
    @Environment(\.self) private var environment
    let color: MessageBubbleColor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This is how your messages will look.")
                .modifier(UserMessageBubbleStyle(color: color))
                .frame(maxWidth: .infinity, alignment: .trailing)
            if color.resolved(in: environment).hasLowContrast {
                Label("Low contrast. Choose Automatic for easier reading.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct CustomBubbleColorPicker: View {
    @Environment(\.self) private var environment
    let color: MessageBubbleColor
    let onChange: (MessageBubbleColor) -> Void

    var body: some View {
        ColorPicker("Custom Color", selection: Binding(
            get: { color.background },
            set: { onChange(MessageBubbleColor(custom: $0.resolve(in: environment))) }
        ), supportsOpacity: false)
    }
}

#Preview("Appearance") {
    @Previewable @State var state = SettingsViewModel.LoadedState(messageBubbleColor: .init(selection: .custom))
    @Previewable @State var showInMenuBar = true
    Form {
        AppearanceSettingsSection(
            loadedState: state,
            theme: $state.appTheme,
            showInMenuBar: $showInMenuBar,
            bubbleSelection: $state.messageBubbleColor.selection,
            textColor: $state.messageBubbleColor.textColor,
            onCustomColorChanged: { state.messageBubbleColor.updateCustomColor($0) },
            onSelectIcon: { _ in }
        )
    }
    .formStyle(.grouped)
}
