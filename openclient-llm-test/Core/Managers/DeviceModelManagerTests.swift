//
//  DeviceModelManagerTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import CryptoKit
import Observation
import XCTest
@testable import openclient_llm

@MainActor
final class DeviceModelManagerTests: XCTestCase {
    private let offer = DeviceModelOffer(
        name: "Compact", repoID: "Qwen/Qwen3-1.7B-MLX-4bit", revision: String(repeating: "a", count: 40)
    )
    private var offers: [DeviceModelOffer] = []
    private var appleReason: String?
    private var mlxReason: String?
    private var cacheBudget = Int.max
    private var unloaded: [URL] = []
    private var didReset = false
    private let notifications = NotificationCenter()

    func test_refresh_verifiedContext_usesModelLimitsWithinDeviceCapacity() async throws {
        var item = try installation(offer)
        item.context = DeviceModelContext(
            modelType: "synthetic", positions: 32_000, cacheBytesPerToken: 100_000, maxOutputTokens: 6_000
        )
        let manager = makeManager(Store(installed: [item]))
        cacheBudget = 0
        await manager.refresh()
        XCTAssertEqual(manager.readyModels.map(\.id), [LLMModel.appleDeviceID])
        XCTAssertEqual(manager.readyModels.first?.maxInputTokens, 4_096)
        XCTAssertNil(manager.readyModels.first?.maxOutputTokens)
        cacheBudget = 1_500_000_000
        await manager.refresh()
        XCTAssertEqual(manager.readyModels.last?.maxInputTokens, 15_000)
        XCTAssertEqual(manager.entries.last?.declaredContext?.positions, 32_000)
        cacheBudget = Int.max
        await manager.refresh()
        XCTAssertEqual(manager.readyModels.last?.maxInputTokens, 32_000)
        XCTAssertEqual(manager.readyModels.last?.maxOutputTokens, 6_000)
    }

    func test_beginUse_appleAvailabilityChanges_rechecksAndCountsConcurrentTurns() async {
        let manager = makeManager(Store())
        await manager.refresh()
        let apple = LLMModel.appleDeviceID

        XCTAssertTrue(manager.beginUse(apple))
        XCTAssertTrue(manager.beginUse(apple))
        manager.endUse(apple)
        XCTAssertTrue(manager.isInUse(apple))
        appleReason = "Disabled"

        XCTAssertFalse(manager.beginUse(apple))
        XCTAssertTrue(manager.readyModels.isEmpty)
        XCTAssertEqual(manager.entries.first?.unavailableReason, appleReason)
        manager.endUse(apple)
        XCTAssertFalse(manager.isInUse(apple))
        XCTAssertNil(manager.directory(for: apple))
    }

    func test_refresh_offlineInstalledModels_enforcesExclusiveUseAndRemoval() async throws {
        let other = DeviceModelOffer(
            name: "Another", repoID: "Qwen/Qwen3-4B-MLX-4bit", revision: offer.revision
        )
        let first = try installation(offer)
        let manager = makeManager(Store(installed: [first, try installation(other)]))
        appleReason = "Not available"
        let changed = XCTNSNotificationExpectation(
            name: .deviceModelsDidChange, object: nil, notificationCenter: notifications
        )
        await manager.refresh()
        await fulfillment(of: [changed], timeout: 1)
        let entry = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        let secondID = LLMModel.deviceID(repoID: other.repoID)

        XCTAssertEqual(manager.directory(for: entry.id), first.directory)
        XCTAssertTrue(manager.beginUse(entry.id))
        XCTAssertFalse(manager.beginUse(secondID))
        XCTAssertNil(manager.send(.remove, for: entry))
        manager.endUse(entry.id)

        let removing = try XCTUnwrap(manager.send(.remove, for: entry))
        XCTAssertFalse(manager.beginUse(entry.id))
        await removing.value
        XCTAssertEqual(unloaded, [first.directory])
        XCTAssertNil(manager.directory(for: entry.id))
        XCTAssertEqual(manager.readyModels.map(\.id), [secondID])
        mlxReason = "Memory pressure"
        XCTAssertFalse(manager.beginUse(secondID))
        XCTAssertNil(manager.directory(for: secondID))
    }

