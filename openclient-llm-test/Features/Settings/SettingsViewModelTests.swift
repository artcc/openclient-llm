//
//  SettingsViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import XCTest
@testable import openclient_llm

@MainActor
final class SettingsViewModelTests: XCTestCase {
    // MARK: - Properties

    var sut: SettingsViewModel!
    private var mockSaveServerConfig: MockSaveServerConfigurationUseCase!
    private var mockTestConnection: MockTestServerConnectionUseCase!
    private var mockCheckLiteLLMHealth: MockCheckLiteLLMHealthUseCase!
    var mockSettingsManager: MockSettingsManager!
    var mockUserProfileManager: MockUserProfileManager!
    private var mockResetUseCase: MockResetAppDataUseCase!
    private let resetEvents = ResetEvents()
    var mockFetchSearchTools: MockFetchSearchToolsUseCase!
    var mockSynchronizeAppData: MockSynchronizeAppDataUseCase!
    var mockEnableCloudSync: MockEnableCloudSyncUseCase!
    var cloudSyncRuntimeStore: CloudSyncRuntimeStore!
    var mockCloudAccountAssociation: MockCloudAccountAssociation!
    var mockFetchMCPTools: MockFetchMCPToolsUseCase!
    var mockRemoteConfigManager: MockRemoteConfigManager!
    var mockAppIconManager: MockAppIconManager!

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        mockSaveServerConfig = MockSaveServerConfigurationUseCase()
        mockTestConnection = MockTestServerConnectionUseCase()
        mockCheckLiteLLMHealth = MockCheckLiteLLMHealthUseCase()
        mockSettingsManager = MockSettingsManager()
        mockUserProfileManager = MockUserProfileManager()
        mockResetUseCase = MockResetAppDataUseCase()
        mockFetchSearchTools = MockFetchSearchToolsUseCase()
        mockSynchronizeAppData = MockSynchronizeAppDataUseCase()
        mockEnableCloudSync = MockEnableCloudSyncUseCase()
        cloudSyncRuntimeStore = CloudSyncRuntimeStore()
        mockCloudAccountAssociation = MockCloudAccountAssociation()
        mockFetchMCPTools = MockFetchMCPToolsUseCase()
        mockRemoteConfigManager = MockRemoteConfigManager()
        mockAppIconManager = MockAppIconManager()
        sut = makeSettingsViewModel(isTipJarAvailable: true)
    }

    func makeSettingsViewModel(
        isTipJarAvailable: Bool,
        observedStatuses: [SupporterStatus] = [],
        saveConfiguration: SaveServerConfigurationUseCaseProtocol? = nil
    ) -> SettingsViewModel {
        SettingsViewModel(
            saveServerConfigurationUseCase: saveConfiguration ?? mockSaveServerConfig,
            testServerConnectionUseCase: mockTestConnection,
            checkLiteLLMHealthUseCase: mockCheckLiteLLMHealth,
            fetchSearchToolsUseCase: mockFetchSearchTools,
            fetchMCPToolsUseCase: mockFetchMCPTools,
            preferences: .make(settings: mockSettingsManager),
            synchronizeAppDataUseCase: mockSynchronizeAppData,
            manageCloudSyncRuntimeUseCase: ManageCloudSyncRuntimeUseCase(
                coordinator: mockEnableCloudSync, store: cloudSyncRuntimeStore, account: mockCloudAccountAssociation
            ),
            manageUserProfileUseCase: ManageUserProfileUseCase(manager: mockUserProfileManager),
            resetAppUseCase: mockResetUseCase,
            resetEvents: resetEvents,
            checkNotificationPermissionUseCase: NotificationStatusStub(),
            manageAppIconUseCase: ManageAppIconUseCase(manager: mockAppIconManager),
            loadRemoteConfigUseCase: LoadRemoteConfigUseCase(manager: mockRemoteConfigManager),
            manageSupporterUseCase: MockManageSupporterUseCase(
                isTipJarAvailable: isTipJarAvailable, observedStatuses: observedStatuses
            )
        )
    }

    override func tearDown() async throws {
        sut = nil
        mockSaveServerConfig = nil
        mockTestConnection = nil
        mockCheckLiteLLMHealth = nil
        mockSettingsManager = nil
        mockUserProfileManager = nil
        mockResetUseCase = nil
        mockFetchSearchTools = nil
        mockSynchronizeAppData = nil
        mockEnableCloudSync = nil
        cloudSyncRuntimeStore = nil
        mockCloudAccountAssociation = nil
        mockFetchMCPTools = nil
        mockRemoteConfigManager = nil
        mockAppIconManager = nil

        try await super.tearDown()
    }
}

