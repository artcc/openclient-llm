//
//  SettingsViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class SettingsViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case serverURLChanged(String)
        case apiKeyChanged(String)
        case testConnectionTapped
        case saveTapped
        case advancedServerSettingsOpened
        case advancedServerSettingsCancelled
        case advancedServerSettingsApplied
        case customHeaderAdded
        case customHeaderRemoved(UUID)
        case customHeaderChanged(ServerHTTPHeader)
        case chatIDHeaderToggled(Bool)
        case chatIDHeaderNameChanged(String)
        case cloudSyncToggled(Bool)
        case cloudSyncConflictResolved(keepLocal: Bool)
        case cloudSyncConflictCancelled
        case syncNowTapped
        case cloudSyncRetryTapped
        case cloudAccountReviewConfirmed
        case cloudAccountReviewCancelled
        case cloudAccountReviewDismissed
        case cloudAvailabilityRefresh
        case showTokenUsageToggled(Bool)
        case modelConfigurationChanged(ChatModelConfiguration)
        case webSearchToolNameChanged(String)
        case webSearchMaxResultsChanged(Int)
        case fetchSearchToolsTapped
        case resetConfirmed
        case requestNotificationPermissionTapped
        case notificationStatusRefresh
        case privacyScreenToggled(Bool)
        case fetchMCPToolsTapped
        case mcpToolToggled(toolId: String, enabled: Bool)
        case mcpToolsToggled(toolIds: [String], enabled: Bool)
        case mcpToolPermissionChanged(toolId: String, permission: MCPToolPermission)
        case mcpToolsPermissionChanged(toolIds: [String], permission: MCPToolPermission)
        case appThemeSelected(AppTheme)
        case messageBubbleColorSelected(MessageBubbleColor.Selection)
        case messageTextColorSelected(MessageBubbleColor.TextColor)
        case customBubbleColorChanged(MessageBubbleColor)
        case messageBubbleColorRefreshed
        case appIconSelected(AppIcon)
    }

    enum State: Equatable {
        case loading
        case loaded(LoadedState)
    }

    struct LoadedState: Equatable {
        var serverURL: String = ""
        var apiKey: String = ""
        var customHeaders: [ServerHTTPHeader] = []
        var customHeaderDraft: [ServerHTTPHeader]?
        var chatIDHeaderName: String?
        var chatIDHeaderNameDraft: String?
        var connectionStatus: ConnectionStatus = .idle
        var isSaved: Bool = false
        var serverPersistenceError: String?
        var serverPersistenceFailureCount: Int = 0
        var isCloudSyncEnabled: Bool = false
        var showTokenUsage: Bool = true
        var modelConfiguration: ChatModelConfiguration = .default
        var showCloudSyncConflictAlert: Bool = false
        var showCloudAccountReviewAlert: Bool = false
        var webSearchToolName: String = ""
        var webSearchMaxResults: Int = 10
        var availableSearchTools: [SearchToolItem] = []
        var isLoadingSearchTools: Bool = false
        var searchToolsError: String?
        var showLiteLLMHint: Bool = false
        var notificationPermissionStatus: NotificationPermissionStatus = .notDetermined
        var isPrivacyScreenEnabled: Bool = true
        var synchronizationResult: AppSynchronizationResult?
        var resetErrorMessage: String?
        var isTipJarEnabled: Bool = false
        var isFeedbackOptionVisible: Bool = true
        var availableMCPTools: [MCPToolInfo] = []
        var availableMCPServers: [MCPServerInfo] = []
        var failedMCPServerIds: Set<String> = []
        var enabledMCPToolIds: Set<String> = []
        var mcpToolPermissions: [String: MCPToolPermission] = [:]
        var mcpDiscoveryScope: String?
        var mcpDiscoveryRevision: Int = 0
        var isLoadingMCPTools: Bool = false
        var mcpToolsError: String?
        var appTheme: AppTheme = .system
        var messageBubbleColor = MessageBubbleColor()
        var selectedAppIcon: AppIcon = .defaultIcon
        var canChangeAppIcon: Bool = false
        var isChangingAppIcon: Bool = false
        var appIconError: String?
        var visibleAppIconCategories: [AppIcon.Category] = AppIcon.Category.allCases
    }

    enum ConnectionStatus: Equatable {
        case idle
        case testing
        case success
        case failure(String)
    }

    var state: State
    let supporter: SupporterViewModel
    private let logUseCase: LogUseCaseProtocol

    var cloudSyncStatus: CloudSyncStatus {
        cloudSyncRuntimeStore.status
    }

    var lastSuccessfulCloudSyncAt: Date? {
        settingsManager.getLastSuccessfulCloudSyncDate()
    }

    let saveServerConfigurationUseCase: SaveServerConfigurationUseCaseProtocol
    let testServerConnectionUseCase: TestServerConnectionUseCaseProtocol
    let checkLiteLLMHealthUseCase: CheckLiteLLMHealthUseCaseProtocol
    private let fetchSearchToolsUseCase: FetchSearchToolsUseCaseProtocol
    let fetchMCPToolsUseCase: FetchMCPToolsUseCaseProtocol
    let settingsManager: SettingsManagerProtocol
    let skills: SkillCatalog
    let synchronizeAppDataUseCase: SynchronizeAppDataUseCaseProtocol
    let cloudSyncCoordinator: CloudSyncRuntimeCoordinating
    let manageUserProfileUseCase: ManageUserProfileUseCaseProtocol
    let cloudSyncRuntimeStore: CloudSyncRuntimeStoreProtocol
    let cloudAccountAssociation: CloudAccountAssociationProtocol
    private let resetAppUseCase: ResetAppDataUseCaseProtocol
    private let checkNotificationPermissionUseCase: NotificationStatusCheckProtocol
    let notificationPermissionUseCase: NotificationPermissionUseCaseProtocol
    let manageAppIconUseCase: ManageAppIconUseCaseProtocol
    private let loadRemoteConfigUseCase: LoadRemoteConfigUseCaseProtocol
    private let isTipJarAvailable: Bool
    var synchronizationTask: Task<Void, Never>?
    var cloudEnableTask: Task<Void, Never>?
    var cloudSyncGeneration = 0
    var mcpSettingsObservationTask: Task<Void, Never>?
    var mcpDiscoveryTask: Task<Void, Never>?
    var mcpDiscoveryGeneration = 0
    var observedMCPAuthorizationScope: String
    var serverConnectionTask: Task<Void, Never>?
    var serverHealthTask: Task<Void, Never>?
    var serverConfigurationRevision = 0

    // MARK: - Init

    init(
        skills: SkillCatalog = SkillCatalog(),
        state: State = .loading,
        logUseCase: LogUseCaseProtocol = LogUseCase(),
        saveServerConfigurationUseCase: SaveServerConfigurationUseCaseProtocol = SaveServerConfigurationUseCase(),
        testServerConnectionUseCase: TestServerConnectionUseCaseProtocol = TestServerConnectionUseCase(),
        checkLiteLLMHealthUseCase: CheckLiteLLMHealthUseCaseProtocol = CheckLiteLLMHealthUseCase(),
        fetchSearchToolsUseCase: FetchSearchToolsUseCaseProtocol = FetchSearchToolsUseCase(),
        fetchMCPToolsUseCase: FetchMCPToolsUseCaseProtocol = FetchMCPToolsUseCase(),
        settingsManager: SettingsManagerProtocol = SettingsManager(),
        synchronizeAppDataUseCase: SynchronizeAppDataUseCaseProtocol = SynchronizeAppDataUseCase(),
        cloudSyncCoordinator: CloudSyncRuntimeCoordinating = ConversationCloudObserver.shared,
        manageUserProfileUseCase: ManageUserProfileUseCaseProtocol = ManageUserProfileUseCase(),
        cloudSyncRuntimeStore: CloudSyncRuntimeStoreProtocol = CloudSyncRuntimeStore.shared,
        cloudAccountAssociation: CloudAccountAssociationProtocol = CloudAccountAssociation.shared,
        resetAppUseCase: ResetAppDataUseCaseProtocol = ResetAppDataUseCase(),
        checkNotificationPermissionUseCase: NotificationStatusCheckProtocol = CheckNotificationPermissionUseCase(),
        notificationPermissionUseCase: NotificationPermissionUseCaseProtocol = NotificationPermissionUseCase(),
        manageAppIconUseCase: ManageAppIconUseCaseProtocol = ManageAppIconUseCase(),
        loadRemoteConfigUseCase: LoadRemoteConfigUseCaseProtocol = LoadRemoteConfigUseCase(),
        manageSupporterUseCase: ManageSupporterUseCaseProtocol = ManageSupporterUseCase()
    ) {
        self.state = state
        self.logUseCase = logUseCase
        self.supporter = SupporterViewModel(logUseCase: logUseCase, manageSupporterUseCase: manageSupporterUseCase)
        self.saveServerConfigurationUseCase = saveServerConfigurationUseCase
        self.testServerConnectionUseCase = testServerConnectionUseCase
        self.checkLiteLLMHealthUseCase = checkLiteLLMHealthUseCase
        self.fetchSearchToolsUseCase = fetchSearchToolsUseCase
        self.fetchMCPToolsUseCase = fetchMCPToolsUseCase
        self.settingsManager = settingsManager
        self.skills = skills
        self.observedMCPAuthorizationScope = settingsManager.getMCPAuthorizationScope()
        self.synchronizeAppDataUseCase = synchronizeAppDataUseCase
        self.cloudSyncCoordinator = cloudSyncCoordinator
        self.manageUserProfileUseCase = manageUserProfileUseCase
        self.cloudSyncRuntimeStore = cloudSyncRuntimeStore
        self.cloudAccountAssociation = cloudAccountAssociation
        self.resetAppUseCase = resetAppUseCase
        self.checkNotificationPermissionUseCase = checkNotificationPermissionUseCase
        self.notificationPermissionUseCase = notificationPermissionUseCase
        self.manageAppIconUseCase = manageAppIconUseCase
        self.loadRemoteConfigUseCase = loadRemoteConfigUseCase
        self.isTipJarAvailable = manageSupporterUseCase.isTipJarAvailable
        observeMCPToolSettingsChanges()
    }

    isolated deinit {
        mcpSettingsObservationTask?.cancel()
        mcpDiscoveryTask?.cancel()
        serverConnectionTask?.cancel()
        serverHealthTask?.cancel()
    }
}

