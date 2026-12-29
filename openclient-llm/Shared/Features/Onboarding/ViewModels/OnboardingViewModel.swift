//
//  OnboardingViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class OnboardingViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case getStartedTapped
        case backTapped
        case skipTapped
        case serverURLChanged(String)
        case apiKeyChanged(String)
        case testConnectionTapped
        case nextTapped
        case startChattingTapped
    }

    enum State: Equatable {
        case loading
        case loaded(LoadedState)
    }

    struct LoadedState: Equatable {
        var currentStep: OnboardingStep = .welcome
#if DEBUG
        var serverURL: String = ""
        var apiKey: String = ""
#else
        var serverURL: String = ""
        var apiKey: String = ""
#endif
        var connectionStatus: ConnectionStatus = .idle
        var showLiteLLMHint: Bool = false
        var persistenceFailureCount: Int = 0
    }

    enum ConnectionStatus: Equatable {
        case idle
        case testing
        case success
        case failure(String)
    }

    private(set) var state: State
    @ObservationIgnored private(set) var connectionTask: Task<Void, Never>?
    @ObservationIgnored private(set) var healthTask: Task<Void, Never>?

    var onComplete: (() -> Void)?

    private let completeOnboardingUseCase: CompleteOnboardingUseCaseProtocol
    private let saveServerConfigurationUseCase: SaveServerConfigurationUseCaseProtocol
    private let testServerConnectionUseCase: TestServerConnectionUseCaseProtocol
    private let checkLiteLLMHealthUseCase: CheckLiteLLMHealthUseCaseProtocol
    private let requestNotificationPermissionUseCase: NotificationPermissionUseCaseProtocol

    // MARK: - Init

    init(
        state: State = .loading,
        completeOnboardingUseCase: CompleteOnboardingUseCaseProtocol = CompleteOnboardingUseCase(),
        saveServerConfigurationUseCase: SaveServerConfigurationUseCaseProtocol = SaveServerConfigurationUseCase(),
        testServerConnectionUseCase: TestServerConnectionUseCaseProtocol = TestServerConnectionUseCase(),
        checkLiteLLMHealthUseCase: CheckLiteLLMHealthUseCaseProtocol = CheckLiteLLMHealthUseCase(),
        requestNotificationPermissionUseCase: NotificationPermissionUseCaseProtocol = NotificationPermissionUseCase()
    ) {
        self.state = state
        self.completeOnboardingUseCase = completeOnboardingUseCase
        self.saveServerConfigurationUseCase = saveServerConfigurationUseCase
        self.testServerConnectionUseCase = testServerConnectionUseCase
        self.checkLiteLLMHealthUseCase = checkLiteLLMHealthUseCase
        self.requestNotificationPermissionUseCase = requestNotificationPermissionUseCase
    }

    isolated deinit {
        cancelServerChecks()
    }

    // MARK: - Input functions

    func send(_ event: Event) {
        switch event {
        case .viewAppeared:
            cancelServerChecks()
            state = .loaded(LoadedState())
        case .getStartedTapped:
            updateStep(.serverConfiguration)
        case .backTapped:
            handleBack()
        case .skipTapped:
            finishOnboarding()
        case .serverURLChanged(let url):
            updateServerDraft(\.serverURL, to: url)
        case .apiKeyChanged(let key):
            updateServerDraft(\.apiKey, to: key)
        case .testConnectionTapped:
            testConnection()
        case .nextTapped:
            checkLiteLLMHealth()
            updateStep(.allSet)
        case .startChattingTapped:
            handleComplete()
        }
    }
}

// MARK: - Private

private extension OnboardingViewModel {
    func updateStep(_ step: OnboardingStep) {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.currentStep = step
        state = .loaded(loadedState)
    }

    func handleBack() {
        guard case .loaded(var loadedState) = state else { return }
        switch loadedState.currentStep {
        case .welcome:
            break
        case .serverConfiguration:
            loadedState.currentStep = .welcome
            state = .loaded(loadedState)
        case .allSet:
            loadedState.currentStep = .serverConfiguration
            state = .loaded(loadedState)
        }
    }

    func finishOnboarding() {
        cancelServerChecks()
        completeOnboardingUseCase.execute()
        Task { await requestNotificationPermissionUseCase.execute() }
        onComplete?()
    }

    func updateServerDraft(_ field: WritableKeyPath<LoadedState, String>, to value: String) {
        guard case .loaded(var loadedState) = state else { return }
        cancelServerChecks()
        loadedState[keyPath: field] = value
        loadedState.connectionStatus = .idle
        loadedState.showLiteLLMHint = false
        state = .loaded(loadedState)
    }

    func cancelServerChecks() {
        connectionTask?.cancel()
        connectionTask = nil
        healthTask?.cancel()
        healthTask = nil
    }

    func testConnection() {
        guard case .loaded(var loadedState) = state else { return }
        cancelServerChecks()
        let serverURL = loadedState.serverURL
        let apiKey = loadedState.apiKey
        loadedState.connectionStatus = .testing
        state = .loaded(loadedState)

        connectionTask = Task { [weak self, testServerConnectionUseCase] in
            guard !Task.isCancelled else { return }
            let status: ConnectionStatus
            do {
                try await testServerConnectionUseCase.execute(serverURL: serverURL, apiKey: apiKey)
                status = .success
            } catch {
                status = .failure(error.localizedDescription)
            }
            guard !Task.isCancelled, let self, case .loaded(var currentState) = state else { return }
            connectionTask = nil
            currentState.connectionStatus = status
            state = .loaded(currentState)
            checkLiteLLMHealth()
        }
    }

    func checkLiteLLMHealth() {
        guard case .loaded(let loadedState) = state, !loadedState.serverURL.isEmpty else { return }
        healthTask?.cancel()
        let serverURL = loadedState.serverURL
        healthTask = Task { [weak self, checkLiteLLMHealthUseCase] in
            guard !Task.isCancelled else { return }
            let isLiteLLM = await checkLiteLLMHealthUseCase.execute(serverURL: serverURL)
            guard !Task.isCancelled, let self, case .loaded(var currentState) = state else { return }
            healthTask = nil
            currentState.showLiteLLMHint = !isLiteLLM
            state = .loaded(currentState)
        }
    }

    func handleComplete() {
        guard case .loaded(var loadedState) = state else { return }
        guard saveServerConfigurationUseCase.execute(
            serverURL: loadedState.serverURL,
            apiKey: loadedState.apiKey
        ) else {
            loadedState.persistenceFailureCount += 1
            loadedState.connectionStatus = .failure(
                String(localized: "The server configuration could not be saved.")
            )
            state = .loaded(loadedState)
            return
        }
        finishOnboarding()
    }
}
