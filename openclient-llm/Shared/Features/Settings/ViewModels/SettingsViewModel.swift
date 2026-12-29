//
//  SettingsViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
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
        case mcpToolsToggled(toolIds: [String], enabled: Bool, catalog: MCPToolEditCatalog)
        case mcpToolsPermissionChanged(toolIds: [String], permission: MCPToolPermission, catalog: MCPToolEditCatalog)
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
    var canShowMemoryTip = false
    var storedTheme: AppTheme { preferences.appearance.theme }
    var storedBubbleColor: MessageBubbleColor { preferences.appearance.bubbleColor }
    var storedModelConfiguration: ChatModelConfiguration { preferences.model.configuration }
    let supporter: SupporterViewModel
    private let logUseCase: LogUseCaseProtocol

    var cloudSyncStatus: CloudSyncStatus {
        cloudSyncRuntimeStore.status
    }

    var lastSuccessfulCloudSyncAt: Date? {
        preferences.cloud.lastSuccessfulSync
    }

    let saveServerConfigurationUseCase: SaveServerConfigurationUseCaseProtocol
    let testServerConnectionUseCase: TestServerConnectionUseCaseProtocol
    let checkLiteLLMHealthUseCase: CheckLiteLLMHealthUseCaseProtocol
    private let fetchSearchToolsUseCase: FetchSearchToolsUseCaseProtocol
    let fetchMCPToolsUseCase: FetchMCPToolsUseCaseProtocol
    let preferences: SettingsPreferenceUseCases
    let skills: SkillCatalog
    let synchronizeAppDataUseCase: SynchronizeAppDataUseCaseProtocol
    let cloudSyncCoordinator: CloudSyncRuntimeCoordinating
    let manageUserProfileUseCase: ManageUserProfileUseCaseProtocol
    let cloudSyncRuntimeStore: CloudSyncRuntimeStoreProtocol
    let cloudAccountAssociation: CloudAccountAssociationProtocol
    private let resetAppUseCase: ResetAppDataUseCaseProtocol
    private let resetEvents: PublishAppDataResetUseCaseProtocol
    private let resetSource = UUID()
    @ObservationIgnored private var resetObservation: AnyCancellable?
    @ObservationIgnored private var cloudIntentObservation: AnyCancellable?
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
    private(set) var searchToolsTask: Task<Void, Never>?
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
        preferences: SettingsPreferenceUseCases = .make(),
        synchronizeAppDataUseCase: SynchronizeAppDataUseCaseProtocol = SynchronizeAppDataUseCase(),
        cloudSyncCoordinator: CloudSyncRuntimeCoordinating = ConversationCloudObserver.shared,
        manageUserProfileUseCase: ManageUserProfileUseCaseProtocol = ManageUserProfileUseCase(),
        cloudSyncRuntimeStore: CloudSyncRuntimeStoreProtocol = CloudSyncRuntimeStore.shared,
        cloudAccountAssociation: CloudAccountAssociationProtocol = CloudAccountAssociation.shared,
        resetAppUseCase: ResetAppDataUseCaseProtocol = ResetAppDataUseCase(),
        resetEvents: PublishAppDataResetUseCaseProtocol = AppDataResetEventsUseCase(),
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
        self.preferences = preferences
        self.skills = skills
        self.observedMCPAuthorizationScope = preferences.discovery.scope
        self.synchronizeAppDataUseCase = synchronizeAppDataUseCase
        self.cloudSyncCoordinator = cloudSyncCoordinator
        self.manageUserProfileUseCase = manageUserProfileUseCase
        self.cloudSyncRuntimeStore = cloudSyncRuntimeStore
        self.cloudAccountAssociation = cloudAccountAssociation
        self.resetAppUseCase = resetAppUseCase
        self.resetEvents = resetEvents
        self.checkNotificationPermissionUseCase = checkNotificationPermissionUseCase
        self.notificationPermissionUseCase = notificationPermissionUseCase
        self.manageAppIconUseCase = manageAppIconUseCase
        self.loadRemoteConfigUseCase = loadRemoteConfigUseCase
        self.isTipJarAvailable = manageSupporterUseCase.isTipJarAvailable
        resetObservation = resetEvents.resetSources.sink { [weak self] source in
            guard let self, source != resetSource, case .loaded = self.state else { return }
            reloadAfterReset(fromAnotherWindow: true)
        }
        cloudIntentObservation = preferences.cloud.observeIntentChanges { [weak self] in
            self?.refreshCloudIntent()
        }
        observeMCPToolSettingsChanges()
    }

    isolated deinit {
        mcpSettingsObservationTask?.cancel()
        mcpDiscoveryTask?.cancel()
        searchToolsTask?.cancel()
        serverConnectionTask?.cancel()
        serverHealthTask?.cancel()
    }
}

// MARK: - Internal

