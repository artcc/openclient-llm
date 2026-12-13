//
//  DeviceModelStoreTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import CryptoKit
import XCTest
@testable import openclient_llm

@MainActor
final class DeviceModelStoreTests: XCTestCase {
    private let root = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
    private let offer = DeviceModelOffer(
        name: "Synthetic", repoID: "Qwen/Qwen3-1.7B-MLX-4bit", revision: String(repeating: "a", count: 40)
    )

    func test_prepare_explicitRequest_onlyFetchesPinnedMetadataAndConfigurationOnce() async throws {
        let hub = SyntheticHub()
        let store = DeviceModelStore(root: root, transport: hub)
        let empty = try await store.inventory()
        let initial = await hub.requests
        XCTAssertTrue(initial.isEmpty)
        XCTAssertEqual(empty.totalBytes, 0)

        let plan = try await store.prepare(offer)
        let repeated = try await store.prepare(offer)
        let requests = await hub.requests
        XCTAssertEqual(plan, repeated)
        XCTAssertEqual(plan.license, "apache-2.0")
        XCTAssertEqual(plan.totalBytes, Fixture().files.values.reduce(0) { $0 + Int64($1.count) })
        XCTAssertEqual(requests.map(\.url.lastPathComponent), [offer.revision, "config.json", "tokenizer_config.json"])
        XCTAssertTrue(requests.allSatisfy { $0.url.pathComponents.contains(offer.revision) })
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func test_prepare_invalidListingOrUnsupportedConfiguration_rejectsBeforeTransfer() throws {
        let fixture = Fixture()
        let metadata = try fixture.metadata(offer)
        let replacement = DeviceModelOffer(
            name: offer.name, repoID: offer.repoID, revision: String(repeating: "b", count: 40)
        )
        XCTAssertThrowsError(try DeviceModelPlan(offer: replacement, metadata: metadata))
        let other = DeviceModelOffer(name: offer.name, repoID: "Qwen/Qwen3-4B-MLX-4bit", revision: offer.revision)
        XCTAssertThrowsError(try DeviceModelPlan(offer: other, metadata: metadata))
        let listing = try XCTUnwrap(String(data: metadata, encoding: .utf8))
        for replacement in ["../bad", "model-00001-of-00002.safetensors", "pytorch_model.bin"] {
            let json = listing.replacingOccurrences(of: "model.safetensors", with: replacement)
            XCTAssertThrowsError(try DeviceModelPlan(offer: offer, metadata: Data(json.utf8)))
        }
        let plan = try DeviceModelPlan(offer: offer, metadata: metadata)
        XCTAssertThrowsError(try plan.validateConfiguration(Fixture(bits: 8).configuration))
        XCTAssertThrowsError(try plan.validateTokenizer(Data("{}".utf8)))
        XCTAssertThrowsError(try plan.weightMap(Data(#"{"weight_map":{"w":"../wrong.safetensors"}}"#.utf8)))
    }

    func test_prepare_changedGitBlob_failsVerification() async throws {
        let hub = SyntheticHub(fault: .configuration)
        let store = DeviceModelStore(root: root, transport: hub)
        do {
            _ = try await store.prepare(offer)
            XCTFail("Accepted configuration with a different Git object ID")
        } catch DeviceModelStoreError.integrity {}
    }

    func test_prepare_compatibleConfigurations_acceptsPublishedAndPreviouslyUnknownSizes() async throws {
        for (size, hidden, intermediate, layers, heads, context) in [
            ("0.6B", 1_024, 3_072, 28, 16, 38_912),
            ("1.7B", 2_048, 6_144, 28, 16, 65_536),
            ("4B", 2_560, 9_728, 36, 32, 65_536),
            ("1.2B", 1_536, 5_120, 26, 16, 32_768),
        ] {
            let candidate = DeviceModelOffer(
                name: "Synthetic", repoID: "Qwen/Qwen3-\(size)-MLX-4bit", revision: offer.revision
            )
            let dimensions = """
            "hidden_size":\(hidden),"intermediate_size":\(intermediate),"num_hidden_layers":\(layers),
            "num_attention_heads":\(heads),"num_key_value_heads":8,"head_dim":128,"rms_norm_eps":1e-6,
            "vocab_size":151936,"max_position_embeddings":\(context)
            """
            let hub = SyntheticHub(fixture: Fixture(dimensions: dimensions))
            let plan = try await DeviceModelStore(root: root, transport: hub).prepare(candidate)
            XCTAssertEqual(plan.offer, candidate)
            XCTAssertEqual(plan.context?.positions, context)
            XCTAssertEqual(plan.context?.cacheBytesPerToken, 4 * layers * 8 * 128)
        }
    }

    func test_prepare_missingOrInvalidQwen3Dimensions_failsBeforeWeights() async throws {
        for (field, replacement) in [
            (#""head_dim":128,"#, ""),
            (#""rms_norm_eps":1e-6,"#, ""),
            (#""head_dim":128"#, #""head_dim":0"#),
            (#""head_dim":128"#, #""head_dim":512"#),
            (#""rms_norm_eps":1e-6"#, #""rms_norm_eps":0"#),
            (#""rms_norm_eps":1e-6"#, #""rms_norm_eps":-1e-6"#),
            (#""hidden_size":2048"#, #""hidden_size":2049"#),
            (#""num_attention_heads":16"#, #""num_attention_heads":15"#),
            (#""num_attention_heads":16"#, #""num_attention_heads":64"#),
            (#""num_key_value_heads":8"#, #""num_key_value_heads":17"#),
            (#""num_key_value_heads":8"#, #""num_key_value_heads":0"#),
            (#""max_position_embeddings":65536"#, #""max_position_embeddings":262145"#),
        ] {
            let dimensions = Fixture.qwen3Dimensions.replacingOccurrences(of: field, with: replacement)
            let hub = SyntheticHub(fixture: Fixture(dimensions: dimensions))
            let store = DeviceModelStore(root: root, transport: hub)
            do {
                _ = try await store.prepare(offer)
                XCTFail("Accepted invalid dimensions: \(field) → \(replacement)")
            } catch DeviceModelStoreError.unsupported {}
            let requests = await hub.requests
            XCTAssertEqual(requests.map(\.url.lastPathComponent), [offer.revision, "config.json"])
        }
    }

    func test_prepare_unsupportedArchitecture_rejectsBeforeFetchingTokenizerOrWeights() async throws {
        let hub = SyntheticHub(fixture: Fixture(modelType: "unknown_architecture"))
        let store = DeviceModelStore(root: root, transport: hub)
        do {
            _ = try await store.prepare(offer)
            XCTFail("Accepted an architecture without an MLX model factory")
        } catch DeviceModelStoreError.unsupported {}
        let requests = await hub.requests
        XCTAssertEqual(requests.map(\.url.lastPathComponent), [offer.revision, "config.json"])
    }

    func test_prepare_conflictingNestedDimensions_rejectsAmbiguousCacheSize() throws {
        let fixture = Fixture()
        let plan = try DeviceModelPlan(offer: offer, metadata: fixture.metadata(offer))
        let conflict = Fixture.qwen3Dimensions.replacingOccurrences(
            of: #""num_key_value_heads":8"#, with: #""num_key_value_heads":16"#
        )
        let mixed = Fixture(dimensions: "\(conflict),\"text_config\":{\(Fixture.qwen3Dimensions)}")
        XCTAssertThrowsError(try plan.validateConfiguration(mixed.configuration))
    }

    func test_install_indexedWeights_requiresQuantizedTensorsAcrossShards() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for quantized in [false, true] {
            let hub = SyntheticHub(fixture: Fixture(quantizedShards: quantized))
            let store = DeviceModelStore(root: root, transport: hub)
            let plan = try await store.prepare(offer)
            do {
                _ = try await store.install(plan) { _ in }
                XCTAssertTrue(quantized)
            } catch DeviceModelStoreError.integrity {
                XCTAssertFalse(quantized)
            }
            let inventory = try await store.inventory()
            XCTAssertEqual(inventory.installed.count, quantized ? 1 : 0)
            try await store.reset()
        }
    }

    func test_inventory_unsupportedConfigurations_keepOfflineFilesForRemovalOnly() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for fixture in [Fixture(modelType: "former_architecture"), Fixture(bits: 8)] {
            let disk = try writeInstallation(fixture)
            let store = DeviceModelStore(root: root, transport: SyntheticHub())
            let inventory = try await store.inventory()
            let installation = try XCTUnwrap(inventory.installed.first)
            XCTAssertFalse(installation.supportsArchitecture)
            let refreshed = try await store.inventory()
            XCTAssertEqual(refreshed, inventory)
            do {
                _ = try await store.verifiedInstallation(at: installation.directory)
                XCTFail("Accepted an incompatible installation")
            } catch DeviceModelStoreError.integrity {}
            XCTAssertEqual(try disk.snapshot(installation.plan).count, fixture.files.count)
            try await store.remove(installation)
            XCTAssertEqual(try disk.totalBytes(), 0)
        }
    }

    func test_inventory_previousSourcePolicy_canRemoveButCannotUseOrResume() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = try writeInstallation(Fixture(dimensions: Fixture.qwen3Dimensions + #","max_output_tokens":7500"#))
        let legacy = try await DeviceModelStore(root: root, transport: SyntheticHub()).inventory()
        XCTAssertEqual(legacy.installed.first?.context?.maxOutputTokens, 7_500)
        XCTAssertEqual(legacy.installed.first?.context?.positions, 65_536)
        let folder = disk.repository(offer)
        let receipt = try XCTUnwrap(disk.state(in: folder).installed)
        let encoded = try JSONEncoder().encode(receipt.plan)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["originalRepository"] = "personal/Other"
        let plan = try JSONDecoder().decode(DeviceModelPlan.self, from: JSONSerialization.data(withJSONObject: object))
        try disk.publish(.init(installed: .init(plan: plan, hashes: receipt.hashes)), in: folder)
        let store = DeviceModelStore(root: root, transport: SyntheticHub())
        let inventory = try await store.inventory()
        let installation = try XCTUnwrap(inventory.installed.first)
        XCTAssertFalse(installation.plan.hasTrustedSource)
        do {
            _ = try await store.verifiedInstallation(at: installation.directory)
            XCTFail("Accepted an untrusted source")
        } catch DeviceModelStoreError.integrity {}
        do {
            _ = try await store.install(plan) { _ in }
            XCTFail("Resumed against untrusted metadata")
        } catch DeviceModelStoreError.invalidMetadata {}
        try await store.remove(installation)
        XCTAssertEqual(try disk.totalBytes(), 0)
    }

    private func writeInstallation(_ fixture: Fixture) throws -> DeviceModelDisk {
        let plan = try DeviceModelPlan(offer: offer, metadata: fixture.metadata(offer))
        let disk = DeviceModelDisk(root: root)
        try disk.createRepository(offer)
        _ = try disk.partialSizes(plan)
        for (name, data) in fixture.files {
            try data.write(to: disk.directory(offer).appending(component: name))
        }
        let hashes = fixture.files.mapValues { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        try disk.publish(.init(installed: .init(plan: plan, hashes: hashes)), in: disk.repository(offer))
        return disk
    }
}

// MARK: - Installation and recovery

extension DeviceModelStoreTests {
    func test_install_insufficientSpace_doesNotStartWeights() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let hub = SyntheticHub()
        let store = DeviceModelStore(root: root, transport: hub, availableBytes: { _ in 0 })
        let plan = try await store.prepare(offer)
        do {
            _ = try await store.install(plan) { _ in }
            XCTFail("Expected storage check to fail")
        } catch DeviceModelStoreError.insufficientSpace {}
        let requests = await hub.requests
        XCTAssertFalse(requests.contains { $0.url.pathExtension == "safetensors" })
        let inventory = try await store.inventory()
        XCTAssertTrue(inventory.installed.isEmpty)
        XCTAssertTrue(inventory.partials.isEmpty)
    }

    func test_install_cancelAndRelaunch_resumesOnlyPinnedBytesAndRemovesOffline() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let started = expectation(description: "First bytes written")
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let paused = SyntheticHub(fault: .pause(started, gate.stream))
        let store = DeviceModelStore(root: root, transport: paused)
        let plan = try await store.prepare(offer)
        let transfer = Task { try await store.install(plan) { _ in } }
        await fulfillment(of: [started], timeout: 2)
        do {
            _ = try await store.install(plan) { _ in }
            XCTFail("Concurrent download accepted")
        } catch DeviceModelStoreError.busy {}
        transfer.cancel()
        do {
            _ = try await transfer.value
            XCTFail("Cancelled transfer became ready")
        } catch is CancellationError {}

        let hub = SyntheticHub()
        let restarted = DeviceModelStore(root: root, transport: hub)
        let interrupted = try await restarted.inventory()
        XCTAssertEqual(interrupted.partials, [plan])
        XCTAssertTrue(interrupted.installed.isEmpty)
        XCTAssertGreaterThan(interrupted.totalBytes, 16)
        let complete = expectation(description: "Absolute progress includes persisted bytes")
        let installation = try await restarted.install(plan) { bytes in
            if bytes == plan.totalBytes { complete.fulfill() }
        }
        await fulfillment(of: [complete], timeout: 1)
        let requests = await hub.requests
        let weight = try XCTUnwrap(requests.first { $0.url.pathExtension == "safetensors" })
        XCTAssertEqual(weight.offset, 16)
        XCTAssertTrue(weight.url.pathComponents.contains(offer.revision))

        let offline = SyntheticHub()
        let relaunched = DeviceModelStore(root: root, transport: offline)
        let inventory = try await relaunched.inventory()
        XCTAssertEqual(inventory.installed, [installation])
        XCTAssertTrue(inventory.partials.isEmpty)
        try await relaunched.remove(installation)
        let removed = try await relaunched.inventory()
        let offlineRequests = await offline.requests
        XCTAssertTrue(offlineRequests.isEmpty)
        XCTAssertEqual(removed.totalBytes, 0)
    }

    func test_install_corruptReplacement_preservesPreviousRevisionAndAllowsDiscard() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DeviceModelStore(root: root, transport: SyntheticHub())
        let plan = try await store.prepare(offer)
        let installed = try await store.install(plan) { _ in }
        let next = DeviceModelOffer(name: offer.name, repoID: offer.repoID, revision: String(repeating: "b", count: 40))
        let update = DeviceModelStore(root: root, transport: SyntheticHub(fault: .weight))
        let replacement = try await update.prepare(next)
        do {
            _ = try await update.install(replacement) { _ in }
            XCTFail("Published a corrupt weight file")
        } catch DeviceModelStoreError.integrity {}
        let inventory = try await update.inventory()
        XCTAssertEqual(inventory.installed, [installed])
        XCTAssertEqual(inventory.partials, [replacement])
        try await update.discardPartial(next)
        let discarded = try await update.inventory()
        XCTAssertEqual(discarded.installed, [installed])
        XCTAssertTrue(discarded.partials.isEmpty)
        XCTAssertLessThan(discarded.totalBytes, inventory.totalBytes)
    }

    func test_inventory_sameSizeTamperingOnDisk_preventsOfflineSelection() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DeviceModelStore(root: root, transport: SyntheticHub())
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
        let offline = DeviceModelStore(root: root, transport: SyntheticHub())
        let inventory = try await offline.inventory()
        XCTAssertTrue(inventory.installed.isEmpty)
        XCTAssertEqual(inventory.partials, [plan])
        try await offline.reset()
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func test_reset_transferInFlight_cancelsAndRejectsLatePublication() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let started = expectation(description: "Partial download")
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let hub = SyntheticHub(fault: .pause(started, gate.stream))
        let store = DeviceModelStore(root: root, transport: hub)
        let plan = try await store.prepare(offer)
        let task = Task { try await store.install(plan) { _ in } }
        await fulfillment(of: [started], timeout: 2)
        try await store.reset()
        gate.continuation.finish()
        do {
            _ = try await task.value
            XCTFail("Published after reset")
        } catch is CancellationError {}
        let inventory = try await store.inventory()
        XCTAssertEqual(inventory, DeviceModelInventory(installed: [], partials: [], totalBytes: 0))
    }

    func test_install_invalidResumeResponse_discardsOnlyUnsafeFileAndRestartsOnRetry() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = DeviceModelStore(root: root, transport: SyntheticHub(fault: .interruption))
        let plan = try await first.prepare(offer)
        do {
            _ = try await first.install(plan) { _ in }
            XCTFail("Expected interruption")
        } catch DeviceModelStoreError.transfer {}
        let hub = SyntheticHub(fault: .rejectRange)
        let resumed = DeviceModelStore(root: root, transport: hub)
        do {
            _ = try await resumed.install(plan) { _ in }
            XCTFail("Accepted invalid byte range")
        } catch DeviceModelStoreError.invalidRange {}
        let installation = try await resumed.install(plan) { _ in }
        let requests = await hub.requests
        XCTAssertEqual(requests.filter { $0.url.pathExtension == "safetensors" }.map(\.offset), [16, 0])
        XCTAssertFalse(requests.contains { $0.url.lastPathComponent == "config.json" })
        XCTAssertEqual(installation.plan, plan)
    }

    func test_prepare_nestedTextConfiguration_acceptsQwen35AtFourBits() async throws {
        let conversion = DeviceModelOffer(
            name: "Synthetic", repoID: "mlx-community/Qwen3.5-2B-4bit", revision: offer.revision
        )
        let store = DeviceModelStore(root: root, transport: SyntheticHub(fixture: Fixture(nested: true)))
        let plan = try await store.prepare(conversion)
        XCTAssertEqual(plan.offer, conversion)
        XCTAssertEqual(plan.context?.positions, 262_144)
        XCTAssertEqual(plan.context?.cacheBytesPerToken, 4 * 24 * 2 * 256)
        XCTAssertEqual(plan.originalRepository, "Qwen/Qwen3.5-2B")
        for source in ["personal/Qwen3.5-2B", "Qwen/Qwen3.5-2B-Base", "Qwen/Unrelated"] {
            let listing = try Fixture(nested: true).metadata(conversion, source: source)
            XCTAssertThrowsError(try DeviceModelPlan(offer: conversion, metadata: listing))
        }
    }
}

private struct Fixture: Sendable {
    static let qwen3Dimensions = """
    "hidden_size":2048,"intermediate_size":6144,"num_hidden_layers":28,"num_attention_heads":16,
    "num_key_value_heads":8,"head_dim":128,"rms_norm_eps":1e-6,"vocab_size":151936,"max_position_embeddings":65536
    """

    let configuration: Data
    let files: [String: Data]

    init(
        bits: Int = 4, nested: Bool = false, dimensions: String = Fixture.qwen3Dimensions,
        modelType: String = "qwen3", quantizedShards: Bool? = nil
    ) {
        let textDimensions = """
        "hidden_size":2048,"intermediate_size":6144,"num_hidden_layers":24,"num_attention_heads":8,
        "num_key_value_heads":2,"vocab_size":248320,"max_position_embeddings":262144
        """
        let profile = nested
            ? "\"model_type\":\"qwen3_5\",\"text_config\":{\(textDimensions)}"
            : "\"model_type\":\"\(modelType)\",\(dimensions)"
        configuration = Data("{\(profile),\"quantization\":{\"group_size\":128,\"bits\":\(bits)}}".utf8)
        func weights(_ key: String, _ type: String) -> Data {
            let header = Data(#"{"\#(key)":{"dtype":"\#(type)","shape":[1],"data_offsets":[0,4]}}"#.utf8)
            var size = UInt64(header.count).littleEndian
            return withUnsafeBytes(of: &size) { Data($0) } + header + Data(repeating: 1, count: 4)
        }
        var assets = [
            "config.json": configuration,
            "tokenizer.json": Data(#"{"model":{"type":"BPE"}}"#.utf8),
            "tokenizer_config.json": Data(#"{"chat_template":"{{ messages }}"}"#.utf8),
        ]
        if let quantizedShards {
            let first = "model-00001-of-00002.safetensors"
            let second = "model-00002-of-00002.safetensors"
            assets[first] = weights("a", "F32")
            assets[second] = weights("b", quantizedShards ? "U32" : "F32")
            assets[DeviceModelPlan.indexName] = Data(#"{"weight_map":{"a":"\#(first)","b":"\#(second)"}}"#.utf8)
        } else {
            assets["model.safetensors"] = weights("model.weight", "U32")
        }
        files = assets
    }

    func metadata(_ offer: DeviceModelOffer, source: String = "Qwen/Qwen3.5-2B") throws -> Data {
        let siblings = files.map { name, data -> [String: Any] in
            let object = Data("blob \(data.count)\u{0}".utf8) + data
            let blob = Insecure.SHA1.hash(data: object).map { String(format: "%02x", $0) }.joined()
            var item: [String: Any] = ["rfilename": name, "size": data.count, "blobId": blob]
            if name.hasSuffix(".safetensors") {
                item["lfs"] = ["sha256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()]
            }
            return item
        }
        return try JSONSerialization.data(withJSONObject: [
            "id": offer.repoID, "sha": offer.revision, "siblings": siblings,
            "cardData": ["license": "apache-2.0", "base_model": [source]],
        ])
    }
}

private actor SyntheticHub: DeviceModelTransport {
    enum Fault: Sendable {
        case configuration
        case weight
        case interruption
        case rejectRange
        case pause(XCTestExpectation, AsyncStream<Void>)
    }

    private let fixture: Fixture
    private let fault: Fault?
    private(set) var requests: [DeviceModelRequest] = []

    init(fixture: Fixture = Fixture(), fault: Fault? = nil) {
        self.fixture = fixture
        self.fault = fault
    }

    func fetch(
        _ request: DeviceModelRequest,
        to output: FileHandle?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> Data {
        requests.append(request)
        let name = request.url.lastPathComponent
        if request.size == nil {
            let repoID = request.url.pathComponents.dropFirst(3).prefix(2).joined(separator: "/")
            return try fixture.metadata(DeviceModelOffer(name: "Synthetic", repoID: repoID, revision: name))
        }
        guard var data = fixture.files[name] else { throw DeviceModelStoreError.transfer }
        switch (fault, name) {
        case (.configuration, "config.json"), (.weight, "model.safetensors"):
            data[data.count - 1] ^= 1
        case (.interruption, "model.safetensors"):
            try output?.write(contentsOf: data.prefix(16))
            throw DeviceModelStoreError.transfer
        case (.rejectRange, "model.safetensors") where request.offset > 0:
            throw DeviceModelStoreError.invalidRange
        case (.pause(let started, let gate), "model.safetensors"):
            try output?.write(contentsOf: data.prefix(16))
            started.fulfill()
            for await _ in gate { break }
            try Task.checkCancellation()
        default: break
        }
        guard let output else { return data }
        try output.write(contentsOf: data.dropFirst(Int(request.offset)))
        progress(request.limit)
        return Data()
    }
}