// MARK: - Tests

extension SettingsViewModelTests {
    // MARK: - Init

    func test_init_defaultState_isLoading() {
        // Then
        XCTAssertEqual(sut.state, .loading)
    }

    // MARK: - Tests — viewAppeared

    func test_send_viewAppeared_loadsSettingsFromManager() {
        // Given
        mockSettingsManager.serverBaseURL = "https://example.com"
        mockSettingsManager.apiKey = "test-key"

        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.serverURL, "https://example.com")
        XCTAssertEqual(loadedState.apiKey, "test-key")
    }

    // MARK: - Tests — serverURLChanged

    func test_send_serverURLChanged_updatesURL() {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.serverURLChanged("https://new-server.com"))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.serverURL, "https://new-server.com")
        XCTAssertEqual(loadedState.connectionStatus, .idle)
    }

    // MARK: - Tests — apiKeyChanged

    func test_send_apiKeyChanged_updatesKey() {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.apiKeyChanged("new-key"))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.apiKey, "new-key")
    }

    // MARK: - Tests — testConnectionTapped

    func test_send_testConnectionTapped_success_setsSuccessStatus() async throws {
        // Given
        sut.send(.viewAppeared)
        sut.send(.serverURLChanged("https://example.com"))
        mockTestConnection.result = .success(())

        // When
        sut.send(.testConnectionTapped)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.connectionStatus, .success)
    }

    func test_send_testConnectionTapped_failure_setsFailureStatus() async throws {
        // Given
        sut.send(.viewAppeared)
        sut.send(.serverURLChanged("https://example.com"))
        mockTestConnection.result = .failure(APIError.serverUnreachable)

        // When
        sut.send(.testConnectionTapped)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        if case .failure = loadedState.connectionStatus {
            // Expected
        } else {
            XCTFail("Expected failure status")
        }
    }

    // MARK: - Tests — saveTapped

    func test_send_saveTapped_savesConfiguration() {
        // Given
        sut.send(.viewAppeared)
        sut.send(.serverURLChanged("https://example.com"))
        sut.send(.apiKeyChanged("my-key"))

        // When
        sut.send(.saveTapped)

        // Then
        XCTAssertEqual(mockSaveServerConfig.savedServerURL, "https://example.com")
        XCTAssertEqual(mockSaveServerConfig.savedAPIKey, "my-key")
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.isSaved)
    }

    func test_send_viewAppeared_cloudSyncEnabled_setsCheckingWithoutStartingCoordinator() {
        // Given
        mockSettingsManager.isCloudSyncEnabled = true

        // When
        sut.send(.viewAppeared)

        // Then
        XCTAssertEqual(cloudSyncRuntimeStore.status, .checkingAvailability)
        XCTAssertEqual(mockEnableCloudSync.startCallCount, 0)
        XCTAssertEqual(mockSynchronizeAppData.executeCallCount, 0)
    }

    func test_send_viewAppeared_cloudSyncDisabled_keepsRuntimeDisabled() {
        // Given
        mockSettingsManager.isCloudSyncEnabled = false

        // When
        sut.send(.viewAppeared)

        // Then
        XCTAssertEqual(cloudSyncRuntimeStore.status, .disabled)
        XCTAssertEqual(mockEnableCloudSync.startCallCount, 0)
    }

}

// MARK: - Cloud Conflict Tests