    func test_reloadOffers_capabilitiesRequireMatchingRevisionAndVerifiedTemplate() async throws {
        var item = try installation(offer)
        item.supportsTools = true
        let manager = makeManager(Store(installed: [item]))
        appleReason = "Disabled"
        offers = [offer]
        await manager.refresh()
        XCTAssertEqual(manager.readyModels.first?.capabilities, [.text])

        var updated = offer
        updated.capabilities = ["thinking", "vision", "functionCalling", "future", "functionCalling"]
        offers = [updated]
        notifications.post(name: .deviceModelOffersDidChange, object: nil)
        XCTAssertEqual(manager.readyModels.first?.capabilities, [.text, .thinking, .functionCalling])

        let unsupported = makeManager(Store(installed: [try installation(updated)]))
        await unsupported.refresh()
        XCTAssertEqual(unsupported.readyModels.first?.capabilities, [.text, .thinking])

        offers = [DeviceModelOffer(
            name: offer.name, repoID: offer.repoID, revision: String(repeating: "b", count: 40),
            capabilities: updated.capabilities
        )]
        manager.reloadOffers()
        XCTAssertEqual(manager.readyModels.first?.capabilities, [.text])
    }

    func test_reloadOffers_withdrawal_doesNotRestoreToolsFromOldReceipt() async throws {
        var original = offer
        original.capabilities = ["text", "functionCalling"]
        var item = try installation(original)
        item.supportsTools = true
        offers = [original]
        let manager = makeManager(Store(installed: [item]))
        await manager.refresh()
        XCTAssertEqual(manager.readyModels.last?.capabilities, [.text, .functionCalling])
        for catalog in [[offer], []] {
            offers = catalog
            manager.reloadOffers()
            XCTAssertEqual(manager.readyModels.last?.capabilities, [.text])
            XCTAssertEqual(manager.readyModels.last?.ownedBy, offer.repoID)
        }
    }

    func test_refresh_unsupportedInstallation_allowsRemovalButNotChat() async throws {
        var item = try installation(offer)
        item.supportsArchitecture = false
        let manager = makeManager(Store(installed: [item]))
        await manager.refresh()

        let entry = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        XCTAssertNotNil(entry.unavailableReason)
        XCTAssertNil(manager.directory(for: entry.id))
        XCTAssertFalse(manager.beginUse(entry.id))
        await manager.send(.remove, for: entry)?.value
        XCTAssertEqual(unloaded, [item.directory])
    }

    func test_send_prepareAndConfirm_requiresExplicitActionsAndDeduplicatesAcrossWindows() async throws {
        offers = [offer]
        let store = Store()
        let manager = makeManager(store)
        await manager.refresh()
        let available = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        let initialRequests = await store.prepared
        XCTAssertTrue(initialRequests.isEmpty)
        XCTAssertNil(manager.send(.install, for: available))

        let preparing = try XCTUnwrap(manager.send(.prepare, for: available))
        XCTAssertNil(manager.send(.prepare, for: available))
        await preparing.value
        let confirmation = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        XCTAssertEqual(confirmation.phase, .awaitingConfirmation)
        XCTAssertEqual(confirmation.plan?.license, "apache-2.0")
        XCTAssertNil(manager.directory(for: confirmation.id))

        let installing = try XCTUnwrap(manager.send(.install, for: confirmation))
        XCTAssertNil(manager.send(.install, for: confirmation))
        offers = []
        manager.reloadOffers()
        await installing.value

        let prepared = await store.prepared
        XCTAssertEqual(prepared, [offer])
        XCTAssertNotNil(manager.directory(for: confirmation.id))
        XCTAssertEqual(manager.readyModels.last?.displayName, offer.name)
    }

