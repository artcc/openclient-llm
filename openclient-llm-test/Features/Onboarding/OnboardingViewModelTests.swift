//
//  OnboardingViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class OnboardingViewModelTests: XCTestCase {
    // MARK: - Properties

    private var sut: OnboardingViewModel!
    private var mockCompleteOnboarding: MockCompleteOnboardingUseCase!
    private var mockSaveServerConfig: MockSaveServerConfigurationUseCase!
    private var mockTestConnection: MockTestServerConnectionUseCase!
    private var mockCheckLiteLLMHealth: MockCheckLiteLLMHealthUseCase!
    private let notifications = MockLocalNotificationManager()

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        mockCompleteOnboarding = MockCompleteOnboardingUseCase()
        mockSaveServerConfig = MockSaveServerConfigurationUseCase()
        mockTestConnection = MockTestServerConnectionUseCase()
        mockCheckLiteLLMHealth = MockCheckLiteLLMHealthUseCase()
        sut = OnboardingViewModel(
            completeOnboardingUseCase: mockCompleteOnboarding,
            saveServerConfigurationUseCase: mockSaveServerConfig,
            testServerConnectionUseCase: mockTestConnection,
            checkLiteLLMHealthUseCase: mockCheckLiteLLMHealth,
            requestNotificationPermissionUseCase: NotificationPermissionUseCase(localNotificationManager: notifications)
        )
    }

    override func tearDown() async throws {
        sut = nil
        mockCompleteOnboarding = nil
        mockSaveServerConfig = nil
        mockTestConnection = nil
        mockCheckLiteLLMHealth = nil

        try await super.tearDown()
    }

    // MARK: - Tests — Init

    func test_init_defaultState_isLoading() {
        // Then
        XCTAssertEqual(sut.state, .loading)
    }

    // MARK: - Tests — viewAppeared

    func test_send_viewAppeared_setsLoadedState() {
        // When
        sut.send(.viewAppeared)

        // Then
        XCTAssertEqual(sut.state, .loaded(.init()))
    }

    func test_send_viewAppeared_currentStep_isWelcome() {
        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.currentStep, .welcome)
    }

    // MARK: - Tests — getStartedTapped

    func test_send_getStartedTapped_movesToServerConfiguration() {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.getStartedTapped)

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.currentStep, .serverConfiguration)
    }

    // MARK: - Tests — backTapped

    func test_send_backTapped_fromWelcome_staysOnWelcome() {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.backTapped)

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.currentStep, .welcome)
    }

    func test_send_backTapped_fromServerConfiguration_movesToWelcome() {
        // Given
        sut.send(.viewAppeared)
        sut.send(.getStartedTapped)

        // When
        sut.send(.backTapped)

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.currentStep, .welcome)
    }

    func test_send_backTapped_fromAllSet_movesToServerConfiguration() {
        // Given
        sut.send(.viewAppeared)
        sut.send(.getStartedTapped)
        sut.send(.nextTapped)

        // When
        sut.send(.backTapped)

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.currentStep, .serverConfiguration)
    }

    // MARK: - Tests — skipTapped

    func test_send_skipTapped_completesOnboardingAndRequestsNotifications() async {
        // Given
        let requested = expectation(description: "Notification authorization requested")
        notifications.onRequestAuthorization = { requested.fulfill() }
        sut.send(.viewAppeared)
        var onCompleteCalled = false
        sut.onComplete = { onCompleteCalled = true }

        // When
        sut.send(.skipTapped)

        // Then
        XCTAssertTrue(mockCompleteOnboarding.executeCalled)
        XCTAssertTrue(onCompleteCalled)
        await fulfillment(of: [requested], timeout: 1)
    }

    func test_send_skipTapped_doesNotSaveServerConfiguration() {
        // Given
        sut.send(.viewAppeared)
        sut.onComplete = {}

        // When
        sut.send(.skipTapped)

        // Then
        XCTAssertNil(mockSaveServerConfig.savedServerURL)
        XCTAssertNil(mockSaveServerConfig.savedAPIKey)
    }

    // MARK: - Tests — serverURLChanged

    func test_send_serverURLChanged_updatesState() {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.serverURLChanged("https://example.com"))

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.serverURL, "https://example.com")
    }

    func test_send_serverURLChanged_resetsConnectionStatus() {
        // Given
        sut = OnboardingViewModel(
            state: .loaded(.init(connectionStatus: .success)),
            completeOnboardingUseCase: mockCompleteOnboarding,
            saveServerConfigurationUseCase: mockSaveServerConfig,
            testServerConnectionUseCase: mockTestConnection
        )

        // When
        sut.send(.serverURLChanged("https://new-url.com"))

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.connectionStatus, .idle)
    }

    // MARK: - Tests — apiKeyChanged

    func test_send_apiKeyChanged_updatesState() {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.apiKeyChanged("test-key"))

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.apiKey, "test-key")
    }

    func test_send_apiKeyChanged_resetsConnectionStatus() {
        // Given
        sut = OnboardingViewModel(
            state: .loaded(.init(connectionStatus: .success)),
            completeOnboardingUseCase: mockCompleteOnboarding,
            saveServerConfigurationUseCase: mockSaveServerConfig,
            testServerConnectionUseCase: mockTestConnection
        )

        // When
        sut.send(.apiKeyChanged("new-key"))

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.connectionStatus, .idle)
    }

    // MARK: - Tests — testConnectionTapped

    func test_send_testConnectionTapped_setsTestingStatus() {
        // Given
        sut.send(.viewAppeared)
        sut.send(.serverURLChanged("https://example.com"))

        // When
        sut.send(.testConnectionTapped)

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.connectionStatus, .testing)
    }

    func test_send_testConnectionTapped_success_setsSuccessStatus() async throws {
        // Given
        sut.send(.viewAppeared)
        sut.send(.serverURLChanged("https://example.com"))
        mockTestConnection.result = .success(())

        // When
        sut.send(.testConnectionTapped)
        await sut.connectionTask?.value

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.connectionStatus, .success)
    }

    func test_send_testConnectionTapped_failure_setsFailureStatus() async throws {
        // Given
        sut.send(.viewAppeared)
        sut.send(.serverURLChanged("https://example.com"))
        mockTestConnection.result = .failure(OnboardingRepositoryError.serverUnreachable)

        // When
        sut.send(.testConnectionTapped)
        await sut.connectionTask?.value

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        if case .failure = loaded.connectionStatus {
            // Expected failure status
        } else {
            XCTFail("Expected failure connection status")
        }
    }

    // MARK: - Tests — nextTapped

    func test_send_nextTapped_movesToAllSet() {
        // Given
        sut.send(.viewAppeared)
        sut.send(.getStartedTapped)

        // When
        sut.send(.nextTapped)

        // Then
        guard case .loaded(let loaded) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loaded.currentStep, .allSet)
    }

    // MARK: - Tests — startChattingTapped

    func test_send_startChattingTapped_savesServerConfiguration() {
        // Given
        sut.send(.viewAppeared)
        sut.send(.serverURLChanged("https://example.com"))
        sut.send(.apiKeyChanged("test-key"))
        sut.onComplete = {}

        // When
        sut.send(.startChattingTapped)

        // Then
        XCTAssertEqual(mockSaveServerConfig.savedServerURL, "https://example.com")
        XCTAssertEqual(mockSaveServerConfig.savedAPIKey, "test-key")
    }

    func test_send_startChattingTapped_completesOnboarding() {
        // Given
        sut.send(.viewAppeared)
        var onCompleteCalled = false
        sut.onComplete = { onCompleteCalled = true }

        // When
        sut.send(.startChattingTapped)

        // Then
        XCTAssertTrue(mockCompleteOnboarding.executeCalled)
        XCTAssertTrue(onCompleteCalled)
    }
}

