//
//  SyntheticHub.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 14/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import CryptoKit
import XCTest
@testable import openclient_llm

actor SyntheticHub: DeviceModelTransport {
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
        case (.pause(let started, let gate), "model.safetensors")
            where requests.count(where: { $0.url.lastPathComponent == name }) == 1:
            try output?.write(contentsOf: data.prefix(16))
            progress(16)
            started.fulfill()
            for await _ in gate { break }
            try Task.checkCancellation()
            data.removeFirst(16)
        default: break
        }
        guard let output else { return data }
        try output.write(contentsOf: data.dropFirst(Int(request.offset)))
        progress(request.limit)
        return Data()
    }
}

extension SyntheticHub {
    struct Fixture: Sendable {
        static let qwen3Dimensions = """
        "hidden_size":2048,"intermediate_size":6144,"num_hidden_layers":28,"num_attention_heads":16,
        "num_key_value_heads":8,"head_dim":128,"rms_norm_eps":1e-6,"vocab_size":151936,"max_position_embeddings":65536
        """

        let configuration: Data
        var files: [String: Data]

        init(
            bits: Int = 4, nested: Bool = false, dimensions: String = Fixture.qwen3Dimensions,
            modelType: String = "qwen3", quantizedShards: Bool? = nil, generation: Data? = nil, byteScales: Bool = false
        ) {
            let textDimensions = """
            "hidden_size":2048,"intermediate_size":6144,"num_hidden_layers":24,"num_attention_heads":8,
            "num_key_value_heads":2,"vocab_size":248320,"max_position_embeddings":262144
            """
            let profile = nested
                ? "\"model_type\":\"qwen3_5\",\"text_config\":{\(textDimensions)}"
                : "\"model_type\":\"\(modelType)\",\(dimensions)"
            let quantization = byteScales
                ? #"{"mode":"mxfp4","group_size":32,"bits":4}"#
                : #"{"group_size":128,"bits":\#(bits)}"#
            configuration = Data("{\(profile),\"quantization\":\(quantization)}".utf8)
            func weights(_ key: String, _ type: String) -> Data {
                let scales = byteScales ? #","model.scales":{"dtype":"U8","shape":[1],"data_offsets":[4,5]}"# : ""
                let header = Data(#"{"\#(key)":{"dtype":"\#(type)","shape":[1],"data_offsets":[0,4]}\#(scales)}"#.utf8)
                var size = UInt64(header.count).littleEndian
                return withUnsafeBytes(of: &size) { Data($0) } + header + Data(repeating: 1, count: byteScales ? 5 : 4)
            }
            var assets = [
                "config.json": configuration,
                "tokenizer.json": Data(#"{"model":{"type":"BPE","vocab":{"a":0},"merges":[]}}"#.utf8),
                "tokenizer_config.json": Data("""
                {"tokenizer_class":"Qwen2Tokenizer","chat_template":"{{ messages }}"}
                """.utf8),
            ]
            assets["generation_config.json"] = generation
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

        func metadata(_ offer: DeviceModelOffer, baseModel: Any? = ["Qwen/Qwen3.5-2B"]) throws -> Data {
            let siblings = files.map { name, data -> [String: Any] in
                let object = Data("blob \(data.count)\u{0}".utf8) + data
                let blob = Insecure.SHA1.hash(data: object).map { String(format: "%02x", $0) }.joined()
                var item: [String: Any] = ["rfilename": name, "size": data.count, "blobId": blob]
                if name.hasSuffix(".safetensors") {
                    item["lfs"] = ["sha256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()]
                }
                return item
            }
            var card: [String: Any] = ["license": "apache-2.0"]
            card["base_model"] = baseModel
            return try JSONSerialization.data(withJSONObject: [
                "id": offer.repoID, "sha": offer.revision, "siblings": siblings,
                "cardData": card,
            ])
        }
    }
}
