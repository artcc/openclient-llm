//
//  SupporterViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 12/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class SupporterViewModel {
    // MARK: - Properties

    enum State: Equatable {
        case checking
        case unavailable
        case inactive
        case active(SupporterStatus.Plan)
    }

    private var status: SupporterStatus?
    private var lastServerRequestDate: Date?
    private var lastOfflineRequestDate: Date?
    private(set) var state: State = .checking
    private let fetch: @MainActor (Bool) async throws -> SupporterStatus

    var expirationDate: Date? { status?.expirationDate }
    var plan: SupporterStatus.Plan? {
        guard case .active(let plan) = state else { return nil }
        return plan
    }

    // MARK: - Init

    init(
        fetch: @escaping @MainActor (Bool) async throws -> SupporterStatus = RevenueCatManager.fetchSupporterStatus
    ) {
        self.fetch = fetch
    }

    // MARK: - Input functions

    func observe() async {
        await RevenueCatManager.observeSupporterStatus { update in
            // A cached absence must not enable purchases before the first check completes.
            guard state != .checking || update.plan(at: .now) != nil else { return }
            apply(update)
        }
    }

    func refresh(forceRefresh: Bool = false) async {
        let initialStatus = status
        let expired = expirationDate.map { $0 <= .now } ?? false
        if expired || plan == nil { state = .checking }
        do {
            let needsFreshData = forceRefresh || expired
            var latest = try await fetch(needsFreshData)
            if !needsFreshData, let expiration = latest.expirationDate, expiration <= .now {
                try Task.checkCancellation()
                latest = try await fetch(true)
            }
            guard !Task.isCancelled, !latest.isOffline || status == initialStatus else { return }
            apply(latest)
        } catch {
            guard !Task.isCancelled else { return }
            if state == .checking { state = .unavailable }
            LogManager.warning("Could not refresh support subscription")
        }
    }

    func refreshAtExpiration() async {
        guard let expiration = expirationDate, plan != nil else { return }
        let delay = expiration.timeIntervalSinceNow
        if delay > 0 {
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
        }
        guard !Task.isCancelled, expirationDate == expiration else { return }
        await refresh(forceRefresh: true)
    }

    func apply(_ update: SupporterStatus) {
        // Keep both clocks across transitions between server and on-device snapshots.
        if update.isOffline, status?.isOffline == false, status?.plan(at: .now) != nil { return }
        let lastRequestDate = update.isOffline ? lastOfflineRequestDate : lastServerRequestDate
        if let lastRequestDate, update.requestDate < lastRequestDate {
            if state == .checking { state = .unavailable }
            return
        }
        if update.isOffline {
            lastOfflineRequestDate = update.requestDate
        } else {
            lastServerRequestDate = update.requestDate
        }
        status = update
        if let plan = update.plan(at: .now) {
            state = .active(plan)
        } else {
            let confirmedInactive = update.activeProductID == nil && !update.isOffline && !update.migrationPending
            state = confirmedInactive ? .inactive : .unavailable
        }
    }
}