// MARK: - Server checks

extension OnboardingViewModelTests {
    func test_send_urlEditedDuringConnection_ignoresLateSuccess() async throws {
        // Given
        let check = PendingServerCheck(started: expectation(description: "Testing connection"))
        sut = makeServerSetup(connection: check, health: mockCheckLiteLLMHealth)
        sut.send(.testConnectionTapped)
        let task = try XCTUnwrap(sut.connectionTask)
        await fulfillment(of: [check.started], timeout: 2)

        // When
        sut.send(.serverURLChanged("https://new.example"))
        await check.gate.open()
        await task.value

        // Then
        XCTAssertTrue(task.isCancelled)
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertEqual(state.serverURL, "https://new.example")
        XCTAssertEqual(state.connectionStatus, .idle)
    }

    func test_send_keyEditedAndRestoredDuringConnection_ignoresLateFailure() async throws {
        // Given
        let check = PendingServerCheck(started: expectation(description: "Testing connection"), fails: true)
        sut = makeServerSetup(connection: check, health: mockCheckLiteLLMHealth)
        sut.send(.testConnectionTapped)
        let task = try XCTUnwrap(sut.connectionTask)
        await fulfillment(of: [check.started], timeout: 2)

        // When
        sut.send(.apiKeyChanged("replacement"))
        sut.send(.apiKeyChanged(""))
        await check.gate.open()
        await task.value

        // Then
        XCTAssertTrue(task.isCancelled)
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertEqual(state.connectionStatus, .idle)
    }

