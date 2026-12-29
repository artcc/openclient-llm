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
    @Binding var bubbleSelection: MessageBubbleColor.Selection
    @Binding var textColor: MessageBubbleColor.TextColor
    let onCustomColorChanged: (MessageBubbleColor) -> Void
    let onSelectIcon: (AppIcon) -> Void

#if os(iOS)
    private let iconSize: CGFloat = 40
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
        let options = AppearanceOptions(locale: locale, showsCustomColor: bubbleSelection == .custom)
        Section {
            ForEach(options.rows) { row in
                appearanceRow(row, options: options)
            }
            BubbleColorPreview(color: loadedState.messageBubbleColor)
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
#endif
        case .theme:
            Picker(selection: $theme) {
                Text("System").tag(AppTheme.system)
                Text("Light").tag(AppTheme.light)
                Text("Dark").tag(AppTheme.dark)
            } label: {
                appearanceLabel(row.title, symbol: themeSymbol)
            }
        case .bubbleColor:
            Picker(selection: $bubbleSelection) {
                ForEach(options.bubbleColors) { Text(verbatim: $0.title).tag($0.id) }
            } label: {
                appearanceLabel(row.title, symbol: "bubble.right.fill")
            }
            .menuOrder(.fixed)
        case .customColor:
            CustomBubbleColorPicker(
                title: row.title, color: loadedState.messageBubbleColor, onChange: onCustomColorChanged
            )
        case .textColor:
            Picker(selection: $textColor) {
                ForEach(options.textColors) { Text(verbatim: $0.title).tag($0.id) }
            } label: {
                appearanceLabel(row.title, symbol: "textformat")
            }
            .menuOrder(.fixed)
        }
    }

#if os(iOS)
    private func appIconButton(_ title: String) -> some View {
        Button {
            AppTips.appIconSelection.invalidate(reason: .actionPerformed)
            isShowingSelection = true
        } label: {
            HStack(spacing: 12) {
                AppIconPreviewImage(icon: loadedState.selectedAppIcon)
                    .scaledToFit()
                    .frame(width: iconSize, height: iconSize)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                    Text(loadedState.selectedAppIcon.localizedName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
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

    @ViewBuilder
    private func appearanceLabel(_ title: String, symbol: String) -> some View {
#if os(iOS)
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)
                .accessibilityHidden(true)
            Text(verbatim: title)
        }
#else
        Label(title, systemImage: symbol)
#endif
    }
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
    let title: String
    let color: MessageBubbleColor
    let onChange: (MessageBubbleColor) -> Void

    var body: some View {
        ColorPicker(title, selection: Binding(
            get: { color.background },
            set: { onChange(MessageBubbleColor(custom: $0.resolve(in: environment))) }
        ), supportsOpacity: false)
    }
}

#Preview("Appearance") {
    @Previewable @State var state = SettingsViewModel.LoadedState(messageBubbleColor: .init(selection: .custom))
    Form {
        AppearanceSettingsSection(
            loadedState: state,
            theme: $state.appTheme,
            bubbleSelection: $state.messageBubbleColor.selection,
            textColor: $state.messageBubbleColor.textColor,
            onCustomColorChanged: { state.messageBubbleColor.updateCustomColor($0) },
            onSelectIcon: { _ in }
        )
    }
    .formStyle(.grouped)
}