    func test_refresh_replacedPartial_neverResumesAgainstNewRevision() async throws {
        let partial = try installation(offer).plan
        let replacement = DeviceModelOffer(
            name: "Replacement", repoID: offer.repoID, revision: String(repeating: "b", count: 40)
        )
        offers = [replacement]
        let manager = makeManager(Store(partials: [partial]))
        await manager.refresh()

        let entry = try XCTUnwrap(manager.entries.first { $0.offer != nil })
        XCTAssertEqual(entry.offer, offer)
        XCTAssertEqual(entry.phase, .paused)
        XCTAssertNotNil(entry.unavailableReason)
        XCTAssertNil(manager.send(.install, for: entry))
        await manager.send(.discard, for: entry)?.value

        XCTAssertEqual(manager.entries.last?.offer, replacement)
        XCTAssertEqual(manager.entries.last?.phase, .available)
        XCTAssertNil(manager.send(.install, for: entry))
    }

    func test_reset_activeDownload_cancelsAndIgnoresLateCallbacks() async throws {
        let started = expectation(description: "Transfer started")
        let partial = try installation(offer).plan
        offers = [offer]
        let store = Store(partials: [partial], waitForCancellation: started)
        let manager = makeManager(store)
        await manager.refresh()
        let entry = try XCTUnwrap(manager.entries.first { $0.offer != nil })

        let downloading = try XCTUnwrap(manager.send(.install, for: entry))
        await fulfillment(of: [started], timeout: 1)
        let finished = expectation(description: "Reset finished")
        let resetting = Task {
            defer { finished.fulfill() }
            try await manager.reset()
        }
        await fulfillment(of: [finished], timeout: 1)
        await store.releaseTransfer()
        try await resetting.value
        await downloading.value
        await manager.refresh()

        XCTAssertTrue(downloading.isCancelled)
        XCTAssertTrue(didReset)
        XCTAssertEqual(manager.totalBytes, 0)
        XCTAssertEqual(manager.entries.last?.phase, .available)
        XCTAssertEqual(manager.readyModels.map(\.id), [LLMModel.appleDeviceID])
    }

    func test_send_pauseAndResume_keepsOriginalPlanAndMakesOnlyCompletedModelReady() async throws {
        let started = expectation(description: "Transfer started")
        let partial = try installation(offer).plan
        let store = Store(partials: [partial], waitForCancellation: started)
        let manager = makeManager(store)
        offers = [offer]
        await manager.refresh()
        let entry = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        let installing = try XCTUnwrap(manager.send(.install, for: entry))
        let updated = expectation(description: "Storage reflects resumed download")
        withObservationTracking { XCTAssertEqual(manager.totalBytes, 1) } onChange: { updated.fulfill() }
        await fulfillment(of: [started, updated], timeout: 1)
        XCTAssertEqual(manager.totalBytes, 25)

        let active = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        manager.send(.pause, for: active)
        await store.releaseTransfer()
        await installing.value

        let paused = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        XCTAssertEqual(paused.phase, .paused)
        XCTAssertEqual(paused.plan, partial)
        XCTAssertNil(manager.directory(for: entry.id))
        await manager.send(.install, for: paused)?.value
        XCTAssertNotNil(manager.directory(for: entry.id))
    }

    func test_send_discardAfterPublication_removesNewlyPublishedFiles() async throws {
        try await discardAfterPublication(.new)
    }

    func test_send_discardAfterReusingExistingInstallation_preservesPreviousFiles() async throws {
        try await discardAfterPublication(.preinstalled)
    }

    func test_send_discardAfterReplacement_preservesAnotherRevision() async throws {
        try await discardAfterPublication(.replaced)
    }

    private enum Publication { case new, preinstalled, replaced }

