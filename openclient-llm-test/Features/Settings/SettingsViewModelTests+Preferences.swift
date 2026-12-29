//
//  SettingsViewModelTests+Preferences.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension SettingsViewModelTests {
    func test_send_historyReachesThreeConversations_memoryTipRemainsEligibleAfterDeletion() {
        let history = ConversationListViewModel(
            manageMemoryTipUseCase: ManageMemoryTipUseCase(settings: mockSettingsManager)
        )
        history.send(.conversationCountChanged(2))
        sut.send(.viewAppeared)
        XCTAssertFalse(sut.canShowMemoryTip)

        history.send(.conversationCountChanged(3))
        history.send(.conversationCountChanged(2))
        sut.send(.viewAppeared)
        XCTAssertTrue(sut.canShowMemoryTip)
    }

    func test_send_privacyChanged_updatesLivePreferenceWithoutChangingTokenDisplay() {
        let preferences = ManageDisplayPreferencesUseCase(settings: mockSettingsManager)
        mockSettingsManager.setIsPrivacyScreenEnabled(true)
        mockSettingsManager.setShowTokenUsage(true)
        sut.send(.viewAppeared)
        XCTAssertTrue(preferences.isPrivacyScreenEnabled)
        sut.send(.privacyScreenToggled(false))
        XCTAssertFalse(preferences.isPrivacyScreenEnabled)
        XCTAssertTrue(preferences.showTokenUsage)
    }

    func test_send_viewAppeared_loadsShowTokenUsageFromManager() {
        // Given
        mockSettingsManager.showTokenUsage = false

        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.showTokenUsage)
    }

    // MARK: - Tests — showTokenUsageToggled

    func test_send_showTokenUsageToggled_false_disablesTokenUsage() {
        // Given
        mockSettingsManager.showTokenUsage = true
        sut.send(.viewAppeared)

        // When
        sut.send(.showTokenUsageToggled(false))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.showTokenUsage)
        XCTAssertFalse(mockSettingsManager.showTokenUsage)
    }

    func test_send_showTokenUsageToggled_true_enablesTokenUsage() {
        // Given
        mockSettingsManager.showTokenUsage = false
        sut.send(.viewAppeared)

        // When
        sut.send(.showTokenUsageToggled(true))

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.showTokenUsage)
        XCTAssertTrue(mockSettingsManager.showTokenUsage)
    }
}
