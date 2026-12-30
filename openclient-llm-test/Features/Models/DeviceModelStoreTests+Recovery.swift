//
//  DeviceModelStoreTests+Recovery.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension DeviceModelStoreTests {
    func test_install_concurrentDownloads_reservesOnlyBytesNotYetWritten() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let started = expectation(description: "First weights partially written")
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let other = DeviceModelOffer(name: "Other", repoID: "Qwen/Other-MLX-4bit", revision: offer.revision)
        let fixture = makeRecoveryStore()
        let plan = try await fixture.prepare(offer)
        let config = try XCTUnwrap(plan.files.first { $0.name == "config.json" })
        let free = 64 * 1_024 * 1_024 + 2 * plan.totalBytes - config.size - 16
        let store = makePausedStore(started: started, gate: gate.stream) { _ in free }
        let first = try await store.prepare(offer)
        let second = try await store.prepare(other)
        let task = Task { try await store.install(first) { _ in } }
        defer { task.cancel() }
        await fulfillment(of: [started], timeout: 2)

        let installed = try await store.install(second) { _ in }
        gate.continuation.finish()
        _ = try await task.value

        XCTAssertEqual(installed.plan, second)
        let inventory = try await store.inventory()
        XCTAssertEqual(inventory.installed.count, 2)
    }

    func test_install_invalidGenerationSettings_neverPublishesTheModel() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeRecoveryStore(generation: Data(#"{"max_new_tokens":"invalid"}"#.utf8))
        let plan = try await store.prepare(offer)
        do {
            _ = try await store.install(plan) { _ in }
            XCTFail("Published a model with unreadable generation settings")
        } catch DeviceModelStoreError.unsupported {}
        let inventory = try await makeRecoveryStore().inventory()
        XCTAssertTrue(inventory.installed.isEmpty)
    }

    func test_inventory_mxfp4WeightsWithByteScales_remainAvailableOffline() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeRecoveryStore(byteScales: true)
        let plan = try await store.prepare(offer)
        let installed = try await store.install(plan) { _ in }

        let offline = makeRecoveryStore()
        let inventory = try await offline.inventory()
        XCTAssertEqual(inventory.installed, [installed])
        _ = try await offline.verifiedInstallation(at: installed.directory)
    }

    func test_inventory_generationOutputLimit_survivesOfflineRecovery() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeRecoveryStore(generation: Data(#"{"max_output_tokens":128}"#.utf8))
        let plan = try await store.prepare(offer)
        let installed = try await store.install(plan) { _ in }
        XCTAssertEqual(installed.context?.maxOutputTokens, 128)
        let inventory = try await makeRecoveryStore().inventory()
        XCTAssertEqual(inventory.installed.first?.context?.maxOutputTokens, 128)
    }

    func test_discardPartial_truncatedManifest_allowsConfirmedDiscardAndReinstall() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = makeRecoveryStore()
        let plan = try await writer.prepare(offer)
        let damaged = try await writer.install(plan) { _ in }
        let other = DeviceModelOffer(name: "Other", repoID: "Qwen/Other-MLX-4bit", revision: offer.revision)
        let otherPlan = try await writer.prepare(other)
        let intact = try await writer.install(otherPlan) { _ in }
        try Data("{".utf8).write(to: manifest, options: .atomic)

        let store = makeRecoveryStore()
        let manager = recoveryManager(store)
        await manager.refresh()
        let available = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        XCTAssertEqual(available.phase, .available)
        await manager.send(.prepare, for: available)?.value
        let failed = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        guard case .failed = failed.phase else { return XCTFail("Expected a cancellable download failure") }
        XCTAssertNil(failed.installation)
        XCTAssertTrue(FileManager.default.fileExists(atPath: damaged.directory.path))

        let discard = try XCTUnwrap(manager.send(.discard, for: failed))
        await discard.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: damaged.directory.path))
        let remaining = try await store.inventory()
        XCTAssertEqual(remaining.installed, [intact])

        let retry = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        XCTAssertEqual(retry.phase, .available)
        await manager.send(.prepare, for: retry)?.value
        let confirmation = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        XCTAssertEqual(confirmation.phase, .awaitingConfirmation)
        await manager.send(.install, for: confirmation)?.value
        XCTAssertEqual(manager.directory(for: confirmation.id), damaged.directory)
        _ = try await store.verifiedInstallation(at: intact.directory)
    }

    func test_discardPartial_manifestCorruptedDuringUse_protectsVerifiedRevision() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeRecoveryStore()
        let plan = try await store.prepare(offer)
        let installed = try await store.install(plan) { _ in }
        let manager = recoveryManager(store)
        await manager.refresh()
        let entry = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        XCTAssertTrue(manager.beginUse(entry.id))
        defer { manager.endUse(entry.id) }
        let disk = DeviceModelDisk(root: root)
        let before = try disk.snapshot(installed.plan)
        try Data("{".utf8).write(to: manifest, options: .atomic)
        await manager.refresh()
        let replacement = DeviceModelOffer(
            name: "Replacement", repoID: offer.repoID, revision: String(repeating: "b", count: 40)
        )

        for candidate in [offer, replacement] {
            do {
                try await store.discardPartial(candidate)
                XCTFail("Discarded a verified revision in use")
            } catch DeviceModelStoreError.invalidMetadata {}
        }
        XCTAssertEqual(try disk.snapshot(installed.plan), before)
    }

    func test_inventory_invalidPartialRecord_recoversValidInstallationWithoutCatalog() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = makeRecoveryStore()
        let plan = try await writer.prepare(offer)
        let installed = try await writer.install(plan) { _ in }
        let data = try Data(contentsOf: manifest)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["partial"] = false
        try JSONSerialization.data(withJSONObject: object).write(to: manifest, options: .atomic)

        let store = makeRecoveryStore()
        let inventory = try await store.inventory()
        XCTAssertEqual(inventory.installed, [installed])
        XCTAssertTrue(inventory.partials.isEmpty)
        _ = try await store.verifiedInstallation(at: installed.directory)
        try await store.discardPartial(offer)
        try await store.remove(installed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: installed.directory.path))
    }

    func test_inventory_sameSizeTamperingOnDisk_preventsOfflineSelection() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeRecoveryStore()
        let plan = try await store.prepare(offer)
        let installed = try await store.install(plan) { _ in }
        let receipt = try await store.verifiedInstallation(at: installed.directory.standardizedFileURL)
        XCTAssertEqual(receipt.receipt.plan, plan)
        let file = installed.directory.appending(component: "model.safetensors")
        var tampered = try Data(contentsOf: file)
        tampered[tampered.count - 1] ^= 1
        try tampered.write(to: file, options: .atomic)
        do {
            _ = try await store.verifiedInstallation(at: installed.directory)
            XCTFail("Accepted modified weights after inventory")
        } catch DeviceModelStoreError.integrity {}
        let offline = makeRecoveryStore()
        let inventory = try await offline.inventory()
        XCTAssertTrue(inventory.installed.isEmpty)
        XCTAssertEqual(inventory.partials, [plan])
        try await offline.reset()
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func test_remove_selectedDownload_clearsListAndRequiresSelectionAfterRestart() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "test.model-removal.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsManager(defaults: defaults, keychainManager: MockKeychainManager())
        XCTAssertFalse(settings.requiresModelSelection)
        let store = makeRecoveryStore()
        let plan = try await store.prepare(offer)
        _ = try await store.install(plan) { _ in }
        let manager = recoveryManager(store, settings: settings)
        let models = ModelsViewModel(
            fetchModelsUseCase: MockFetchModelsUseCase(),
            preferences: .make(settings: settings),
            manageDeviceModelsUseCase: ManageDeviceModelsUseCase(manager: manager)
        )
        await models.refreshAsync()
        let entry = try XCTUnwrap(models.deviceEntries.first { $0.offer == offer })
        models.send(.modelTapped(entry.model))
        XCTAssertEqual(models.selectedModelID, entry.id)

        models.send(.deviceModelAction(.remove, entry))
        let removal = try XCTUnwrap(manager.transfers[offer.repoID]?.task)
        await removal.value

        XCTAssertNil(models.selectedModelID)
        XCTAssertEqual(models.deviceEntries.first { $0.offer == offer }?.phase, .available)
        let restored = SettingsManager(defaults: defaults, keychainManager: MockKeychainManager())
        XCTAssertNil(restored.getSelectedModelId())
        XCTAssertTrue(restored.requiresModelSelection)
        restored.setSelectedModelId("server")
        XCTAssertFalse(settings.requiresModelSelection)
    }

    func test_remove_failedThenRetried_preservesDefaultAndLaterSelection() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = MockSettingsManager()
        let store = makeRecoveryStore()
        let plan = try await store.prepare(offer)
        _ = try await store.install(plan) { _ in }
        var firstAttempt = true
        let manager = recoveryManager(store, settings: settings) { _ in
            if firstAttempt {
                firstAttempt = false
                throw DeviceModelStoreError.busy
            }
        }
        await manager.refresh()
        let entry = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        settings.setSelectedModelId(entry.id)

        let failed = try XCTUnwrap(manager.send(.remove, for: entry))
        await failed.value
        XCTAssertEqual(settings.getSelectedModelId(), entry.id)
        let retry = try XCTUnwrap(manager.send(.remove, for: entry))
        settings.setSelectedModelId("server")
        await retry.value

        XCTAssertEqual(manager.entries.first { $0.offer == offer }?.phase, .available)
        XCTAssertEqual(settings.getSelectedModelId(), "server")
    }

    private var manifest: URL {
        DeviceModelDisk(root: root).repository(offer).appending(component: "state.json")
    }

    private func recoveryManager(
        _ store: DeviceModelStore,
        settings: SettingsManagerProtocol = MockSettingsManager(),
        unload: @escaping @MainActor (URL) async throws -> Void = { _ in }
    ) -> DeviceModelManager {
        let runtime = DeviceModelManager.Runtime(
            appleStatus: { ("Unavailable", 4_096) }, mlxUnavailableReason: { _ in nil },
            mlxCacheBudget: { _ in .max }, unload: unload, reset: {}
        )
        return DeviceModelManager(
            store: store, runtime: runtime, settingsManager: settings, notifications: NotificationCenter()
        ) { [offer] in [offer] }
    }
}
