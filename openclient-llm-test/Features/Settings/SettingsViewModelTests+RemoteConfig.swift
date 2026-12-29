//
//  SettingsViewModelTests+RemoteConfig.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 18/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

// MARK: - Remote Config Tests

@MainActor
extension SettingsViewModelTests {
    func test_send_viewAppeared_readsLatestSharedConfigWithoutReloading() async throws {
        let launchConfig = LoadRemoteConfigUseCase(manager: mockRemoteConfigManager)
        sut.send(.viewAppeared)
        guard case .loaded(let initial) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertTrue(initial.isTipJarEnabled)
        XCTAssertTrue(initial.isFeedbackOptionVisible)
        XCTAssertEqual(initial.visibleAppIconCategories, AppIcon.Category.allCases)
        XCTAssertEqual(mockRemoteConfigManager.loadCallCount, 0)

        mockRemoteConfigManager.result = .success(.stub(
            isTipJarEnabled: false, feedbackOption: false, showIconPacks: ["special"]
        ))
        _ = try await launchConfig.load()
        sut.send(.viewAppeared)

        guard case .loaded(let updated) = sut.state else { return XCTFail("Expected updated settings") }
        XCTAssertFalse(updated.isTipJarEnabled)
        XCTAssertFalse(updated.isFeedbackOptionVisible)
        XCTAssertEqual(updated.visibleAppIconCategories, [.openClient, .special])
        XCTAssertEqual(mockRemoteConfigManager.loadCallCount, 1)
    }

    func test_send_tipJarEnabled_observesLatestSupporterPlan() async {
        let monthly = SupporterStatus(
            requestDate: .distantPast,
            activeProductID: "com.artcc.openclient.support.monthly",
            expirationDate: .distantFuture
        )
        let annual = SupporterStatus(
            requestDate: .now,
            activeProductID: "com.artcc.openclient.support.annual",
            expirationDate: .distantFuture
        )
        mockRemoteConfigManager.currentConfig = .stub(isTipJarEnabled: true)
        sut = makeSettingsViewModel(isTipJarAvailable: true, observedStatuses: [monthly, annual])

        sut.send(.viewAppeared)
        await sut.supporter.observe()

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertTrue(state.isTipJarEnabled)
        XCTAssertEqual(sut.supporter.plan, .annual)
    }

    func test_send_tipJarUnavailableLocally_remoteConfigCannotEnableIt() {
        mockRemoteConfigManager.currentConfig = .stub(isTipJarEnabled: true)
        sut = makeSettingsViewModel(isTipJarAvailable: false)

        sut.send(.viewAppeared)

        guard case .loaded(let loadedState) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertFalse(loadedState.isTipJarEnabled)
    }

    func test_send_viewAppeared_tipJarDisabled_setsTipJarDisabled() {
        // Given
        mockRemoteConfigManager.currentConfig = .stub(isTipJarEnabled: false)

        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.isTipJarEnabled)
    }

    func test_send_viewAppeared_tipJarMissing_setsTipJarEnabled() {
        // Given
        mockRemoteConfigManager.currentConfig = .stub(isTipJarEnabled: nil)

        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.isTipJarEnabled)
    }

    func test_send_viewAppeared_iconPacksConfigured_setsVisibleCategories() {
        // Given
        mockRemoteConfigManager.currentConfig = .stub(
            showIconPacks: ["special", "halloween", "unknown"]
        )

        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.visibleAppIconCategories, [.openClient, .special, .halloween])
    }

    func test_send_viewAppeared_iconPacksMissing_setsAllCategoriesVisible() {
        // Given
        mockRemoteConfigManager.currentConfig = .stub(showIconPacks: nil)

        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.visibleAppIconCategories, AppIcon.Category.allCases)
    }
}