    private func discardAfterPublication(_ scenario: Publication) async throws {
        let root = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = DeviceModelStore(
            root: root, transport: SyntheticTransport(offer: offer), availableBytes: { _ in .max }
        )
        let published = expectation(description: "Install returned before the manager updates its inventory")
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let store = PublishingStore(storage: storage, published: published, gate: gate.stream)
        let manager = makeManager(store)
        offers = [offer]
        await manager.refresh()
        let available = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        await manager.send(.prepare, for: available)?.value
        let confirmation = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        let plan = try XCTUnwrap(confirmation.plan)
        if scenario == .preinstalled {
            _ = try await storage.install(plan) { _ in }
        }

        let installing = try XCTUnwrap(manager.send(.install, for: confirmation))
        let downloading = try XCTUnwrap(manager.entries.first { $0.offer == offer })
        await fulfillment(of: [published], timeout: 2)
        if scenario == .replaced {
            let other = DeviceModelOffer(
                name: offer.name, repoID: offer.repoID, revision: String(repeating: "b", count: 40)
            )
            let replacement = try await storage.prepare(other)
            _ = try await storage.install(replacement) { _ in }
        }
        let before = try await storage.inventory()
        XCTAssertEqual(before.installed.count, 1)
        XCTAssertNil(manager.directory(for: downloading.id))
        let discarding = try XCTUnwrap(manager.send(.discard, for: downloading))
        gate.continuation.finish()
        await installing.value
        await discarding.value

        let after = try await storage.inventory()
        XCTAssertTrue(after.partials.isEmpty)
        XCTAssertEqual(after.installed, scenario == .new ? [] : before.installed)
        XCTAssertEqual(after.totalBytes, scenario == .new ? 0 : before.totalBytes)
        XCTAssertEqual(manager.directory(for: downloading.id), after.installed.first?.directory)
    }

    func test_send_selectDuringServerLoad_keepsLocalDefaultAfterServerError() async throws {
        let manager = makeManager(Store())
        await manager.refresh()
        let apple = try XCTUnwrap(manager.readyModels.first)
        let settings = MockSettingsManager()
        let fetch = MockFetchModelsUseCase()
        fetch.result = .failure(APIError.serverUnreachable)
        let viewModel = ModelsViewModel(fetchModelsUseCase: fetch, settingsManager: settings, deviceModels: manager)

        viewModel.send(.modelTapped(apple))
        await viewModel.refreshAsync()
        viewModel.send(.modelCapabilitiesChanged(apple.id, [.vision], serverBaseURL: ""))

        XCTAssertEqual(settings.selectedModelId, apple.id)
        XCTAssertEqual(viewModel.selectedModelID, apple.id)
        XCTAssertTrue(settings.modelCapabilityOverrides.isEmpty)
        XCTAssertEqual(manager.readyModels, [apple])
    }

    private func makeManager(_ store: any DeviceModelStoring) -> DeviceModelManager {
        let runtime = DeviceModelManager.Runtime(
            appleStatus: { (self.appleReason, 4_096) },
            mlxUnavailableReason: { _ in self.mlxReason },
            mlxCacheBudget: { _ in self.cacheBudget },
            unload: { self.unloaded.append($0) },
            reset: { self.didReset = true }
        )
        return DeviceModelManager(store: store, runtime: runtime, settingsManager: MockSettingsManager(),
                                  notifications: notifications) { self.offers }
    }
}

