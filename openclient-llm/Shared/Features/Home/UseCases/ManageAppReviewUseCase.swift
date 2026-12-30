//
//  ManageAppReviewUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import Observation

@MainActor
protocol ManageAppReviewUseCaseProtocol: AnyObject {
    var attemptID: UUID { get }
    var pendingRequestID: UUID? { get }
    func invalidateLastResponse()
    func recordSuccessfulResponse(in chatID: UUID, attempt: UUID)
    func selectionChanged(from previous: UUID?, to current: UUID?, showingHistory: Bool)
    func cancelPendingRequest()
    func requestReviewIfNeeded(_ id: UUID, request: () -> Void) async
}

// Home and its chats share a visit within one window. Usage and request limits span all windows.
@Observable
@MainActor
final class ManageAppReviewUseCase: ManageAppReviewUseCaseProtocol {
    private let manager: AppReviewManagerProtocol
    private let version: String?
    private let isMacOSDMG: Bool
    private let now: () -> Date
    private let sleep: (Duration) async throws -> Void

    private var successfulChatID: UUID?
    private(set) var attemptID = UUID()
    private(set) var pendingRequestID: UUID?

    init(
        manager: AppReviewManagerProtocol = AppReviewManager(),
        version: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
        isMacOSDMG: Bool = Constants.App.isMacOSDMG,
        now: @escaping () -> Date = Date.init,
        sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.manager = manager
        self.version = version
        self.isMacOSDMG = isMacOSDMG
        self.now = now
        self.sleep = sleep
    }

    func invalidateLastResponse() {
        attemptID = UUID()
        successfulChatID = nil
        cancelPendingRequest()
    }

    func recordSuccessfulResponse(in chatID: UUID, attempt: UUID) {
        guard !isMacOSDMG else { return }
        // A previous reply can finish saving after the next send or a change of destination.
        if attempt == attemptID { successfulChatID = chatID }
        manager.recordResponse(at: now())
    }

    func selectionChanged(from previous: UUID?, to current: UUID?, showingHistory: Bool) {
        let completed = successfulChatID
        invalidateLastResponse()
        guard let previous, current == nil, showingHistory, completed == previous,
              eligibleVersion(at: now()) != nil else { return }
        pendingRequestID = UUID()
    }

    func cancelPendingRequest() {
        pendingRequestID = nil
    }

    func requestReviewIfNeeded(_ id: UUID, request: () -> Void) async {
        guard pendingRequestID == id else { return }
        defer {
            if pendingRequestID == id { pendingRequestID = nil }
        }
        do {
            try await sleep(.milliseconds(1_500))
        } catch {
            return
        }
        let date = now()
        guard !Task.isCancelled, pendingRequestID == id, let version = eligibleVersion(at: date) else { return }

        // StoreKit does not report whether it displayed the prompt.
        manager.recordRequest(at: date, version: version)
        request()
    }

    private func eligibleVersion(at date: Date) -> String? {
        guard !isMacOSDMG, !manager.hasRequestedReview, !manager.hasPresentedNews,
              let version, !version.isEmpty, manager.lastVersion != version,
              manager.responseCount >= 10, manager.activeDays >= 3 else { return nil }
        if let lastRequest = manager.lastRequest, date.timeIntervalSince(lastRequest) < 120 * 24 * 60 * 60 {
            return nil
        }
        return version
    }
}
