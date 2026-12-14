//
//  DeviceModelManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import Foundation

extension Notification.Name {
    nonisolated static let deviceModelsWillReset = Notification.Name("openclient.deviceModelsWillReset")
    nonisolated static let deviceModelsDidChange = Notification.Name("openclient.deviceModelsDidChange")
}

nonisolated protocol DeviceModelStoring: Actor {
    func inventory() async throws -> DeviceModelInventory
    func prepare(_ offer: DeviceModelOffer) async throws -> DeviceModelPlan
    func install(
        _ plan: DeviceModelPlan, progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DeviceModelInstallation
    func discardPartial(_ offer: DeviceModelOffer) async throws
    func remove(_ installation: DeviceModelInstallation) async throws
    func reset() async throws
}

extension DeviceModelStore: DeviceModelStoring {}

@MainActor
@Observable
final class DeviceModelManager {
    // MARK: - Properties

    static let shared: DeviceModelManager = {
        let environment = ProcessInfo.processInfo.environment
        guard environment["XCTestConfigurationFilePath"] == nil,
              environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else {
            return DeviceModelManager(store: nil, runtime: .live, catalog: { [] })
        }
        return DeviceModelManager(store: DeviceModelStore.shared, runtime: .live) {
            RemoteConfigManager.shared.deviceModelOffers
        }
    }()

    enum Phase: Equatable {
        case available
        case preparing
        case awaitingConfirmation
        case downloading(Int64)
        case verifying
        case pausing
        case paused
        case discarding
        case installed
        case removing
        case failed(String)
    }

    struct Entry: Identifiable {
        let model: LLMModel
        let offer: DeviceModelOffer?
        let plan: DeviceModelPlan?
        let installation: DeviceModelInstallation?
        let phase: Phase
        let unavailableReason: String?

        var id: String { model.id }
        var declaredContext: DeviceModelContext? { installation == nil ? plan?.context : installation?.context }
        var isReady: Bool {
            guard unavailableReason == nil else { return false }
            if case .failed = phase { return installation != nil }
            return phase == .installed
        }
    }

    private(set) var readyModels: [LLMModel] = []
    private(set) var inventoryError: String?
    private(set) var isResetting = false
    private var inventory: DeviceModelInventory?
    private var offers: [DeviceModelOffer] = []
    private var apple: Entry?
    private var unavailableReasons: [String: String] = [:]
    private var users: [String: Int] = [:]
    private let catalog: @MainActor () -> [DeviceModelOffer]
    private let notifications: NotificationCenter
    private let settingsManager: SettingsManagerProtocol?

    let modelRemovals = PassthroughSubject<String, Never>()
    let store: (any DeviceModelStoring)?
    let runtime: Runtime
    var transfers: [String: Transfer] = [:]
    @ObservationIgnored private var inventoryTask: Task<DeviceModelInventory, Error>?
    @ObservationIgnored private var inventoryID = UUID()
    @ObservationIgnored private var catalogChanges: AnyCancellable?

    var totalBytes: Int64? {
        guard let inventory else { return nil }
        var total = inventory.totalBytes
        for (repoID, transfer) in transfers {
            guard !inventory.installed.contains(where: { $0.plan.offer.repoID == repoID }) else { continue }
            let received: Int64 = switch transfer.phase {
            case .downloading(let bytes): bytes
            case .verifying: transfer.plan?.totalBytes ?? 0
            default: 0
            }
            // Progress includes resumed bytes and may overlap a refresh from another window.
            let additional = max(0, received - inventory.partialBytes[repoID, default: 0])
            guard additional <= Int64.max - total else { return nil }
            total += additional
        }
        return total
    }

    var entries: [Entry] {
        var result = [apple].compactMap { $0 }
        guard let inventory else { return result }
        let installed = inventory.installed.map(\.plan.offer)
        let partials = inventory.partials.map(\.offer)
        let pending = transfers.values.map(\.offer).sorted { $0.repoID < $1.repoID }
        var seen = Set<String>()
        for offer in offers + installed + partials + pending where seen.insert(offer.repoID).inserted {
            result.append(entry(for: offer, inventory: inventory))
        }
        return result
    }

    // MARK: - Init

    init(
        store: (any DeviceModelStoring)?,
        runtime: Runtime,
        settingsManager: SettingsManagerProtocol? = nil,
        notifications: NotificationCenter = .default,
        catalog: @escaping @MainActor () -> [DeviceModelOffer]
    ) {
        self.store = store
        self.runtime = runtime
        self.settingsManager = settingsManager
        self.notifications = notifications
        self.catalog = catalog
        // The catalog can change while only a chat window is open.
        catalogChanges = notifications.publisher(for: .deviceModelOffersDidChange)
            .sink { [weak self] _ in self?.reloadOffers() }
    }

    // MARK: - Availability

    func refresh() async {
        guard let store, !isResetting else { return }
        Runtime.refreshCapacity()
        checkApple()
        reloadOffers()
        if inventoryTask == nil {
            inventoryID = UUID()
            inventoryTask = Task { try await store.inventory() }
        }
        // A transfer can publish a newer snapshot while another window awaits an older inventory.
        while let task = inventoryTask {
            let requestID = inventoryID
            let result = await task.result
            guard inventoryID == requestID, inventoryTask != nil else { continue }
            inventoryTask = nil
            switch result {
            case .success(let snapshot):
                inventory = snapshot
                inventoryError = nil
            case .failure(let error):
                LogManager.error("Device model inventory failed reason=\(DeviceModelDownloadLog.reason(error))")
                inventory = nil
                inventoryError = String(localized: "Could not read on-device models. Refresh to try again.")
            }
            checkCompatibility()
            publishReadyModels()
        }
    }

    func reloadOffers() {
        guard !isResetting else { return }
        offers = catalog().filter(\.hasValidFormat)
        checkCompatibility()
        publishReadyModels()
    }

    func directory(for modelID: String) -> URL? {
        guard readyModels.contains(where: { $0.id == modelID }) else { return nil }
        return inventory?.installed.first { LLMModel.deviceID(repoID: $0.plan.offer.repoID) == modelID }?.directory
    }

    func isInUse(_ modelID: String) -> Bool {
        users[modelID] != nil
    }

    func beginUse(_ modelID: String) -> Bool {
        guard store != nil, !isResetting else { return false }
        if modelID == LLMModel.appleDeviceID {
            checkApple()
        } else {
            guard !users.keys.contains(where: { $0 != LLMModel.appleDeviceID }) else { return false }
            checkCompatibility()
        }
        publishReadyModels()
        guard readyModels.contains(where: { $0.id == modelID }) else { return false }
        users[modelID, default: 0] += 1
        return true
    }

    func endUse(_ modelID: String) {
        guard let count = users[modelID] else { return }
        users[modelID] = count > 1 ? count - 1 : nil
    }

    func didRemoveModel(_ id: String) {
        let settings = settingsManager ?? SettingsManager()
        if settings.getSelectedModelId() == id {
            settings.setSelectedModelId(nil)
        }
        modelRemovals.send(id)
    }

    func reset() async throws {
        guard let store else { return }
        guard !isResetting else { throw DeviceModelStoreError.busy }
        isResetting = true
        notifications.post(name: .deviceModelsWillReset, object: self)
        let work = transfers.values.compactMap(\.task)
        let reading = inventoryTask
        invalidateInventory()
        transfers.removeAll()
        inventory = nil
        inventoryError = nil
        offers.removeAll()
        unavailableReasons.removeAll()
        publishReadyModels()
        for task in work { task.cancel() }
        await runtime.reset()
        for task in work { await task.value }
        _ = await reading?.result
        do {
            try await store.reset()
            inventory = DeviceModelInventory(installed: [], partials: [], totalBytes: 0)
            isResetting = false
            checkApple()
            publishReadyModels()
        } catch {
            isResetting = false
            await refresh()
            throw error
        }
    }
}

// MARK: - Catalog

extension DeviceModelManager {
    func invalidateInventory() {
        inventoryID = UUID()
        inventoryTask?.cancel()
        inventoryTask = nil
    }

    func publishReadyModels() {
        let ready = entries.filter(\.isReady).map(\.model)
        guard ready != readyModels else { return }
        readyModels = ready
        notifications.post(name: .deviceModelsDidChange, object: nil)
    }

    func checkCompatibility() {
        unavailableReasons.removeAll()
        for entry in entries {
            guard let offer = entry.offer, !isInUse(entry.id) else { continue }
            if !offer.hasValidFormat || entry.plan?.hasTrustedSource == false {
                unavailableReasons[offer.repoID] = String(localized: "This model source is no longer supported.")
            } else if entry.installation?.supportsArchitecture == false {
                unavailableReasons[offer.repoID] = DeviceModelStoreError.unsupported.errorDescription
            } else {
                unavailableReasons[offer.repoID] = runtime.mlxUnavailableReason(entry.plan?.totalBytes ?? 0)
                if unavailableReasons[offer.repoID] == nil, entry.declaredContext != nil || entry.installation != nil,
                   entry.model.maxInputTokens == nil {
                    unavailableReasons[offer.repoID] = String(
                        localized: "This device does not have enough memory for this model."
                    )
                }
            }
        }
    }

    private func checkApple() {
        let status = runtime.appleStatus()
        apple = Entry(
            model: .appleDeviceModel(contextSize: status.contextSize),
            offer: nil, plan: nil, installation: nil, phase: .installed, unavailableReason: status.reason
        )
    }

    private func entry(for candidate: DeviceModelOffer, inventory: DeviceModelInventory) -> Entry {
        let repoID = candidate.repoID
        let installation = inventory.installed.first { $0.plan.offer.repoID == repoID }
        let partial = inventory.partials.first { $0.offer.repoID == repoID }
        let transfer = transfers[repoID]
        let plan = installation?.plan ?? transfer?.plan ?? partial
        let offer = plan?.offer ?? transfer?.offer ?? candidate
        let current = offers.first { $0.repoID == repoID && $0.commit == offer.commit }
        let defaultPhase: Phase = installation != nil ? .installed : (partial != nil ? .paused : .available)
        var reason = unavailableReasons[repoID]
        if installation == nil && current == nil && transfer?.task == nil {
            reason = String(localized: "This release is no longer offered. Cancel to discard the pending download.")
        }
        // A receipt may predate a capability withdrawal. Only the matching cached catalog can enable tools.
        let supportsTools = current != nil && (installation?.supportsTools ?? true)
        let context = installation == nil ? plan?.context : installation?.context
        let window = context?.window(cacheBudget: runtime.mlxCacheBudget(plan?.totalBytes ?? 0))
        return Entry(
            model: .mlxDeviceModel(
                offer: current ?? offer, contextSize: window, maxOutputTokens: context?.maxOutputTokens,
                supportsTools: supportsTools
            ),
            offer: offer, plan: plan, installation: installation,
            phase: transfer?.phase ?? defaultPhase, unavailableReason: reason
        )
    }
}
