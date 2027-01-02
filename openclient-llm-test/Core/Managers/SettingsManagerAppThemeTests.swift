//
//  SettingsManagerAppThemeTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 15/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI
import XCTest
@testable import openclient_llm

@MainActor
final class SettingsManagerAppThemeTests: XCTestCase {
    private let suiteName = "com.artcc.openclient-llm.test.appTheme.\(UUID().uuidString)"

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    func test_appearance_otherWindowEditsAndResets_invalidatesObservedPreferences() async throws {
        let writer = try makeSettings()
        let reader = ManageAppearanceUseCase(settings: try makeSettings())
        let theme = expectation(description: "Theme changed")
        let bubbles = expectation(description: "Bubble changed")
        withObservationTracking { _ = reader.theme } onChange: { theme.fulfill() }
        withObservationTracking { _ = reader.bubbleColor } onChange: { bubbles.fulfill() }
        writer.appTheme = .dark
        writer.messageBubbleColor.selection = .green
        await fulfillment(of: [theme, bubbles], timeout: 1)
        XCTAssertEqual(reader.theme, .dark)
        XCTAssertEqual(reader.bubbleColor.selection, .green)

        let reset = expectation(description: "Appearance reset")
        withObservationTracking { _ = reader.bubbleColor } onChange: { reset.fulfill() }
        writer.deleteAll()
        await fulfillment(of: [reset], timeout: 1)
        XCTAssertEqual(reader.theme, .system)
        XCTAssertEqual(reader.bubbleColor, MessageBubbleColor())
    }

    func test_showInMenuBar_disabledInAnotherWindow_persistsUntilResetAndNotifiesObservers() async throws {
        let writer = try makeSettings()
        let reader = ManageAppearanceUseCase(settings: try makeSettings())
        XCTAssertTrue(reader.showInMenuBar)

        let disabled = expectation(description: "Menu bar disabled")
        withObservationTracking { _ = reader.showInMenuBar } onChange: { disabled.fulfill() }
        writer.showInMenuBar = false
        await fulfillment(of: [disabled], timeout: 1)
        XCTAssertFalse(reader.showInMenuBar)
        XCTAssertFalse(try makeSettings().showInMenuBar)

        let reset = expectation(description: "Menu bar preference reset")
        withObservationTracking { _ = reader.showInMenuBar } onChange: { reset.fulfill() }
        writer.deleteAll()
        await fulfillment(of: [reset], timeout: 1)
        XCTAssertTrue(reader.showInMenuBar)
    }

    func test_appTheme_withoutSelection_followsSystem() throws {
        let settings = try makeSettings()

        XCTAssertEqual(settings.appTheme, .system)
    }

    func test_appTheme_reopeningSettings_restoresEachSelection() throws {
        let settings = try makeSettings()

        for theme in [AppTheme.light, .dark, .system] {
            settings.appTheme = theme

            XCTAssertEqual(try makeSettings().appTheme, theme)
        }
    }

    func test_deleteAll_withDarkTheme_restoresSystemAppearance() throws {
        let settings = try makeSettings()
        settings.appTheme = .dark

        settings.deleteAll()

        XCTAssertEqual(try makeSettings().appTheme, .system)
    }

    func test_messageBubbleColor_missingOrInvalidPreference_defaultsToBlue() throws {
        let settings = try makeSettings()
        XCTAssertEqual(settings.messageBubbleColor.selection, .blue)

        for invalid in ["custom:1:2", "custom:256:0:1", "unknown:1:2:3", "custom:1::2:3", "custom:1:2:3:red"] {
            settings.defaults.set(invalid, forKey: SettingsManager.messageBubbleColorKey)
            XCTAssertEqual(settings.messageBubbleColor, MessageBubbleColor())
        }
    }

    func test_messageBubbleColor_previousFormat_defaultsToAutomaticAndPersistsOverridesUntilReset() throws {
        let settings = try makeSettings()
        settings.defaults.set("custom:30:60:90", forKey: SettingsManager.messageBubbleColorKey)
        XCTAssertEqual(settings.messageBubbleColor.selection, .custom)
        XCTAssertEqual(settings.messageBubbleColor.textColor, .automatic)

        for choice in [MessageBubbleColor.TextColor.white, .black] {
            settings.messageBubbleColor.textColor = choice
            XCTAssertEqual(try makeSettings().messageBubbleColor.textColor, choice)
        }

        settings.deleteAll()
        XCTAssertEqual(try makeSettings().messageBubbleColor.textColor, .automatic)
    }

    func test_messageBubbleColor_switchingPresets_remembersCustomColorUntilReset() throws {
        let settings = try makeSettings()
        let custom = MessageBubbleColor(custom: Color.red.resolve(in: EnvironmentValues()))
        settings.messageBubbleColor = custom
        XCTAssertEqual(try makeSettings().messageBubbleColor, custom)

        settings.messageBubbleColor.selection = .green
        let reopened = try makeSettings()
        XCTAssertEqual(reopened.messageBubbleColor.selection, .green)
        reopened.messageBubbleColor.selection = .custom
        XCTAssertEqual(reopened.messageBubbleColor, custom)

        reopened.deleteAll()
        XCTAssertEqual(try makeSettings().messageBubbleColor, MessageBubbleColor())
    }

    private func makeSettings() throws -> SettingsManager {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        return SettingsManager(defaults: defaults, keychainManager: MockKeychainManager())
    }
}
