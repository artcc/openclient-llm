//
//  SettingsViewModel+Events.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 10/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension SettingsViewModel {
    // MARK: - Input

    func send(_ event: Event) {
        switch event {
        case .cloudSyncToggled, .cloudSyncConflictResolved, .cloudSyncConflictCancelled,
             .syncNowTapped, .cloudSyncRetryTapped, .cloudAccountReviewConfirmed,
             .cloudAccountReviewCancelled, .cloudAccountReviewDismissed:
            handleCloudSyncEvent(event)
        case .showTokenUsageToggled, .privacyScreenToggled:
            handlePreferenceToggleEvent(event)
        case .showInMenuBarToggled(let enabled):
            preferences.appearance.setShowInMenuBar(enabled)
        case .appThemeSelected, .messageBubbleColorSelected, .messageTextColorSelected,
             .customBubbleColorChanged, .messageBubbleColorRefreshed:
            handleAppearanceEvent(event)
        case .appIconSelected(let icon):
            changeAppIcon(to: icon)
        case .modelConfigurationChanged(let configuration):
            guard case .loaded(var loadedState) = state else { return }
            loadedState.modelConfiguration = preferences.model.save(configuration)
            state = .loaded(loadedState)
        case .skillsSheetDismissed, .webSearchToolNameChanged, .webSearchMaxResultsChanged, .fetchSearchToolsTapped,
             .fetchMCPToolsTapped, .mcpToolsToggled, .mcpToolsPermissionChanged:
            handleServerDiscoveryEvent(event)
        default:
            handleCoreEvent(event)
        }
    }

    // MARK: - Private

    private func handleAppearanceEvent(_ event: Event) {
        guard case .loaded(var loadedState) = state else { return }
        switch event {
        case .appThemeSelected(let theme):
            preferences.appearance.selectTheme(theme)
            loadedState.appTheme = theme
        case .messageBubbleColorSelected(let selection):
            // Preserve the most recent custom color, even when another window edited it.
            preferences.appearance.selectBubbleColor(selection)
        case .messageTextColorSelected(let textColor):
            preferences.appearance.selectTextColor(textColor)
        case .customBubbleColorChanged(let color):
            guard storedBubbleColor.selection == .custom else { return }
            preferences.appearance.updateCustomColor(color)
        case .messageBubbleColorRefreshed:
            guard loadedState.messageBubbleColor != storedBubbleColor else { return }
        default:
            return
        }
        loadedState.messageBubbleColor = storedBubbleColor
        state = .loaded(loadedState)
    }

    private func handleCoreEvent(_ event: Event) {
        switch event {
        case .viewAppeared:
            loadSettings()
            canShowMemoryTip = preferences.memoryTip.isEligible
        case .serverURLChanged(let url):
            updateServerURL(url)
        case .apiKeyChanged(let key):
            updateAPIKey(key)
        case .testConnectionTapped:
            testConnection()
        case .saveTapped:
            saveSettings()
        case .advancedServerSettingsOpened, .advancedServerSettingsCancelled, .advancedServerSettingsApplied,
             .customHeaderAdded, .customHeaderRemoved, .customHeaderChanged,
             .chatIDHeaderToggled, .chatIDHeaderNameChanged:
            handleAdvancedServerEvent(event)
        case .cloudAvailabilityRefresh:
            refreshCloudAvailability()
        case .resetConfirmed:
            canShowMemoryTip = false
            resetApp()
        case .requestNotificationPermissionTapped, .notificationStatusRefresh:
            handleNotificationEvent(event)
        default:
            break
        }
    }

    private func requestNotificationPermission() {
        Task {
            await notificationPermissionUseCase.execute()
            refreshNotificationStatus()
        }
    }

    private func handleNotificationEvent(_ event: Event) {
        switch event {
        case .requestNotificationPermissionTapped:
            requestNotificationPermission()
        case .notificationStatusRefresh:
            refreshNotificationStatus()
        default:
            break
        }
    }

    private func handleServerDiscoveryEvent(_ event: Event) {
        if case .skillsSheetDismissed = event {
            guard case .loaded(var current) = state, current.integrationServer == .storageUnavailable else { return }
            current.integrationServer = preferences.server.integrationServer(scope: preferences.discovery.scope)
            state = .loaded(current)
            return
        }
        handleWebSearchEvent(event)
        handleMCPEvent(event)
    }

    private func handleMCPEvent(_ event: Event) {
        switch event {
        case .fetchMCPToolsTapped:
            fetchMCPTools()
        case .mcpToolsToggled(let toolIds, let enabled, let catalog):
            toggleMCPTools(toolIds: toolIds, enabled: enabled, catalog: catalog)
        case .mcpToolsPermissionChanged(let toolIds, let permission, let catalog):
            updateMCPToolPermissions(toolIds: toolIds, permission: permission, catalog: catalog)
        default:
            break
        }
    }

    private func changeAppIcon(to icon: AppIcon) {
        guard case .loaded(var loadedState) = state,
              loadedState.canChangeAppIcon,
              !loadedState.isChangingAppIcon,
              loadedState.selectedAppIcon != icon else { return }

        loadedState.isChangingAppIcon = true
        loadedState.appIconError = nil
        state = .loaded(loadedState)

        Task {
            do {
                try await manageAppIconUseCase.select(icon)
                guard case .loaded(var currentState) = state else { return }
                currentState.selectedAppIcon = icon
                currentState.isChangingAppIcon = false
                state = .loaded(currentState)
            } catch {
                guard case .loaded(var currentState) = state else { return }
                currentState.isChangingAppIcon = false
                currentState.appIconError = String(localized: "The app icon could not be changed. Please try again.")
                state = .loaded(currentState)
            }
        }
    }
}