// MARK: - Internal

extension SettingsViewModel {
    private var initialServerURL: String {
        let savedServerURL = settingsManager.getServerBaseURL()
#if DEBUG
        if savedServerURL.isEmpty { return Constants.URLs.serverUrl }
#endif
        return savedServerURL
    }

    func loadSettings() {
        cancelServerChecks()
        let remoteSettings = loadRemoteConfigUseCase.currentSettings(isTipJarAvailable: isTipJarAvailable)
        let iconSettings = manageAppIconUseCase.load(showIconPacks: remoteSettings.showIconPacks)
        let loadedState = LoadedState(
            serverURL: initialServerURL,
            apiKey: settingsManager.getAPIKey(),
            customHeaders: settingsManager.getCustomHeaders(),
            chatIDHeaderName: settingsManager.getChatIDHeaderName(),
            isCloudSyncEnabled: settingsManager.getIsCloudSyncEnabled(),
            showTokenUsage: settingsManager.getShowTokenUsage(),
            modelConfiguration: settingsManager.getGlobalChatModelConfiguration(),
            webSearchToolName: settingsManager.getWebSearchToolName(),
            webSearchMaxResults: settingsManager.getWebSearchMaxResults(),
            availableSearchTools: settingsManager.getAvailableSearchTools(),
            isPrivacyScreenEnabled: settingsManager.getIsPrivacyScreenEnabled(),
            isTipJarEnabled: remoteSettings.isTipJarEnabled,
            isFeedbackOptionVisible: remoteSettings.isFeedbackOptionVisible,
            enabledMCPToolIds: Set(settingsManager.getEnabledMCPToolIds()),
            appTheme: settingsManager.appTheme,
            messageBubbleColor: settingsManager.messageBubbleColor,
            selectedAppIcon: iconSettings.selectedIcon,
            canChangeAppIcon: iconSettings.canChangeIcon,
            visibleAppIconCategories: iconSettings.visibleCategories
        )
        state = .loaded(loadedState)
        if loadedState.isCloudSyncEnabled {
            switch cloudAccountAssociation.state() {
            case .unassociated, .changed:
                cloudSyncRuntimeStore.publish(.failed(.init(
                    reason: .accountChanged,
                    affectedCategories: Set(CloudSyncStatus.DataCategory.allCases)
                )))
            case .unavailable, .matched:
                if cloudSyncRuntimeStore.status == .disabled {
                    cloudSyncRuntimeStore.publish(.checkingAvailability)
                }
            }
        } else if !loadedState.isCloudSyncEnabled {
            cloudSyncRuntimeStore.publish(.disabled)
        }
        let serverURL = loadedState.serverURL
        if !serverURL.isEmpty {
            refreshLiteLLMHint(serverURL: serverURL, customHeaders: loadedState.customHeaders)
        }
        refreshNotificationStatus()
        fetchMCPTools()
    }