    func test_send_urlEditedDuringHealthCheck_ignoresLateHint() async throws {
        // Given
        let check = PendingServerCheck(started: expectation(description: "Checking LiteLLM"))
        sut = makeServerSetup(connection: mockTestConnection, health: check)
        sut.send(.testConnectionTapped)
        await sut.connectionTask?.value
        let task = try XCTUnwrap(sut.healthTask)
        await fulfillment(of: [check.started], timeout: 2)

        // When
        sut.send(.serverURLChanged("https://new.example"))
        await check.gate.open()
        await task.value

        // Then
        XCTAssertTrue(task.isCancelled)
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertFalse(state.showLiteLLMHint)
    }

    func test_send_urlEditedAfterHealthCheck_clearsVisibleHint() async {
        // Given
        mockCheckLiteLLMHealth.result = false
        sut = makeServerSetup(connection: mockTestConnection, health: mockCheckLiteLLMHealth)
        sut.send(.testConnectionTapped)
        await sut.connectionTask?.value
        await sut.healthTask?.value
        guard case .loaded(let before) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertTrue(before.showLiteLLMHint)

        // When
        sut.send(.serverURLChanged("https://new.example"))

        // Then
        guard case .loaded(let after) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertFalse(after.showLiteLLMHint)
    }

    private func makeServerSetup(
        connection: TestServerConnectionUseCaseProtocol, health: CheckLiteLLMHealthUseCaseProtocol
    ) -> OnboardingViewModel {
        OnboardingViewModel(
            state: .loaded(.init(currentStep: .serverConfiguration, serverURL: "https://old.example")),
            completeOnboardingUseCase: mockCompleteOnboarding,
            saveServerConfigurationUseCase: mockSaveServerConfig,
            testServerConnectionUseCase: connection,
            checkLiteLLMHealthUseCase: health,
            requestNotificationPermissionUseCase: NotificationPermissionUseCase(localNotificationManager: notifications)
        )
    }
}

private struct PendingServerCheck: TestServerConnectionUseCaseProtocol, CheckLiteLLMHealthUseCaseProtocol {
    let started: XCTestExpectation
    let gate = TestAsyncGate()
    var fails = false

    func execute(serverURL: String, apiKey: String, customHeaders: [ServerHTTPHeader]) async throws {
        started.fulfill()
        await gate.wait()
        if fails { throw OnboardingRepositoryError.serverUnreachable }
    }

    func execute(serverURL: String, customHeaders: [ServerHTTPHeader]) async -> Bool {
        started.fulfill()
        await gate.wait()
        return false
    }
}
