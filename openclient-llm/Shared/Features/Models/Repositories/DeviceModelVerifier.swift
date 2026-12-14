//
//  DeviceModelVerifier.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import CryptoKit
import Foundation
import MLXLLM
import MLXLMCommon

nonisolated enum DeviceModelVerifier {
    struct VerifiedFiles {
        var hashes: [String: String] = [:]
        var context: DeviceModelContext?
        var supported = true
        var matchesPrecision = false
    }

    private struct VerifiedFile {
        let hash: String
        let supported: Bool
        var context: DeviceModelContext?
        var tensors: [String: String] = [:]
    }

    static func verifyDigest(_ data: Data, file: DeviceModelPlan.File, offer: DeviceModelOffer) throws {
        guard data.count == file.size else { throw DeviceModelStoreError.integrity }
        var digest = Digest(file)
        digest.update(data)
        _ = try digest.verify(file, offer: offer)
    }

    @discardableResult
    static func verifyMetadata(
        _ data: Data, file: DeviceModelPlan.File, plan: DeviceModelPlan
    ) async throws -> DeviceModelContext? {
        try verifyDigest(data, file: file, offer: plan.offer)
        if file.name == "config.json" {
            let context = try plan.validateConfiguration(data)
            guard await supportsArchitecture(data, type: context.modelType, plan: plan) else {
                throw DeviceModelStoreError.unsupported
            }
            return context
        }
        try validate(data, file: file, plan: plan)
        return nil
    }

    static func supportsArchitecture(_ data: Data, type: String, plan: DeviceModelPlan) async -> Bool {
        let supported = await LLMTypeRegistry.shared.contains(type, configuration: data)
        if !supported {
            LogManager.warning("MLX registry rejected config release=\(DeviceModelDownloadLog.release(plan.offer))")
        }
        return supported
    }

    static func verifyFiles(
        _ plan: DeviceModelPlan, in directory: URL, expected: DeviceModelDisk.Receipt?
    ) throws -> VerifiedFiles {
        var files = VerifiedFiles()
        var tensors: [String: String] = [:]
        var weightMap: [String: String]?
        // Check the index before interpreting any shards, including after an interrupted download.
        let index = plan.files.filter { $0.name == DeviceModelPlan.indexName }
        for file in index + plan.files.filter({ $0.name != DeviceModelPlan.indexName }) {
            do {
                let result = try verify(file, in: directory, plan: plan, weightMap: weightMap)
                if let expected, result.hash != expected.hashes[file.name] {
                    throw DeviceModelStoreError.integrity
                }
                files.hashes[file.name] = result.hash
                if let context = result.context { files.context = context }
                guard result.tensors.count <= DeviceModelPlan.maximumTensors - tensors.count else {
                    throw DeviceModelStoreError.invalidMetadata
                }
                try tensors.merge(result.tensors) { _, _ in throw DeviceModelStoreError.integrity }
                files.supported = files.supported && result.supported
                if file.name == DeviceModelPlan.indexName {
                    weightMap = try plan.weightMap(Data(contentsOf: directory.appending(component: file.name)))
                }
            } catch let error as DeviceModelStoreError {
                try FileManager.default.removeItem(at: directory.appending(component: file.name))
                let asset = DeviceModelDownloadLog.asset(file)
                let release = DeviceModelDownloadLog.release(plan.offer)
                LogManager.warning("Model release=\(release) removed invalid asset=\(asset) reason=\(error.rawValue)")
                throw error
            }
        }
        let packed = tensors.values.contains("U32")
        let floating = tensors.values.contains { ["BF16", "F16", "F32"].contains($0) }
        files.matchesPrecision = files.context?.isQuantized == packed && (packed || floating)
        return files
    }

    private static func verify(
        _ file: DeviceModelPlan.File,
        in directory: URL,
        plan: DeviceModelPlan,
        weightMap: [String: String]?
    ) throws -> VerifiedFile {
        let url = directory.appending(component: file.name)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = Digest(file)
        var remaining = file.size
        while remaining > 0 {
            try Task.checkCancellation()
            try autoreleasepool {
                let count = min(Int(remaining), 2 * 1_024 * 1_024)
                guard let chunk = try handle.read(upToCount: count), !chunk.isEmpty else {
                    throw DeviceModelStoreError.integrity
                }
                digest.update(chunk)
                remaining -= Int64(chunk.count)
            }
        }
        let hash = try digest.verify(file, offer: plan.offer)
        if file.isWeight {
            try handle.seek(toOffset: 0)
            let tensors = try verifyWeights(handle, file: file, weightMap: weightMap)
            return VerifiedFile(hash: hash, supported: true, tensors: tensors)
        } else if ["config.json", "tokenizer_config.json", "chat_template.jinja"]
            .contains(file.name) {
            do {
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                if file.name == "config.json" {
                    var context = try plan.validateConfiguration(data)
                    let generation = try plan.files.first { $0.name == "generation_config.json" }.map {
                        try Data(contentsOf: directory.appending(component: $0.name))
                    }
                    guard let defaults = try? MLXGenerationDefaults(configuration: data, generation: generation),
                          defaults.outputLimit.map({ $0 > 0 }) ?? true else {
                        throw DeviceModelStoreError.unsupported
                    }
                    context.maxOutputTokens = defaults.outputLimit
                    return VerifiedFile(hash: hash, supported: true, context: context)
                }
                try validate(data, file: file, plan: plan)
            } catch DeviceModelStoreError.unsupported {
                return VerifiedFile(hash: hash, supported: false)
            }
        }
        return VerifiedFile(hash: hash, supported: true)
    }

    private static func validate(_ data: Data, file: DeviceModelPlan.File, plan: DeviceModelPlan) throws {
        switch file.name {
        case "tokenizer_config.json": try plan.validateTokenizer(data)
        case "chat_template.jinja":
            guard let template = String(data: data, encoding: .utf8),
                  !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw DeviceModelStoreError.unsupported
            }
        default: break
        }
    }

    private struct Digest {
        private var local = SHA256()
        private var git: Insecure.SHA1?

        init(_ file: DeviceModelPlan.File) {
            if case .gitBlob = file.digest {
                // SHA-1 is the Hub's Git object identifier, never the installed integrity digest.
                git = Insecure.SHA1()
                git?.update(data: Data("blob \(file.size)\u{0}".utf8))
            }
        }

        mutating func update(_ data: Data) {
            local.update(data: data)
            git?.update(data: data)
        }

        func verify(_ file: DeviceModelPlan.File, offer: DeviceModelOffer) throws -> String {
            let hash = local.finalize().map { String(format: "%02x", $0) }.joined()
            let matches: Bool
            switch file.digest {
            case .sha256(let expected):
                matches = hash == expected
            case .gitBlob(let expected):
                let blob = git?.finalize().map { String(format: "%02x", $0) }.joined()
                matches = blob == expected
            }
            guard matches else {
                let release = DeviceModelDownloadLog.release(offer)
                let asset = DeviceModelDownloadLog.asset(file)
                LogManager.warning("Model digest mismatch release=\(release) asset=\(asset)")
                throw DeviceModelStoreError.integrity
            }
            return hash
        }
    }

    private static func verifyWeights(
        _ handle: FileHandle,
        file: DeviceModelPlan.File,
        weightMap: [String: String]?
    ) throws -> [String: String] {
        guard let prefix = try handle.read(upToCount: 8), prefix.count == 8 else {
            throw DeviceModelStoreError.integrity
        }
        let length = prefix.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(as: UInt64.self)) }
        guard length > 0, length <= 8_000_000, Int64(length) + 8 < file.size,
              let data = try handle.read(upToCount: Int(length)), data.count == length,
              var tensors = try? JSONDecoder().decode([String: SafeTensorDescriptor].self, from: data) else {
            throw DeviceModelStoreError.integrity
        }
        tensors.removeValue(forKey: "__metadata__")
        guard (1...DeviceModelPlan.maximumTensors).contains(tensors.count) else {
            throw DeviceModelStoreError.integrity
        }
        if let weightMap {
            let indexed = weightMap.filter { $0.value == file.name }
            guard Set(indexed.keys) == Set(tensors.keys) else { throw DeviceModelStoreError.integrity }
        }
        let sections = try tensors.map { try $0.value.section(named: $0.key) }.sorted { $0.lowerBound < $1.lowerBound }
        var offset: Int64 = 0
        for section in sections {
            guard section.lowerBound == offset else { throw DeviceModelStoreError.integrity }
            offset = section.upperBound
        }
        guard offset == file.size - Int64(length) - 8 else { throw DeviceModelStoreError.integrity }
        return tensors.compactMapValues(\.dtype)
    }
}

private nonisolated struct SafeTensorDescriptor: Decodable {
    let dtype: String?
    let shape: [Int64]?
    let offsets: [Int64]?

    enum CodingKeys: String, CodingKey {
        case dtype, shape
        case offsets = "data_offsets"
    }

    func section(named name: String) throws -> Range<Int64> {
        // MXFP and NVFP store group scales as bytes; the packed weights are still U32.
        let widths: [String: Int64] = ["U32": 4, "I32": 4, "F32": 4, "BF16": 2, "F16": 2, "U8": 1]
        guard let dtype, var bytes = widths[dtype], let shape, shape.count <= 8,
              dtype != "U8" || name == "scales" || name.hasSuffix(".scales"),
              let offsets, offsets.count == 2, offsets[0] >= 0, offsets[1] > offsets[0] else {
            throw DeviceModelStoreError.integrity
        }
        let length = offsets[1] - offsets[0]
        for dimension in shape {
            guard dimension > 0, Int32(exactly: dimension) != nil, dimension <= length / bytes else {
                throw DeviceModelStoreError.integrity
            }
            bytes *= dimension
        }
        guard length == bytes else { throw DeviceModelStoreError.integrity }
        return offsets[0]..<offsets[1]
    }
}
