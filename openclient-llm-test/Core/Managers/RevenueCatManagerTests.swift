//
//  RevenueCatManagerTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 12/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class RevenueCatManagerTests: XCTestCase {
    func test_appleSDKKey_missingOrUnsupportedValue_disablesConfiguration() {
        for value in [nil, "", "  ", "$(REVENUECAT_API_KEY)", "appl_", "appl_a b", "sk_example", "dk_example"] {
            XCTAssertNil(RevenueCatManager.appleSDKKey(from: value))
        }
    }

    func test_appleSDKKey_publicAppleKey_trimsSurroundingWhitespace() {
        XCTAssertEqual(RevenueCatManager.appleSDKKey(from: " appl_Example123\n"), "appl_Example123")
    }

    func test_migratePurchasesIfNeeded_failedUpgrade_retriesOnlyUntilSuccess() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var attempts = 0
        for _ in 0..<3 {
            await RevenueCatManager.migratePurchasesIfNeeded(isExistingInstall: true, defaults: defaults) {
                attempts += 1
                if attempts == 1 { throw URLError(.notConnectedToInternet) }
            }
        }

        XCTAssertEqual(attempts, 2)
    }

    func test_migratePurchasesIfNeeded_freshInstallation_skipsSyncEvenAfterOnboarding() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        for completedOnboarding in [false, true] {
            await RevenueCatManager.migratePurchasesIfNeeded(
                isExistingInstall: completedOnboarding,
                defaults: defaults
            ) {
                XCTFail("Fresh installs have no legacy purchases to migrate")
            }
        }
    }
}
