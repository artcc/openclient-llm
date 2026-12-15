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
                get: { loadedState.appTheme },
                set: { viewModel.send(.appThemeSelected($0)) }
            ),
            onSelectIcon: { viewModel.send(.appIconSelected($0)) }
        )
    }
}

private struct AppearanceSettingsSection: View {
    let loadedState: SettingsViewModel.LoadedState
    @Binding var theme: AppTheme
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
        Section {
#if os(iOS)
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
                        Text(String(localized: "App Icon"))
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
#endif
            Picker(selection: $theme) {
                Text("System").tag(AppTheme.system)
                Text("Light").tag(AppTheme.light)
                Text("Dark").tag(AppTheme.dark)
            } label: {
#if os(iOS)
                HStack(spacing: 12) {
                    Image(systemName: themeSymbol)
                        .resizable()
                        .scaledToFit()
                        .frame(width: iconSize, height: iconSize)
                        .accessibilityHidden(true)
                    Text("Theme")
                }
#else
                Label("Theme", systemImage: themeSymbol)
#endif
            }
            .pickerStyle(.menu)
        } header: {
            Text(String(localized: "Appearance"))
        } footer: {
#if os(iOS)
            Text(String(localized: "Customize the icon and appearance of OpenClient."))
#else
            Text(String(localized: "Choose light or dark mode, or match the system appearance."))
#endif
        }
    }
}

#Preview("Appearance") {
    @Previewable @State var theme = AppTheme.system
    Form {
        AppearanceSettingsSection(loadedState: .init(), theme: $theme, onSelectIcon: { _ in })
    }
    .formStyle(.grouped)
}
