//
//  ManageAppReviewUseCaseTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ManageAppReviewUseCaseTests: XCTestCase {
    private let suite = "ManageAppReviewUseCaseTests.\(UUID().uuidString)"
    private let chatID = UUID()
    private let day: TimeInterval = 86_400
    private var date = Date(timeIntervalSince1970: 1_800_000_000)
    private var session = LaunchAnnouncementSession()

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
        try await super.tearDown()
    }

    func test_selectionChanged_requiresTenResponsesAcrossThreeDistinctDays() throws {
        let sut = try makeUseCase()
        record([4, 4, 1], using: sut)
        returnToHistory(sut)
        XCTAssertNil(sut.pendingRequestID)

        let reopened = try makeUseCase()
        recordReply(reopened)
        returnToHistory(reopened)
        XCTAssertNotNil(reopened.pendingRequestID)
    }

    func test_selectionChanged_repeatedResponsesOnTwoDays_waitsForThirdDay() throws {
        let sut = try makeUseCase()
        record([8, 8], using: sut)
        returnToHistory(sut)
        XCTAssertNil(sut.pendingRequestID)

        date.addTimeInterval(day)
        recordReply(sut)
        returnToHistory(sut)
        XCTAssertNotNil(sut.pendingRequestID)
    }

    func test_selectionChanged_requiresLatestTurnInSameVisitAndVisibleHistory() throws {
        let sut = try makeUseCase()
        record([4, 4, 2], using: sut)
        sut.invalidateLastResponse()
        returnToHistory(sut)
        XCTAssertNil(sut.pendingRequestID)

        recordReply(sut)
        sut.selectionChanged(from: chatID, to: UUID(), showingHistory: false)
        XCTAssertNil(sut.pendingRequestID)
        recordReply(sut)
        sut.selectionChanged(from: chatID, to: nil, showingHistory: false)
        XCTAssertNil(sut.pendingRequestID)

        sut.selectionChanged(from: nil, to: chatID, showingHistory: false)
        returnToHistory(sut)
        XCTAssertNil(sut.pendingRequestID)
    }

    func test_requestReviewIfNeeded_enforcesVersionSessionAndExactCooldown() async throws {
        let sut = try makeUseCase()
        record([4, 4, 2], using: sut)
        returnToHistory(sut)
        var requests = 0
        let id = try XCTUnwrap(sut.pendingRequestID)
        await sut.requestReviewIfNeeded(id) { requests += 1 }
        XCTAssertEqual(requests, 1)
        XCTAssertTrue(session.hasRequestedReview)
        XCTAssertNil(sut.pendingRequestID)

        date.addTimeInterval(120 * day - 1)
        let sameSession = try makeUseCase(version: "2.0")
        session = LaunchAnnouncementSession()
        let nextRelease = try makeUseCase(version: "2.0")
        recordReply(nextRelease)
        returnToHistory(nextRelease)
        XCTAssertNil(nextRelease.pendingRequestID)

        date.addTimeInterval(1)
        for blocked in [sameSession, try makeUseCase()] {
            recordReply(blocked)
            returnToHistory(blocked)
            XCTAssertNil(blocked.pendingRequestID)
        }
        recordReply(nextRelease)
        returnToHistory(nextRelease)
        let nextID = try XCTUnwrap(nextRelease.pendingRequestID)
        await nextRelease.requestReviewIfNeeded(nextID) { requests += 1 }
        XCTAssertEqual(requests, 2)
    }

    func test_requestReviewIfNeeded_activityDuringDelay_cancelsWithoutConsumingQuota() async throws {
        var cancel: (() -> Void)?
        let sut = try makeUseCase { cancel?() }
        cancel = { [weak sut] in sut?.cancelPendingRequest() }
        record([4, 4, 2], using: sut)
        returnToHistory(sut)
        let id = try XCTUnwrap(sut.pendingRequestID)
        await sut.requestReviewIfNeeded(id) { XCTFail("Cancelled request") }
        XCTAssertFalse(session.hasRequestedReview)

        recordReply(sut)
        returnToHistory(sut)
        XCTAssertNotNil(sut.pendingRequestID)
        sut.selectionChanged(from: nil, to: UUID(), showingHistory: false)
        XCTAssertNil(sut.pendingRequestID)
    }

    func test_requestReviewIfNeeded_newsDuringDelay_blocksRequestForSession() async throws {
        let sut = try makeUseCase { [session] in session.presentation = .whatsNew }
        record([4, 4, 2], using: sut)
        returnToHistory(sut)
        let id = try XCTUnwrap(sut.pendingRequestID)
        await sut.requestReviewIfNeeded(id) { XCTFail("News takes priority") }
        XCTAssertFalse(session.hasRequestedReview)
        recordReply(sut)
        returnToHistory(sut)
        XCTAssertNil(sut.pendingRequestID)
    }

    func test_recordSuccessfulResponse_dmgDoesNotTrackOrRequest() throws {
        let sut = try makeUseCase(isMacOSDMG: true)
        record([4, 4, 2], using: sut)
        returnToHistory(sut)
        XCTAssertNil(sut.pendingRequestID)
        let store = try makeUseCase()
        recordReply(store)
        returnToHistory(store)
        XCTAssertNil(store.pendingRequestID)
    }

    func test_selectionChanged_appDataReset_clearsUsage() throws {
        let sut = try makeUseCase()
        record([4, 4, 2], using: sut)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        SettingsManager(defaults: defaults, keychainManager: MockKeychainManager()).deleteAll()
        recordReply(sut)
        returnToHistory(sut)
        XCTAssertNil(sut.pendingRequestID)
    }

    func test_recordSuccessfulResponse_lateSave_doesNotRestoreInvalidatedVisit() throws {
        let sut = try makeUseCase()
        record([4, 4, 1], using: sut)
        let previousAttempt = sut.attemptID
        sut.invalidateLastResponse()
        sut.recordSuccessfulResponse(in: chatID, attempt: previousAttempt)
        returnToHistory(sut)
        XCTAssertNil(sut.pendingRequestID)
    }

    func test_recordSuccessfulResponse_timeZoneChange_sameLocalDateCountsOnce() throws {
        date = Date(timeIntervalSince1970: 20_000 * day + 12 * 3_600)
        let sut = try makeUseCase()
        record([5, 5], using: sut)
        let west = try makeUseCase(timeZone: XCTUnwrap(TimeZone(secondsFromGMT: -18_000)))
        recordReply(west)
        returnToHistory(west)
        XCTAssertNil(west.pendingRequestID)
        date.addTimeInterval(day)
        recordReply(west)
        returnToHistory(west)
        XCTAssertNotNil(west.pendingRequestID)
    }

    func test_requestReviewIfNeeded_twoWindows_shareLimitsButNotVisits() async throws {
        let first = try makeUseCase()
        let second = try makeUseCase()
        record([4, 4, 2], using: first)
        returnToHistory(second)
        XCTAssertNil(second.pendingRequestID)
        returnToHistory(first)
        recordReply(second)
        returnToHistory(second)
        let firstID = try XCTUnwrap(first.pendingRequestID)
        let secondID = try XCTUnwrap(second.pendingRequestID)

        var requests = 0
        await first.requestReviewIfNeeded(firstID) { requests += 1 }
        await second.requestReviewIfNeeded(secondID) { requests += 1 }

        XCTAssertEqual(requests, 1)
        XCTAssertNil(second.pendingRequestID)
    }

    func test_requestReviewIfNeeded_supersededDuringDelay_preservesNewRequest() async throws {
        var replace: (() -> Void)?
        let sut = try makeUseCase { replace?() }
        record([4, 4, 2], using: sut)
        returnToHistory(sut)
        let id = try XCTUnwrap(sut.pendingRequestID)
        replace = { [weak sut, chatID] in
            guard let sut else { return }
            sut.selectionChanged(from: nil, to: chatID, showingHistory: false)
            sut.recordSuccessfulResponse(in: chatID, attempt: sut.attemptID)
            sut.selectionChanged(from: chatID, to: nil, showingHistory: true)
        }

        await sut.requestReviewIfNeeded(id) { XCTFail("Superseded request") }

        XCTAssertFalse(session.hasRequestedReview)
        XCTAssertNotEqual(try XCTUnwrap(sut.pendingRequestID), id)
    }

    private func makeUseCase(
        version: String = "1.0",
        isMacOSDMG: Bool = false,
        timeZone: TimeZone = .gmt,
        duringDelay: @escaping () -> Void = {}
    ) throws -> ManageAppReviewUseCase {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return ManageAppReviewUseCase(
            manager: AppReviewManager(defaults: defaults, session: session, timeZone: timeZone),
            version: version, isMacOSDMG: isMacOSDMG, now: { self.date },
            sleep: { duration in
                XCTAssertEqual(duration, .milliseconds(1_500))
                duringDelay()
            }
        )
    }

    private func record(_ counts: [Int], using sut: ManageAppReviewUseCase) {
        for count in counts {
            date.addTimeInterval(day)
            for _ in 0..<count {
                recordReply(sut)
            }
        }
    }

    private func recordReply(_ sut: ManageAppReviewUseCase) {
        sut.recordSuccessfulResponse(in: chatID, attempt: sut.attemptID)
    }

    private func returnToHistory(_ sut: ManageAppReviewUseCase) {
        sut.selectionChanged(from: chatID, to: nil, showingHistory: true)
    }
}