private actor PublishingStore: DeviceModelStoring {
    let storage: DeviceModelStore
    let published: XCTestExpectation
    let gate: AsyncStream<Void>

    init(storage: DeviceModelStore, published: XCTestExpectation, gate: AsyncStream<Void>) {
        self.storage = storage
        self.published = published
        self.gate = gate
    }

    func inventory() async throws -> DeviceModelInventory { try await storage.inventory() }
    func prepare(_ offer: DeviceModelOffer) async throws -> DeviceModelPlan { try await storage.prepare(offer) }
    func discardPartial(_ offer: DeviceModelOffer) async throws { try await storage.discardPartial(offer) }
    func remove(_ installation: DeviceModelInstallation) async throws { try await storage.remove(installation) }
    func reset() async throws { try await storage.reset() }

    func install(
        _ plan: DeviceModelPlan, progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DeviceModelInstallation {
        let result = try await storage.install(plan, progress: progress)
        published.fulfill()
        for await _ in gate { break }
        return result
    }
}

private struct SyntheticTransport: DeviceModelTransport {
    let offer: DeviceModelOffer

    func fetch(
        _ request: DeviceModelRequest, to output: FileHandle?, progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> Data {
        let header = Data(#"{"weight":{"dtype":"U32","shape":[1],"data_offsets":[0,4]}}"#.utf8)
        let files = [
            "model.safetensors": withUnsafeBytes(of: UInt64(header.count).littleEndian) { Data($0) }
                + header + Data(repeating: 0, count: 4),
            "config.json": Data("""
            {"model_type":"qwen3","quantization":{"group_size":64,"bits":4},"head_dim":128,"rms_norm_eps":1e-6,
             "hidden_size":2048,"intermediate_size":6144,"num_hidden_layers":28,"num_attention_heads":16,
             "num_key_value_heads":8,"vocab_size":151936,"max_position_embeddings":40960}
            """.utf8),
            "tokenizer_config.json": Data(#"{"chat_template":"{{ messages }}"}"#.utf8),
            "tokenizer.json": Data(#"{"model":{"type":"BPE"}}"#.utf8)
        ]
        if request.size == nil {
            let siblings = files.map { name, bytes -> [String: Any] in
                let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
                return ["rfilename": name, "size": bytes.count, "lfs": ["sha256": digest]]
            }
            return try JSONSerialization.data(withJSONObject: [
                "id": offer.repoID, "sha": request.url.lastPathComponent,
                "cardData": ["license": "apache-2.0"], "siblings": siblings
            ])
        }
        guard let data = files[request.url.lastPathComponent] else { throw DeviceModelStoreError.transfer }
        guard let output else { return data }
        try output.write(contentsOf: data)
        return Data()
    }
}

private actor Store: DeviceModelStoring {
    private var installed: [DeviceModelInstallation]
    private var partials: [DeviceModelPlan]
    private var waitForCancellation: XCTestExpectation?
    private let gate = AsyncStream<Void>.makeStream()
    private(set) var prepared: [DeviceModelOffer] = []

    init(
        installed: [DeviceModelInstallation] = [],
        partials: [DeviceModelPlan] = [],
        waitForCancellation: XCTestExpectation? = nil
    ) {
        self.installed = installed
        self.partials = partials
        self.waitForCancellation = waitForCancellation
    }

    func inventory() -> DeviceModelInventory {
        DeviceModelInventory(
            installed: installed, partials: partials,
            totalBytes: installed.reduce(0) { $0 + $1.plan.totalBytes } + Int64(partials.count),
            partialBytes: Dictionary(uniqueKeysWithValues: partials.map { ($0.offer.repoID, 1) })
        )
    }

    func prepare(_ offer: DeviceModelOffer) throws -> DeviceModelPlan {
        prepared.append(offer)
        return try installation(offer).plan
    }

    func install(
        _ plan: DeviceModelPlan, progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DeviceModelInstallation {
        if let waitForCancellation {
            progress(25)
            waitForCancellation.fulfill()
            for await _ in gate.stream { break }
            progress(plan.totalBytes)
            try Task.checkCancellation()
        }
        let result = try installation(plan.offer)
        partials.removeAll()
        installed.append(result)
        return result
    }

    func releaseTransfer() {
        waitForCancellation = nil
        gate.continuation.finish()
    }

    func discardPartial(_ offer: DeviceModelOffer) {
        partials.removeAll { $0.offer == offer }
    }

    func remove(_ installation: DeviceModelInstallation) {
        installed.removeAll { $0 == installation }
    }

    func reset() {
        installed.removeAll()
        partials.removeAll()
    }
}

private func installation(_ offer: DeviceModelOffer) throws -> DeviceModelInstallation {
    let git = String(repeating: "a", count: 40)
    let sha = String(repeating: "b", count: 64)
    let metadata = """
    {"id":"\(offer.repoID)","sha":"\(offer.revision)","cardData":{"license":"apache-2.0"},"siblings":[
      {"rfilename":"config.json","blobId":"\(git)","size":10},
      {"rfilename":"tokenizer_config.json","blobId":"\(git)","size":10},
      {"rfilename":"tokenizer.json","blobId":"\(git)","size":10},
      {"rfilename":"model.safetensors","blobId":"\(git)","size":20,"lfs":{"sha256":"\(sha)"}}
    ]}
    """
    return DeviceModelInstallation(
        plan: try DeviceModelPlan(offer: offer, metadata: Data(metadata.utf8)),
        directory: URL(fileURLWithPath: "/fixture").appending(path: offer.repoID),
        context: .init(modelType: "synthetic", positions: 16_384, cacheBytesPerToken: 100_000, maxOutputTokens: nil)
    )
}
