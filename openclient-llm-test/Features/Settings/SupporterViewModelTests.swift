//
//  SupporterViewModelTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 12/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class SupporterViewModelTests: XCTestCase {
    func test_refresh_planChangeAndExpiration_followsLatestEntitlement() async {
        let now = Date()
        var updates = [
            SupporterStatus(
                requestDate: now,
                activeProductID: "com.artcc.openclient.support.monthly",
                expirationDate: .distantFuture
            ),
            SupporterStatus(
                requestDate: now.addingTimeInterval(1),
                activeProductID: "com.artcc.openclient.support.annual",
                expirationDate: .distantFuture
            ),
            SupporterStatus(requestDate: now.addingTimeInterval(2), activeProductID: nil, expirationDate: nil)
        ]
        let sut = SupporterViewModel { _ in updates.removeFirst() }

        await sut.refresh()
        XCTAssertEqual(sut.plan, .monthly)
        await sut.refresh(forceRefresh: true)
        XCTAssertEqual(sut.plan, .annual)
        await sut.refresh()
        XCTAssertNil(sut.plan)
    }

    func test_refresh_staleResponseAndNetworkFailure_keepUnexpiredPlan() async {
        let active = SupporterStatus(
            requestDate: .now,
            activeProductID: "com.artcc.openclient.support.annual",
            expirationDate: .distantFuture
        )
        let stale = SupporterStatus(requestDate: .distantPast, activeProductID: nil, expirationDate: nil)
        var results: [Result<SupporterStatus, Error>] = [
            .success(active), .success(stale), .failure(URLError(.notConnectedToInternet))
        ]
        let sut = SupporterViewModel { _ in try results.removeFirst().get() }

        await sut.refresh()
        await sut.refresh()
        XCTAssertEqual(sut.plan, .annual)
        await sut.refresh(forceRefresh: true)
        XCTAssertEqual(sut.plan, .annual)
    }

    func test_refresh_expiredCache_usesFreshDataEvenIfSDKCacheIsRecent() async {
        let expired = SupporterStatus(
            requestDate: .distantPast,
            activeProductID: "com.artcc.openclient.support.monthly",
            expirationDate: .distantPast
        )
        let sut = SupporterViewModel { forceRefresh in
            guard forceRefresh else { return expired }
            return SupporterStatus(
                requestDate: .now,
                activeProductID: expired.activeProductID,
                expirationDate: .distantFuture
            )
        }

        await sut.refresh()
        XCTAssertEqual(sut.plan, .monthly)
    }

    func test_refresh_offlineWithExpiredPlan_doesNotAssumeSubscriptionEnded() async {
        let sut = SupporterViewModel { _ in throw URLError(.notConnectedToInternet) }
        sut.apply(SupporterStatus(
            requestDate: .distantPast,
            activeProductID: "com.artcc.openclient.support.monthly",
            expirationDate: .distantPast
        ))

        await sut.refresh()

        XCTAssertEqual(sut.state, .unavailable)
    }

    func test_apply_serverResponseAfterOfflineEstimate_usesServerRegardlessOfClockSkew() {
        let sut = SupporterViewModel()
        let offline = SupporterStatus(
            requestDate: .distantFuture,
            activeProductID: "com.artcc.openclient.support.annual",
            expirationDate: .distantFuture,
            isOffline: true
        )
        sut.apply(offline)

        sut.apply(SupporterStatus(requestDate: .now, activeProductID: nil, expirationDate: nil))

        XCTAssertEqual(sut.state, .inactive)
        sut.apply(offline, fromObservation: true)
        XCTAssertEqual(sut.state, .inactive)
    }

    func test_apply_lateOfflineEstimate_doesNotReplaceRestoredPlan() {
        let sut = SupporterViewModel()
        sut.apply(SupporterStatus(
            requestDate: .now,
            activeProductID: "com.artcc.openclient.support.monthly",
            expirationDate: .distantFuture
        ))

        sut.apply(SupporterStatus(
            requestDate: .distantFuture,
            activeProductID: nil,
            expirationDate: nil,
            isOffline: true
        ))

        XCTAssertEqual(sut.plan, .monthly)
    }

    func test_apply_staleServerResponseAfterOfflineRestore_keepsPlanUntilNewerServerResponse() {
        let sut = SupporterViewModel()
        let now = Date()
        sut.apply(SupporterStatus(requestDate: now, activeProductID: nil, expirationDate: nil))
        sut.apply(SupporterStatus(
            requestDate: .distantFuture,
            activeProductID: "com.artcc.openclient.support.monthly",
            expirationDate: .distantFuture,
            isOffline: true
        ))

        sut.apply(SupporterStatus(requestDate: .distantPast, activeProductID: nil, expirationDate: nil))
        XCTAssertEqual(sut.plan, .monthly)

        sut.apply(SupporterStatus(requestDate: now, activeProductID: nil, expirationDate: nil))
        XCTAssertEqual(sut.plan, .monthly)

        sut.apply(SupporterStatus(requestDate: now.addingTimeInterval(1), activeProductID: nil, expirationDate: nil))
        XCTAssertEqual(sut.state, .inactive)
    }

    func test_refresh_newerObservedInactivity_doesNotReactivateOlderPlan() async {
        let sut = SupporterViewModel { _ in
            SupporterStatus(
                requestDate: .distantPast,
                activeProductID: "com.artcc.openclient.support.monthly",
                expirationDate: .distantFuture
            )
        }
        let inactive = SupporterStatus(requestDate: .now, activeProductID: nil, expirationDate: nil)

        sut.apply(inactive, fromObservation: true)
        XCTAssertEqual(sut.state, .checking)
        await sut.refresh()

        XCTAssertEqual(sut.state, .inactive)
    }

    func test_refresh_failedCheckThenCachedAbsence_doesNotOfferSubscription() async {
        let sut = SupporterViewModel { _ in throw URLError(.notConnectedToInternet) }

        await sut.refresh(forceRefresh: true)
        sut.apply(
            SupporterStatus(requestDate: .distantPast, activeProductID: nil, expirationDate: nil),
            fromObservation: true
        )

        XCTAssertEqual(sut.state, .unavailable)
    }

    func test_apply_emptyHistoryBeforeMigration_doesNotOfferSubscriptionUntilVerified() {
        let sut = SupporterViewModel()
        sut.apply(SupporterStatus(
            requestDate: .distantPast,
            activeProductID: nil,
            expirationDate: nil,
            migrationPending: true
        ))
        XCTAssertEqual(sut.state, .unavailable)

        sut.apply(SupporterStatus(requestDate: .now, activeProductID: nil, expirationDate: nil))
        XCTAssertEqual(sut.state, .inactive)
    }

    func test_refresh_unknownActiveProduct_recognizesSupportWithoutGuessingPeriod() async {
        let sut = SupporterViewModel { _ in
            SupporterStatus(requestDate: .now, activeProductID: "other.support", expirationDate: .distantFuture)
        }

        await sut.refresh()

        XCTAssertEqual(sut.plan, .unspecified)
    }
}
