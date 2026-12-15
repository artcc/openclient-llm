//
//  SettingsManagerAppThemeTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 15/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class SettingsManagerAppThemeTests: XCTestCase {
    private let suiteName = "com.artcc.openclient-llm.test.appTheme.\(UUID().uuidString)"

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
        try await super.tearDown()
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

    private func makeSettings() throws -> SettingsManager {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        return SettingsManager(defaults: defaults, keychainManager: MockKeychainManager())
    }
}