extension SettingsViewModel {
    private func readSettings() -> LoadedState {
        let remoteSettings = loadRemoteConfigUseCase.currentSettings(isTipJarAvailable: isTipJarAvailable)
        let iconSettings = manageAppIconUseCase.load(showIconPacks: remoteSettings.showIconPacks)
        let server = preferences.server.load()
        return LoadedState(
            serverURL: server.serverURL,
            apiKey: server.apiKey,
            customHeaders: server.customHeaders,
            chatIDHeaderName: server.chatIDHeaderName,
            isCloudSyncEnabled: preferences.cloud.isEnabled,
            showTokenUsage: preferences.display.showTokenUsage,
            modelConfiguration: storedModelConfiguration,
            webSearchToolName: preferences.search.name,
            webSearchMaxResults: preferences.search.maxResults,
            availableSearchTools: preferences.search.tools,
            isPrivacyScreenEnabled: preferences.display.isPrivacyScreenEnabled,
            isTipJarEnabled: remoteSettings.isTipJarEnabled,
            isFeedbackOptionVisible: remoteSettings.isFeedbackOptionVisible,
            enabledMCPToolIds: preferences.discovery.savedIDs,
            appTheme: storedTheme,
            messageBubbleColor: storedBubbleColor,
            selectedAppIcon: iconSettings.selectedIcon,
            canChangeAppIcon: iconSettings.canChangeIcon,
            visibleAppIconCategories: iconSettings.visibleCategories
        )
    }

    func loadSettings() {
        cancelServerChecks()
        cancelSearchDiscovery()
        let loadedState = readSettings()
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
        preferences.display.setShowTokenUsage(show)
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
        preferences.display.setPrivacyScreenEnabled(enabled)
        loadedState.isPrivacyScreenEnabled = enabled
        state = .loaded(loadedState)
    }
#endif

    func updateWebSearchToolName(_ name: String) {
        guard case .loaded(var loadedState) = state,
              preferences.search.tools.contains(where: { $0.searchToolName == name }) else { return }
        preferences.search.select(name)
        loadedState.webSearchToolName = name
        state = .loaded(loadedState)
    }

    func updateWebSearchMaxResults(_ count: Int) {
        guard case .loaded(var loadedState) = state else { return }
        preferences.search.setMaxResults(count)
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
        cancelSearchDiscovery()
        let scope = preferences.discovery.scope
        guard !scope.isEmpty else {
            loadedState.isLoadingSearchTools = false
            loadedState.searchToolsError = String(localized: "Loading search tools requires access to secure storage.")
            state = .loaded(loadedState)
            return
        }
        loadedState.isLoadingSearchTools = true
        loadedState.searchToolsError = nil
        state = .loaded(loadedState)

        searchToolsTask = Task { [weak self, fetchSearchToolsUseCase] in
            guard !Task.isCancelled else { return }
            let result: Result<[SearchToolItem], Error>
            do {
                guard self?.preferences.discovery.scope == scope else { throw CancellationError() }
                result = .success(try await fetchSearchToolsUseCase.execute())
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled else { return }
            self?.finishSearchDiscovery(result, scope: scope)
        }
    }

    private func finishSearchDiscovery(_ result: Result<[SearchToolItem], Error>, scope: String) {
        searchToolsTask = nil
        guard case .loaded(var current) = state else { return }
        current.isLoadingSearchTools = false
        defer { state = .loaded(current) }
        guard preferences.discovery.scope == scope else { return }
        switch result {
        case .success(let tools):
            current.webSearchToolName = preferences.search.save(tools, current: preferences.search.name)
            current.availableSearchTools = tools
        case .failure(let error):
            guard !(error is CancellationError) else { return }
            current.searchToolsError = error.localizedDescription
            logUseCase.execute(.init(.error, "FetchSearchTools failed type=\(type(of: error))"))
        }
    }

    func cancelSearchDiscovery() {
        searchToolsTask?.cancel()
        searchToolsTask = nil
    }

    func reloadSearchCatalog(in current: inout LoadedState) {
        cancelSearchDiscovery()
        current.availableSearchTools = preferences.search.tools
        current.webSearchToolName = preferences.search.name
        current.isLoadingSearchTools = false
        current.searchToolsError = nil
    }

    private func reloadAfterReset(fromAnotherWindow: Bool) {
        invalidateCloudOperations()
        canShowMemoryTip = false
        guard fromAnotherWindow else {
            loadSettings()
            return
        }
        cancelServerChecks()
        cancelSearchDiscovery()
        mcpDiscoveryTask?.cancel()
        mcpDiscoveryTask = nil
        mcpDiscoveryGeneration += 1
        observedMCPAuthorizationScope = preferences.discovery.scope
        // The publishing window already refreshed shared state. Don't restart discovery in every window.
        var settings = readSettings()
        if case .loaded(let previous) = state {
            settings.notificationPermissionStatus = previous.notificationPermissionStatus
        }
        state = .loaded(settings)
    }

    func resetApp() {
        guard case .loaded(var loadedState) = state else { return }
        cancelSearchDiscovery()
        loadedState.isLoadingSearchTools = false
        loadedState.resetErrorMessage = nil
        state = .loaded(loadedState)
        Task {
            do {
                try await resetAppUseCase.execute()
                reloadAfterReset(fromAnotherWindow: false)
                resetEvents.publish(from: resetSource)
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
