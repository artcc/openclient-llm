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
    private var lastServerStatus: SupporterStatus?
    private var lastOfflineRequestDate: Date?
    private(set) var state: State = .checking
    private let logUseCase: LogUseCaseProtocol
    private let manageSupporterUseCase: ManageSupporterUseCaseProtocol

    var expirationDate: Date? { status?.expirationDate }
    var plan: SupporterStatus.Plan? {
        guard case .active(let plan) = state else { return nil }
        return plan
    }

    // MARK: - Init

    init(
        logUseCase: LogUseCaseProtocol = LogUseCase(),
        manageSupporterUseCase: ManageSupporterUseCaseProtocol = ManageSupporterUseCase()
    ) {
        self.logUseCase = logUseCase
        self.manageSupporterUseCase = manageSupporterUseCase
    }

    // MARK: - Input functions

    func observe() async {
        await manageSupporterUseCase.observe { update in
            apply(update, fromObservation: true)
        }
    }

    func refresh(forceRefresh: Bool = false) async {
        let initialStatus = status
        let expired = expirationDate.map { $0 <= .now } ?? false
        if expired || plan == nil { state = .checking }
        do {
            let needsFreshData = forceRefresh || expired
            var latest = try await manageSupporterUseCase.fetch(forceRefresh: needsFreshData)
            if !needsFreshData, let expiration = latest.expirationDate, expiration <= .now {
                try Task.checkCancellation()
                latest = try await manageSupporterUseCase.fetch(forceRefresh: true)
            }
            guard !Task.isCancelled, !latest.isOffline || status == initialStatus else { return }
            if state == .checking, !latest.isOffline, let lastServerStatus,
               lastServerStatus.requestDate > latest.requestDate {
                latest = lastServerStatus
            }
            apply(latest)
        } catch {
            guard !Task.isCancelled else { return }
            if state == .checking { state = .unavailable }
            logUseCase.execute(.init(.warning, "Could not refresh support subscription"))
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

    func apply(_ update: SupporterStatus, fromObservation: Bool = false) {
        // Keep both clocks across transitions between server and on-device snapshots.
        if update.isOffline, status?.isOffline == false, status?.plan(at: .now) != nil { return }
        let lastRequestDate = update.isOffline ? lastOfflineRequestDate : lastServerStatus?.requestDate
        if let lastRequestDate {
            if update.requestDate < lastRequestDate {
                if state == .checking && !fromObservation { state = .unavailable }
                return
            }
            // Replaying the same snapshot must not undo a result from the other clock.
            if update.requestDate == lastRequestDate, let status, status.isOffline != update.isOffline,
               update.isOffline || status.plan(at: .now) != nil { return }
        }
        if update.isOffline {
            lastOfflineRequestDate = update.requestDate
        } else {
            lastServerStatus = update
        }
        // Keep the snapshot for ordering, but don't offer a subscription based on a cached absence alone.
        let plan = update.plan(at: .now)
        if fromObservation, state == .checking || state == .unavailable, plan == nil { return }
        status = update
        if let plan {
            state = .active(plan)
        } else {
            let confirmedInactive = update.activeProductID == nil && !update.isOffline && !update.migrationPending
            state = confirmedInactive ? .inactive : .unavailable
        }
    }
}
