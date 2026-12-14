//
//  DeviceModelManager+Downloads.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension DeviceModelManager {
    struct Transfer {
        let id = UUID()
        let offer: DeviceModelOffer
        let plan: DeviceModelPlan?
        var phase: Phase
        var task: Task<Void, Never>?
    }

    enum Action {
        case prepare
        case install
        case pause
        case discard
        case remove
    }

    // Work belongs to the process, not the sheet or window that initiated it.
    @discardableResult
    func send(_ action: Action, for entry: Entry) -> Task<Void, Never>? {
        guard !isResetting, let store, let offer = entry.offer else { return nil }
        let repoID = offer.repoID
        if action == .prepare || action == .install {
            reloadOffers()
        }
        guard let current = entries.first(where: { $0.id == entry.id }),
              current.offer == offer, current.plan == entry.plan,
              current.installation == entry.installation || action == .discard
        else { return nil }

        switch action {
        case .pause:
            guard case .downloading(let bytes) = current.phase else { return nil }
            LogManager.info("Model pause requested release=\(DeviceModelDownloadLog.release(offer)) bytes=\(bytes)")
            transfers[repoID]?.phase = .pausing
            transfers[repoID]?.task?.cancel()
            return transfers[repoID]?.task
        case .discard:
            return discard(entry, current: current)
        case .remove:
            guard let installation = current.installation, transfers[repoID]?.task == nil else { return nil }
            guard !isInUse(current.id) else {
                LogManager.warning("Model removal blocked: in use release=\(DeviceModelDownloadLog.release(offer))")
                return nil
            }
            return start(.removing, for: current, label: "remove") { [runtime] _ in
                try await runtime.unload(installation.directory)
                try Task.checkCancellation()
                try await store.remove(installation)
                return nil
            }
        case .prepare, .install:
            return requestDownload(action, for: current, expectedPhase: entry.phase)
        }
    }
}

// MARK: - Private

private extension DeviceModelManager {
    func discard(_ entry: Entry, current: Entry) -> Task<Void, Never>? {
        guard let store, let offer = entry.offer, entry.installation == nil,
              current.phase != .available, current.phase != .discarding, current.phase != .removing else { return nil }
        let previous = transfers[offer.repoID]
        // Another window may already see the published files while the transfer is still finishing.
        guard current.installation == nil || previous?.task != nil else { return nil }
        previous?.task?.cancel()
        return start(.discarding, for: current, label: "discard") { _ in
            await previous?.task?.value
            try Task.checkCancellation()
            try await DeviceModelTransferContext.$id.withValue(previous?.id) {
                try await store.discardPartial(offer)
            }
            return nil
        }
    }

    func requestDownload(_ action: Action, for current: Entry, expectedPhase: Phase) -> Task<Void, Never>? {
        guard let store, let offer = current.offer, current.unavailableReason == nil,
              current.installation == nil, current.phase == expectedPhase,
              transfers[offer.repoID]?.task == nil, offer.hasValidFormat else { return nil }
        let repoID = offer.repoID
        if action == .prepare, current.plan == nil {
            return start(.preparing, for: current, label: "details") { _ in
                let plan = try await store.prepare(offer)
                guard plan.offer.repoID == repoID, plan.offer.commit == offer.commit else {
                    throw DeviceModelStoreError.invalidMetadata
                }
                return plan
            }
        }
        guard action == .install, let plan = current.plan else { return nil }
        let label: StaticString = switch current.phase {
        case .paused: "resume"
        case .failed: "retry"
        default: "install"
        }
        return start(.downloading(0), for: current, label: label) { [weak self] id in
            try await DeviceModelTransferContext.$id.withValue(id) {
                _ = try await store.install(plan) { [weak self] bytes in
                    Task { @MainActor [weak self] in
                        self?.recordProgress(bytes, repoID: repoID, id: id)
                    }
                }
            }
            return nil
        }
    }

    func start(
        _ phase: Phase,
        for entry: Entry,
        label: StaticString,
        operation: @escaping @MainActor (UUID) async throws -> DeviceModelPlan?
    ) -> Task<Void, Never>? {
        guard let offer = entry.offer else { return nil }
        let transfer = Transfer(offer: offer, plan: entry.plan, phase: phase)
        let repoID = offer.repoID
        let context = "Model \(label) release=\(DeviceModelDownloadLog.release(offer))"
        LogManager.info("\(context) started")
        let task = Task { [weak self] in
            var next: Transfer?
            var failure: String?
            var stopped = false
            do {
                try Task.checkCancellation()
                let plan = try await operation(transfer.id)
                next = plan.map { Transfer(offer: offer, plan: $0, phase: .awaitingConfirmation) }
            } catch {
                let message = (error as? DeviceModelStoreError)?.errorDescription
                    ?? String(localized: "Could not update this model. Check storage and connectivity, then try again.")
                stopped = Task.isCancelled || error is CancellationError
                if !stopped { failure = DeviceModelDownloadLog.reason(error) }
                if !stopped || entry.plan != nil {
                    let status: Phase = stopped ? .paused : .failed(message)
                    next = Transfer(offer: offer, plan: entry.plan, phase: status)
                }
            }
            guard let self, self.transfers[repoID]?.id == transfer.id else { return }
            if let failure {
                LogManager.error("\(context) failed reason=\(failure)")
            } else if stopped {
                LogManager.info("\(context) \(next?.phase == .paused ? "paused" : "cancelled")")
            } else if let plan = next?.plan {
                LogManager.success("\(context) ready to confirm files=\(plan.files.count) bytes=\(plan.totalBytes)")
            } else {
                if phase == .removing { self.didRemoveModel(entry.id) }
                LogManager.success("\(context) completed")
            }
            self.invalidateInventory()
            await self.refresh()
            guard self.transfers[repoID]?.id == transfer.id else { return }
            self.transfers[repoID] = next
            self.checkCompatibility()
            self.publishReadyModels()
        }
        transfers[repoID] = transfer
        transfers[repoID]?.task = task
        publishReadyModels()
        return task
    }

    func recordProgress(_ bytes: Int64, repoID: String, id: UUID) {
        guard let transfer = transfers[repoID], transfer.id == id, let plan = transfer.plan,
              case .downloading(let previous) = transfer.phase, bytes > previous else { return }
        transfers[repoID]?.phase = bytes >= plan.totalBytes ? .verifying : .downloading(bytes)
    }
}