    func toggleShowTokenUsage(_ show: Bool) {
        guard case .loaded(var loadedState) = state else { return }
        settingsManager.setShowTokenUsage(show)
        loadedState.showTokenUsage = show
        state = .loaded(loadedState)
    }

    func handlePreferenceToggleEvent(_ event: Event) {
        switch event {
        case .showTokenUsageToggled(let show):
            toggleShowTokenUsage(show)
        case .privacyScreenToggled(let enabled):
#if os(iOS)
            togglePrivacyScreen(enabled)
#else
            _ = enabled
#endif
        default:
            break
        }
    }

#if os(iOS)
    func togglePrivacyScreen(_ enabled: Bool) {
        guard case .loaded(var loadedState) = state else { return }
        settingsManager.setIsPrivacyScreenEnabled(enabled)
        loadedState.isPrivacyScreenEnabled = enabled
        state = .loaded(loadedState)
    }
#endif

    func updateWebSearchToolName(_ name: String) {
        guard case .loaded(var loadedState) = state else { return }
        settingsManager.setWebSearchToolName(name)
        loadedState.webSearchToolName = name
        state = .loaded(loadedState)
    }

    func updateWebSearchMaxResults(_ count: Int) {
        guard case .loaded(var loadedState) = state else { return }
        settingsManager.setWebSearchMaxResults(count)
        loadedState.webSearchMaxResults = count
        state = .loaded(loadedState)
    }