extension SettingsViewModelTests {
    func test_send_cloudSyncToggled_true_showsConflictAlert_whenBothHaveData() async {
        // Given
        mockEnableCloudSync.result = .success(.profileConflict)
        mockUserProfileManager.localProfile = UserProfile(name: "Local", profileDescription: "", extraInfo: "")
        mockUserProfileManager.cloudProfile = UserProfile(name: "Cloud", profileDescription: "", extraInfo: "")
        sut.send(.viewAppeared)

        // When
        sut.send(.cloudSyncToggled(true))
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.showCloudSyncConflictAlert
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.showCloudSyncConflictAlert)
        XCTAssertTrue(loadedState.isCloudSyncEnabled)
    }

    func test_send_cloudSyncToggled_true_enablesDirectly_whenNoConflict() async {
        // Given
        mockUserProfileManager.localProfile = UserProfile(name: "Local", profileDescription: "", extraInfo: "")
        mockUserProfileManager.cloudProfile = nil
        sut.send(.viewAppeared)

        // When
        sut.send(.cloudSyncToggled(true))
        await waitUntil { self.mockEnableCloudSync.startCallCount == 1 }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.showCloudSyncConflictAlert)
        XCTAssertTrue(loadedState.isCloudSyncEnabled)
        XCTAssertTrue(mockSettingsManager.isCloudSyncEnabled)
    }

    func test_send_cloudSyncToggled_true_pushesLocalToCloud_whenCloudEmpty() async {
        // Given
        mockUserProfileManager.localProfile = UserProfile(name: "Local", profileDescription: "", extraInfo: "")
        mockUserProfileManager.cloudProfile = nil
        sut.send(.viewAppeared)

        // When
        sut.send(.cloudSyncToggled(true))
        await waitUntil { self.mockEnableCloudSync.startCallCount == 1 }

        // Then
        XCTAssertNil(mockUserProfileManager.resolvedKeepLocal)
    }

    func test_send_cloudSyncConflictResolved_keepLocal_enablesSyncAndResolvesConflict() async {
        // Given
        mockEnableCloudSync.result = .success(.profileConflict)
        mockUserProfileManager.localProfile = UserProfile(name: "Local", profileDescription: "", extraInfo: "")
        mockUserProfileManager.cloudProfile = UserProfile(name: "Cloud", profileDescription: "", extraInfo: "")
        sut.send(.viewAppeared)
        sut.send(.cloudSyncToggled(true))
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.showCloudSyncConflictAlert
        }

        // When
        sut.send(.cloudSyncConflictResolved(keepLocal: true))
        await waitUntil { self.mockUserProfileManager.resolvedKeepLocal == true }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.isCloudSyncEnabled)
        XCTAssertFalse(loadedState.showCloudSyncConflictAlert)
        XCTAssertTrue(mockSettingsManager.isCloudSyncEnabled)
        XCTAssertEqual(mockUserProfileManager.resolvedKeepLocal, true)
    }

    func test_send_cloudSyncConflictResolved_keepCloud_enablesSyncAndResolvesConflict() async {
        // Given
        mockEnableCloudSync.result = .success(.profileConflict)
        mockUserProfileManager.localProfile = UserProfile(name: "Local", profileDescription: "", extraInfo: "")
        mockUserProfileManager.cloudProfile = UserProfile(name: "Cloud", profileDescription: "", extraInfo: "")
        sut.send(.viewAppeared)
        sut.send(.cloudSyncToggled(true))
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.showCloudSyncConflictAlert
        }

        // When
        sut.send(.cloudSyncConflictResolved(keepLocal: false))
        await waitUntil { self.mockUserProfileManager.resolvedKeepLocal == false }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.isCloudSyncEnabled)
        XCTAssertFalse(loadedState.showCloudSyncConflictAlert)
        XCTAssertEqual(mockUserProfileManager.resolvedKeepLocal, false)
    }

    func test_send_cloudSyncConflictCancelled_dismissesAlertAndRetainsIntent() async {
        // Given
        mockEnableCloudSync.result = .success(.profileConflict)
        mockUserProfileManager.localProfile = UserProfile(name: "Local", profileDescription: "", extraInfo: "")
        mockUserProfileManager.cloudProfile = UserProfile(name: "Cloud", profileDescription: "", extraInfo: "")
        sut.send(.viewAppeared)
        sut.send(.cloudSyncToggled(true))
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.showCloudSyncConflictAlert
        }

        // When
        sut.send(.cloudSyncConflictCancelled)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.showCloudSyncConflictAlert)
        XCTAssertTrue(loadedState.isCloudSyncEnabled)
    }

    // MARK: - Tests — resetConfirmed

    func test_send_resetConfirmed_executesReset() async {
        // Given
        mockSettingsManager.hasEnoughConversationsForMemoryTip = true
        sut.send(.viewAppeared)

        // When
        sut.send(.resetConfirmed)
        await waitUntil { self.mockResetUseCase.executeCalled }

        // Then
        XCTAssertTrue(mockResetUseCase.executeCalled)
        XCTAssertFalse(sut.canShowMemoryTip)
    }

    func test_send_resetConfirmed_reloadsOnceBeforeClearingOtherWindowDrafts() async {
        // Given
        let other = makeSettingsViewModel(isTipJarAvailable: true)
        let unopened = makeSettingsViewModel(isTipJarAvailable: true)
        mockSettingsManager.serverBaseURL = "https://previous.example"
        mockSettingsManager.apiKey = "previous"
        mockSettingsManager.customHeaders = [.init(name: "X-Test", value: "previous")]
        mockSettingsManager.chatIDHeaderName = "X-Chat"
        mockSettingsManager.hasEnoughConversationsForMemoryTip = true
        mockSettingsManager.isCloudSyncEnabled = true
        sut.send(.viewAppeared)
        other.send(.viewAppeared)
        other.send(.apiKeyChanged("unsaved"))
        other.send(.advancedServerSettingsOpened)

        // When
        mockSettingsManager.serverBaseURL = "https://reset.example"
        mockSettingsManager.apiKey = ""
        mockSettingsManager.customHeaders = []
        mockSettingsManager.chatIDHeaderName = nil
        mockSettingsManager.isCloudSyncEnabled = false
        let published = expectation(description: "Reset published after the sender reloaded")
        resetEvents.onPublish = { [weak sut] in
            guard case .loaded(let state) = sut?.state else { return XCTFail("Expected reloaded settings") }
            XCTAssertEqual(state.serverURL, "https://reset.example")
            sut?.send(.apiKeyChanged("new draft"))
            published.fulfill()
        }
        sut.send(.resetConfirmed)
        await fulfillment(of: [published], timeout: 2)

        // Then
        guard case .loaded(let sender) = sut.state, case .loaded(let receiver) = other.state else {
            return XCTFail("Expected both open windows to be loaded")
        }
        XCTAssertEqual(resetEvents.publications, 1)
        XCTAssertEqual(sender.apiKey, "new draft")
        XCTAssertEqual(unopened.state, .loading)
        XCTAssertFalse(other.canShowMemoryTip)
        XCTAssertFalse(receiver.isCloudSyncEnabled)
        XCTAssertNil(receiver.customHeaderDraft)
        XCTAssertNil(receiver.chatIDHeaderNameDraft)
        other.send(.saveTapped)
        XCTAssertEqual(mockSaveServerConfig.savedServerURL, "https://reset.example")
        XCTAssertEqual(mockSaveServerConfig.savedAPIKey, "")
        XCTAssertEqual(mockSaveServerConfig.savedCustomHeaders, [])
        XCTAssertNil(mockSaveServerConfig.savedChatIDHeaderName)
    }

    func test_send_resetConfirmed_failure_retainsVisibleError() async {
        // Given
        mockResetUseCase.executeError = NSError(domain: "SettingsViewModelTests", code: 1)
        sut.send(.viewAppeared)

        // When
        sut.send(.resetConfirmed)
        await waitUntil {
            guard case .loaded(let loadedState) = self.sut.state else { return false }
            return loadedState.resetErrorMessage != nil
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertNotNil(loadedState.resetErrorMessage)
        XCTAssertEqual(resetEvents.publications, 0)
    }

}

@MainActor
private final class ResetEvents: PublishAppDataResetUseCaseProtocol {
    private let events = AppDataResetEventsUseCase(center: NotificationCenter())
    var resetSources: AnyPublisher<UUID?, Never> { events.resetSources }
    var publications = 0
    var onPublish: (() -> Void)?

    func publish(from source: UUID?) {
        publications += 1
        onPublish?()
        events.publish(from: source)
    }
}

private struct NotificationStatusStub: NotificationStatusCheckProtocol {
    func execute() async -> NotificationPermissionStatus { .notDetermined }
}
