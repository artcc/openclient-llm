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
    let root = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
    let offer = DeviceModelOffer(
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
        XCTAssertThrowsError(try plan.validateConfiguration(Fixture(bits: 7).configuration))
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
            ("8B", 4_096, 14_336, 36, 32, 40_960),
            ("12B", 4_096, 14_336, 48, 64, 40_960),
            ("1.2B", 1_536, 5_120, 26, 16, 1_048_576),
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
            let bytesPerToken = 4 * layers * 8 * 128
            XCTAssertEqual(plan.context?.cacheBytesPerToken, bytesPerToken)
            XCTAssertEqual(plan.context?.window(cacheBudget: 8_192 * bytesPerToken + 151_936 * 4), 8_192)
            XCTAssertEqual(plan.context?.window(cacheBudget: .max), context)
        }
    }

    func test_prepare_largeVocabulary_reservesLogitsOncePerTurn() async throws {
        let dimensions = Fixture.qwen3Dimensions.replacingOccurrences(of: "151936", with: "524288")
        let hub = SyntheticHub(fixture: Fixture(dimensions: dimensions))
        let plan = try await DeviceModelStore(root: root, transport: hub).prepare(offer)
        let context = try XCTUnwrap(plan.context)
        let logits = 524_288 * 4
        let budget = logits + 8_192 * context.cacheBytesPerToken

        XCTAssertNil(context.window(cacheBudget: logits))
        XCTAssertEqual(context.window(cacheBudget: budget), 8_192)
        XCTAssertEqual(context.workingBytes(for: 8_192), budget)
        XCTAssertNil(context.workingBytes(for: .max))
    }

    func test_prepare_missingOrInvalidQwen3Dimensions_failsBeforeWeights() async throws {
        for (field, replacement) in [
            (#""head_dim":128,"#, ""),
            (#""rms_norm_eps":1e-6,"#, ""),
            (#""head_dim":128"#, #""head_dim":0"#),
            (#""head_dim":128"#, #""head_dim":-128"#),
            (#""head_dim":128"#, #""head_dim":134217728"#),
            (#""rms_norm_eps":1e-6"#, #""rms_norm_eps":0"#),
            (#""rms_norm_eps":1e-6"#, #""rms_norm_eps":-1e-6"#),
            (#""hidden_size":2048"#, #""hidden_size":0"#),
            (#""hidden_size":2048"#, #""hidden_size":-128"#),
            (#""hidden_size":2048"#, #""hidden_size":4097"#),
            (#""hidden_size":2048"#, #""hidden_size":2147483648"#),
            (#""intermediate_size":6144"#, #""intermediate_size":0"#),
            (#""intermediate_size":6144"#, #""intermediate_size":-128"#),
            (#""intermediate_size":6144"#, #""intermediate_size":14337"#),
            (#""intermediate_size":6144"#, #""intermediate_size":2147483648"#),
            (#""num_hidden_layers":28"#, #""num_hidden_layers":0"#),
            (#""num_hidden_layers":28"#, #""num_hidden_layers":-1"#),
            (#""num_hidden_layers":28"#, #""num_hidden_layers":\#(Int.max)"#),
            (#""num_attention_heads":16"#, #""num_attention_heads":15"#),
            (#""num_attention_heads":16"#, #""num_attention_heads":0"#),
            (#""num_attention_heads":16"#, #""num_attention_heads":16777216"#),
            (#""num_key_value_heads":8"#, #""num_key_value_heads":17"#),
            (#""num_key_value_heads":8"#, #""num_key_value_heads":0"#),
            (#""vocab_size":151936"#, #""vocab_size":0"#),
            (#""vocab_size":151936"#, #""vocab_size":-1"#),
            (#""vocab_size":151936"#, #""vocab_size":2147483648"#),
            (#""max_position_embeddings":65536"#, #""max_position_embeddings":0"#),
            (#""max_position_embeddings":65536"#, #""max_position_embeddings":-1"#),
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

    func test_validateConfiguration_supportedPrecisions_preserveContextBudget() throws {
        let fixture = Fixture()
        let plan = try DeviceModelPlan(offer: offer, metadata: fixture.metadata(offer))
        let expected = try plan.validateConfiguration(fixture.configuration)
        for bits in [1, 2, 3, 4, 5, 6, 8] {
            XCTAssertEqual(try plan.validateConfiguration(Fixture(bits: bits).configuration), expected)
        }
        for (mode, bits, size) in [("mxfp4", 4, 32), ("mxfp8", 8, 32), ("nvfp4", 4, 16)] {
            let config = """
            {"model_type":"qwen3",\(Fixture.qwen3Dimensions),
             "quantization":{"mode":"\(mode)","bits":\(bits),"group_size":\(size),
                             "lm_head":{"bits":8,"group_size":64},"model.embed_tokens":false}}
            """
            XCTAssertEqual(try plan.validateConfiguration(Data(config.utf8)), expected)
        }
    }

    func test_validateConfiguration_invalidQuantizationOrConflictingMirror_rejectsConfiguration() throws {
        let fixture = Fixture()
        let plan = try DeviceModelPlan(offer: offer, metadata: fixture.metadata(offer))
        let defaults = #"{"bits":4,"group_size":32}"#
        for fields in [
            #""quantization":{"mode":"affine","bits":4,"group_size":16}"#,
            #""quantization":{"mode":"nvfp4","bits":4,"group_size":32}"#,
            #""quantization":{"mode":"mxfp4","bits":8,"group_size":32}"#,
            #""quantization":{"mode":"mxfp8","bits":8,"group_size":64}"#,
            #""quantization":{"mode":"unknown","bits":4,"group_size":32}"#,
            #""quantization":{"bits":4,"group_size":32,"lm_head":{"bits":7,"group_size":64}}"#,
            #""quantization":\#(defaults),"quantization_config":{"bits":8,"group_size":32}"#,
            #""quantization":\#(defaults),"quantization_config":{"mode":"mxfp4","bits":4,"group_size":32}"#
        ] {
            let config = #"{"model_type":"qwen3",\#(Fixture.qwen3Dimensions),\#(fields)}"#
            XCTAssertThrowsError(try plan.validateConfiguration(Data(config.utf8)), fields)
        }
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
        for fixture in [Fixture(modelType: "former_architecture"), Fixture(bits: 7)] {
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
        XCTAssertEqual(interrupted.partialBytes[offer.repoID], Int64(Fixture().configuration.count + 16))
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

    func makeRecoveryStore(generation: Data? = nil, byteScales: Bool = false) -> DeviceModelStore {
        let transport = SyntheticHub(fixture: Fixture(generation: generation, byteScales: byteScales))
        return DeviceModelStore(root: root, transport: transport, availableBytes: { _ in .max })
    }

    func makeCompatibilityStore(_ customize: (inout [String: Data]) -> Void) -> DeviceModelStore {
        var fixture = Fixture()
        customize(&fixture.files)
        return DeviceModelStore(root: root, transport: SyntheticHub(fixture: fixture), availableBytes: { _ in .max })
    }

    func listingMetadata() throws -> Data {
        try Fixture().metadata(offer)
    }

    func makePausedStore(
        started: XCTestExpectation, gate: AsyncStream<Void>, availableBytes: @escaping @Sendable (URL) -> Int64
    ) -> DeviceModelStore {
        let transport = SyntheticHub(fault: .pause(started, gate))
        return DeviceModelStore(root: root, transport: transport, availableBytes: availableBytes)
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

    func test_prepare_conversionWithoutSuffix_checksActualQuantization() async throws {
        let conversion = DeviceModelOffer(
            name: "Synthetic", repoID: "mlx-community/Qwen3.5-2B", revision: offer.revision
        )
        let store = DeviceModelStore(root: root, transport: SyntheticHub(fixture: Fixture(bits: 8, nested: true)))
        let plan = try await store.prepare(conversion)
        XCTAssertEqual(plan.originalRepository, "Qwen/Qwen3.5-2B")
        XCTAssertThrowsError(try plan.validateConfiguration(Fixture(bits: 7, nested: true).configuration))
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
    }

    func test_prepare_conversionWithDifferentName_keepsOriginForAttributionOnly() throws {
        let conversion = DeviceModelOffer(
            name: "Synthetic", repoID: "mlx-community/Renamed", revision: offer.revision
        )
        let fixture = Fixture()
        let origin = "independent/Original"
        let metadata = try fixture.metadata(conversion, baseModel: origin)
        let plan = try DeviceModelPlan(offer: conversion, metadata: metadata)
        XCTAssertEqual(plan.originalRepository, origin)
        XCTAssertEqual(plan.offer, conversion)

        let unknownOrigins: [Any?] = [nil, [String](), [origin, "other/Model"], "../Original", 42]
        for value in unknownOrigins {
            let listing = try fixture.metadata(conversion, baseModel: value)
            let unattributed = try DeviceModelPlan(offer: conversion, metadata: listing)
            XCTAssertEqual(unattributed.originalRepository, conversion.repoID)
        }
    }
}

private typealias Fixture = SyntheticHub.Fixture
