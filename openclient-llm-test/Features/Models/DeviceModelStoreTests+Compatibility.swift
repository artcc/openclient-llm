//
//  DeviceModelStoreTests+Compatibility.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 14/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension DeviceModelStoreTests {
    func test_prepare_libraryDefaultsAndWideAttention_usesResolvedCacheCost() async throws {
        let fields = """
        "hidden_size":4096,"intermediate_size":14336,"num_hidden_layers":48,
        "num_attention_heads":64,"vocab_size":32000,"rms_norm_eps":1e-6,
        "quantization":{"bits":4,"group_size":64}
        """
        let llama = #"{"model_type":"llama",\#(fields),"max_position_embeddings":16384}"#
        let qwen = #"{"model_type":"qwen3",\#(fields),"num_key_value_heads":8,"head_dim":512}"#
        let first = makeCompatibilityStore { $0["config.json"] = Data(llama.utf8) }
        let second = makeCompatibilityStore { $0["config.json"] = Data(qwen.utf8) }
        let llamaPlan = try await first.prepare(offer)
        let qwenPlan = try await second.prepare(offer)

        XCTAssertEqual(llamaPlan.context?.cacheBytesPerToken, 4 * 48 * 64 * 64)
        XCTAssertEqual(qwenPlan.context?.cacheBytesPerToken, 4 * 48 * 8 * 512)
        XCTAssertEqual(qwenPlan.context?.positions, 32_768)
    }

    func test_validateConfiguration_unsafeHybridInputsOrUnsupportedRoPE_rejectsBeforeLoad() throws {
        let plan = try DeviceModelPlan(offer: offer, metadata: listingMetadata())
        let fields = """
        "hidden_size":2048,"num_hidden_layers":24,"num_attention_heads":8,"vocab_size":32000,
        "intermediate_size":6144,"max_position_embeddings":32768,"rms_norm_eps":1e-6
        """
        let llama = """
        {"model_type":"llama",\(fields),"rope_scaling":{"type":"dynamic","factor":2}}
        """
        XCTAssertThrowsError(try plan.validateConfiguration(Data(llama.utf8)))
        for invalid in [
            #""num_attention_heads":0"#, #""num_hidden_layers":9223372036854775807"#,
            #""linear_num_key_heads":0"#, #""linear_num_value_heads":17"#,
        ] {
            let config = #"{"model_type":"qwen3_5","text_config":{\#(invalid)}}"#
            XCTAssertThrowsError(try plan.validateConfiguration(Data(config.utf8)), invalid)
        }
    }

    func test_prepare_largeRepositoryAndOptionalLicense_ignoresUnrelatedAssets() throws {
        let metadata = try listingMetadata()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: metadata) as? [String: Any])
        var files = try XCTUnwrap(object["siblings"] as? [[String: Any]])
        files += (1...150).map { ["rfilename": "extras/\($0).safetensors"] }
        files.append(["rfilename": "other weights.safetensors"])
        object["siblings"] = files
        object["cardData"] = nil
        let missing = try DeviceModelPlan(offer: offer, metadata: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(missing.license)
        XCTAssertEqual(missing.files.count, 4)

        object["cardData"] = ["license": ["MIT", "Apache License 2.0"]]
        let multiple = try DeviceModelPlan(offer: offer, metadata: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(multiple.license, "MIT, Apache License 2.0")
        XCTAssertEqual(multiple.files, missing.files)
        XCTAssertEqual(multiple.totalBytes, missing.totalBytes)
    }

    func test_prepare_customShards_obeysSelectedFileLimitsAndRejectsCaseCollisions() async throws {
        for count in [64, 65] {
            let store = makeCompatibilityStore { files in
                let data = files.removeValue(forKey: "model.safetensors")
                for index in 1...count { files["chunk-\(index).safetensors"] = data }
            }
            do {
                let plan = try await store.prepare(offer)
                XCTAssertEqual(count, 64)
                XCTAssertEqual(plan.files.count(where: \.isWeight), count)
            } catch DeviceModelStoreError.invalidMetadata {
                XCTAssertEqual(count, 65)
            }
        }
        let collision = makeCompatibilityStore { files in
            files["custom.safetensors"] = files.removeValue(forKey: "model.safetensors")
            files["CUSTOM.safetensors"] = files["custom.safetensors"]
        }
        do {
            _ = try await collision.prepare(offer)
            XCTFail("Accepted colliding names")
        } catch DeviceModelStoreError.invalidMetadata {}
    }

    func test_install_indexedCustomFilename_skipsUnreferencedWeightsAndRecoversOffline() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeCompatibilityStore { files in
            files["custom.safetensors"] = files["model.safetensors"]
            files[DeviceModelPlan.indexName] = Data(#"{"weight_map":{"model.weight":"custom.safetensors"}}"#.utf8)
        }
        let plan = try await store.prepare(offer)
        XCTAssertEqual(plan.files.filter(\.isWeight).map(\.name), ["custom.safetensors"])
        let installed = try await store.install(plan) { _ in }
        let inventory = try await makeRecoveryStore().inventory()
        XCTAssertEqual(inventory.installed, [installed])
    }

    func test_prepare_indexReferencesMissingOrUnsafeFile_rejectsListing() async throws {
        for name in ["missing.safetensors", "../model.safetensors", "dir/model.safetensors", "config.json"] {
            let store = makeCompatibilityStore { files in
                files[DeviceModelPlan.indexName] = Data(#"{"weight_map":{"model.weight":"\#(name)"}}"#.utf8)
            }
            do {
                _ = try await store.prepare(offer)
                XCTFail("Accepted an invalid index")
            } catch DeviceModelStoreError.invalidMetadata {}
        }
    }

    func test_install_floatingWeightsWithWordPieceAndNamedTemplates_recoversOffline() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = makeCompatibilityStore { files in
            files["config.json"] = Data("""
            {"model_type":"llama","hidden_size":2048,"intermediate_size":6144,"num_hidden_layers":28,
             "num_attention_heads":16,"vocab_size":32000,"rms_norm_eps":1e-6,"max_position_embeddings":16384}
            """.utf8)
            let header = Data(#"{"model.weight":{"dtype":"F32","shape":[1],"data_offsets":[0,4]}}"#.utf8)
            files["model.safetensors"] = withUnsafeBytes(of: UInt64(header.count).littleEndian) { Data($0) }
                + header + Data(repeating: 0, count: 4)
            files["tokenizer_config.json"] = Data("""
            {"tokenizer_class":"BertTokenizerFast","chat_template":[{"name":"default","template":"{{ messages }}"}]}
            """.utf8)
            files["tokenizer.json"] = Data(#"{"model":{"type":"WordPiece","vocab":{"[UNK]":0}}}"#.utf8)
        }
        let plan = try await store.prepare(offer)
        XCTAssertEqual(plan.context?.cacheBytesPerToken, 8 * 28 * 16 * 128)
        let installed = try await store.install(plan) { _ in }
        let inventory = try await makeRecoveryStore().inventory()
        XCTAssertTrue(installed.supportsArchitecture)
        XCTAssertEqual(inventory.installed, [installed])
    }

    func test_install_invalidTokenizer_neverPublishesWeights() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for tokenizer in [
            #"{"model":{"type":"BPE","vocab":{"a":0}}}"#,
            #"{"model":{"vocab":{"a":0},"merges":[["a"]]}}"#,
            #"{"model":{"vocab":{"a":0},"merges":[]},"decoder":{"type":"Unknown"}}"#,
        ] {
            let store = makeCompatibilityStore { $0["tokenizer.json"] = Data(tokenizer.utf8) }
            let plan = try await store.prepare(offer)
            do {
                _ = try await store.install(plan) { _ in }
                XCTFail("Accepted a tokenizer that can trap in the SDK")
            } catch DeviceModelStoreError.unsupported {}
            let inventory = try await store.inventory()
            XCTAssertTrue(inventory.installed.isEmpty)
            try await store.reset()
        }
    }
}