    func handleWebSearchEvent(_ event: Event) {
        switch event {
        case .webSearchToolNameChanged(let name):
            updateWebSearchToolName(name)
        case .webSearchMaxResultsChanged(let count):
            updateWebSearchMaxResults(count)
        case .fetchSearchToolsTapped:
            fetchSearchTools()
        default:
            break
        }
    }

    func fetchSearchTools() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.isLoadingSearchTools = true
        loadedState.searchToolsError = nil
        state = .loaded(loadedState)

        Task {
            do {
                let tools = try await fetchSearchToolsUseCase.execute()
                guard case .loaded(var currentState) = state else { return }
                settingsManager.setAvailableSearchTools(tools)
                currentState.availableSearchTools = tools
                currentState.isLoadingSearchTools = false
                // Auto-select the first tool if the current name doesn't match any returned tool
                if !tools.isEmpty,
                   !tools.contains(where: { $0.searchToolName == currentState.webSearchToolName }) {
                    let firstName = tools[0].searchToolName
                    settingsManager.setWebSearchToolName(firstName)
                    currentState.webSearchToolName = firstName
                }
                state = .loaded(currentState)
            } catch {
                guard case .loaded(var currentState) = state else { return }
                currentState.isLoadingSearchTools = false
                currentState.searchToolsError = error.localizedDescription
                state = .loaded(currentState)
                logUseCase.execute(.init(.error, "FetchSearchTools failed type=\(type(of: error))"))
            }
        }
    }

    func resetApp() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.resetErrorMessage = nil
        state = .loaded(loadedState)
        Task {
            do {
                try await resetAppUseCase.execute()
                loadSettings()
                NotificationCenter.default.post(name: .appDataDidReset, object: nil)
            } catch {
                logUseCase.execute(.init(.error, "App data reset failed"))
                guard case .loaded(var currentState) = state else { return }
                currentState.resetErrorMessage = String(
                    localized: "App data could not be completely reset. Your remaining data was not discarded."
                )
                state = .loaded(currentState)
            }
        }
    }

    func refreshNotificationStatus() {
        Task {
            let status = await checkNotificationPermissionUseCase.execute()
            guard case .loaded(var currentState) = state else { return }
            currentState.notificationPermissionStatus = status
            state = .loaded(currentState)
        }
    }

}
