//
//  DeviceModelPlan.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated extension DeviceModelOffer {
    var commit: String { revision.lowercased() }
}

nonisolated struct DeviceModelInventory: Equatable, Sendable {
    let installed: [DeviceModelInstallation]
    let partials: [DeviceModelPlan]
    let totalBytes: Int64
    var partialBytes: [String: Int64] = [:]
}

nonisolated struct DeviceModelInstallation: Equatable, Sendable {
    let plan: DeviceModelPlan
    let directory: URL
    var supportsArchitecture = true
    var supportsTools = false
    var context: DeviceModelContext?
}

nonisolated struct DeviceModelContext: Codable, Equatable, Sendable {
    let modelType: String
    let positions: Int
    let cacheBytesPerToken: Int
    var maxOutputTokens: Int?

    func window(cacheBudget: Int) -> Int? {
        guard positions > 0, cacheBytesPerToken > 0, cacheBudget >= cacheBytesPerToken else { return nil }
        return min(positions, cacheBudget / cacheBytesPerToken)
    }
}

nonisolated enum DeviceModelStoreError: String, LocalizedError, Equatable {
    case busy
    case invalidMetadata
    case unsupported
    case insufficientSpace
    case transfer
    case invalidRange
    case integrity
    case storage
    case differentRevision

    var errorDescription: String? {
        switch self {
        case .busy:
            String(localized: "A download for this model is already in progress.")
        case .invalidMetadata:
            String(localized: "Could not verify this model release. Check for an updated offer.")
        case .unsupported:
            String(localized: "This model configuration is not supported on this device.")
        case .insufficientSpace:
            String(localized: "Free up storage on this device and retry the download.")
        case .transfer:
            String(localized: "Could not download the model. Check your connection and retry.")
        case .invalidRange:
            String(localized: "The download could not resume safely. Retry to restart the affected file.")
        case .integrity:
            String(localized: "A model file failed verification. Retry the download.")
        case .storage:
            String(localized: "Could not access model storage. Check available space and retry.")
        case .differentRevision:
            String(localized: "Discard the previous partial download before downloading a different release.")
        }
    }
}

nonisolated struct DeviceModelPlan: Codable, Equatable, Sendable {
    enum FileDigest: Codable, Equatable, Sendable {
        case sha256(String)
        case gitBlob(String)
    }

    struct File: Codable, Equatable, Sendable {
        let name: String
        let size: Int64
        let digest: FileDigest

        var isWeight: Bool { name.hasSuffix(".safetensors") }

        func validate() throws {
            let limit = isWeight ? DeviceModelPlan.maximumBytes : DeviceModelPlan.assetLimits[name]
            guard let limit, size > 0, size <= limit else { throw DeviceModelStoreError.invalidMetadata }
            switch digest {
            case .sha256(let value):
                guard value.isHexDigest(length: 64) else { throw DeviceModelStoreError.invalidMetadata }
            case .gitBlob(let value):
                guard !isWeight, value.isHexDigest(length: 40) else { throw DeviceModelStoreError.invalidMetadata }
            }
        }
    }

    let offer: DeviceModelOffer
    let totalBytes: Int64
    let license: String
    let originalRepository: String
    let files: [File]
    // Optional on older plans. Installed models always use the verified files instead of this preview.
    var context: DeviceModelContext?

    static let indexName = "model.safetensors.index.json"
    private static let maximumBytes: Int64 = 3_500_000_000
    private static let assetLimits: [String: Int64] = [
        "config.json": 256_000,
        "tokenizer_config.json": 2_000_000,
        "tokenizer.json": 64_000_000,
        "chat_template.jinja": 512_000,
        "generation_config.json": 128_000,
        "special_tokens_map.json": 128_000,
        indexName: 4_000_000,
        "LICENSE": 256_000, "LICENSE.md": 256_000, "LICENSE.txt": 256_000,
        "NOTICE": 256_000, "NOTICE.md": 256_000, "NOTICE.txt": 256_000,
    ]

    init(offer: DeviceModelOffer, metadata: Data) throws {
        guard offer.isTrusted, metadata.count <= 1_000_000,
              let listing = try? JSONDecoder().decode(HubModelListing.self, from: metadata),
              listing.siblings.count <= 100 else {
            LogManager.warning("Model listing invalid or oversized bytes=\(metadata.count)")
            throw DeviceModelStoreError.invalidMetadata
        }
        guard listing.id == offer.repoID, listing.sha.lowercased() == offer.commit else {
            LogManager.warning("Model listing identity mismatch release=\(DeviceModelDownloadLog.release(offer))")
            throw DeviceModelStoreError.invalidMetadata
        }
        var names = Set<String>()
        var selected: [File] = []
        for item in listing.siblings {
            let name = item.rfilename
            guard name.utf8.count <= 128, name.wholeMatch(of: /[a-zA-Z0-9_.-]+/) != nil,
                  !name.contains(".."), name != ".", names.insert(name.lowercased()).inserted else {
                throw DeviceModelStoreError.invalidMetadata
            }
            guard Self.assetLimits[name] != nil || name.hasSuffix(".safetensors") else { continue }
            let digest: FileDigest
            if let lfs = item.lfs {
                digest = .sha256(lfs.sha256)
            } else if let blob = item.blobId {
                digest = .gitBlob(blob)
            } else {
                throw DeviceModelStoreError.invalidMetadata
            }
            let file = File(name: name, size: item.size, digest: digest)
            try file.validate()
            selected.append(file)
        }
        self.offer = offer
        if offer.isConversion {
            guard let source = listing.cardData.baseModel else { throw DeviceModelStoreError.invalidMetadata }
            originalRepository = source
        } else {
            originalRepository = offer.repoID
        }
        license = listing.cardData.license
        files = selected.sorted { $0.name < $1.name }
        totalBytes = selected.reduce(0) { $0 + $1.size }
        try validate()
    }

    var hasTrustedSource: Bool { offer.isTrusted && offer.matchesOriginal(originalRepository) }

    // Untrusted releases remain removable. Always validate paths before accessing files.
    func validate(recovering: Bool = false) throws {
        guard offer.hasValidFormat, DeviceModelOffer.isRepositoryID(originalRepository), recovering || hasTrustedSource,
              license.utf8.count <= 64,
              license.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9.+-]*/) != nil,
              files.count <= 24, totalBytes <= Self.maximumBytes else { throw DeviceModelStoreError.invalidMetadata }
        for file in files { try file.validate() }
        let names = Set(files.map(\.name))
        guard names.count == files.count, totalBytes == files.reduce(0, { $0 + $1.size }),
              names.isSuperset(of: ["config.json", "tokenizer_config.json", "tokenizer.json"]) else {
            throw DeviceModelStoreError.invalidMetadata
        }
        let weights = files.filter(\.isWeight).map(\.name).sorted()
        if weights == ["model.safetensors"] { return }
        guard (1...8).contains(weights.count), names.contains(Self.indexName) else {
            throw DeviceModelStoreError.invalidMetadata
        }
        for (index, name) in weights.enumerated() {
            guard name == String(format: "model-%05d-of-%05d.safetensors", index + 1, weights.count) else {
                throw DeviceModelStoreError.invalidMetadata
            }
        }
    }

    func validateConfiguration(_ data: Data) throws -> DeviceModelContext {
        guard let config = try? JSONDecoder().decode(DeviceModelConfiguration.self, from: data),
              let quantization = config.quantization, quantization.isSupported,
              config.quantizationConfig.map({ $0.isSupported && $0.groupSize == quantization.groupSize }) ?? true
        else {
            LogManager.warning("Invalid model config or quantization release=\(DeviceModelDownloadLog.release(offer))")
            throw DeviceModelStoreError.unsupported
        }
        if config.textConfig != nil {
            // A second set of attention dimensions could be interpreted by a different factory.
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let nested = root["text_config"] as? [String: Any],
                  DeviceModelDimensions.CodingKeys.allCases.allSatisfy({ key in
                      if key == .maxOutputTokens, nested[key.rawValue] == nil { return true }
                      guard let value = root[key.rawValue] else { return true }
                      return (value as? NSNumber)?.isEqual(nested[key.rawValue]) == true
                  }) else {
                LogManager.warning("Model nested dimensions conflict release=\(DeviceModelDownloadLog.release(offer))")
                throw DeviceModelStoreError.unsupported
            }
        }
        let dimensions = config.textConfig ?? (try? JSONDecoder().decode(DeviceModelDimensions.self, from: data))
        guard let dimensions, let context = dimensions.validatedContext(
            config: config, groupSize: quantization.groupSize
        ) else {
            LogManager.warning("Model dimensions out of bounds release=\(DeviceModelDownloadLog.release(offer))")
            throw DeviceModelStoreError.unsupported
        }
        return context
    }

    func validateTokenizer(_ data: Data) throws {
        guard let config = try? JSONDecoder().decode(DeviceTokenizerConfiguration.self, from: data),
              files.contains(where: { $0.name == "chat_template.jinja" })
                || config.chatTemplate?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            LogManager.warning("Model tokenizer or template invalid release=\(DeviceModelDownloadLog.release(offer))")
            throw DeviceModelStoreError.unsupported
        }
    }

    func weightMap(_ data: Data) throws -> [String: String] {
        guard let index = try? JSONDecoder().decode(DeviceModelWeightIndex.self, from: data),
              index.weightMap.count <= 32_768,
              Set(index.weightMap.values) == Set(files.filter(\.isWeight).map(\.name)) else {
            LogManager.warning("Model weight index invalid release=\(DeviceModelDownloadLog.release(offer))")
            throw DeviceModelStoreError.invalidMetadata
        }
        return index.weightMap
    }
}

private nonisolated struct HubModelCard: Decodable {
    let license: String
    let baseModel: String?

    enum CodingKeys: String, CodingKey {
        case license
        case baseModel = "base_model"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        license = try values.decode(String.self, forKey: .license)
        if let sources = try? values.decode([String].self, forKey: .baseModel) {
            baseModel = sources.count == 1 ? sources.first : nil
        } else {
            baseModel = try values.decodeIfPresent(String.self, forKey: .baseModel)
        }
    }
}

private nonisolated struct HubModelListing: Decodable {
    let id: String
    let sha: String
    let cardData: HubModelCard
    let siblings: [HubModelSibling]
}

private nonisolated struct HubModelSibling: Decodable {
    struct LargeFile: Decodable {
        let sha256: String
    }

    let rfilename: String
    let blobId: String?
    let size: Int64
    let lfs: LargeFile?
}

private nonisolated struct DeviceModelQuantization: Decodable {
    let bits: Int
    let groupSize: Int
    let mode: String?

    enum CodingKeys: String, CodingKey {
        case bits, mode
        case groupSize = "group_size"
    }

    var isSupported: Bool {
        bits == 4 && [32, 64, 128].contains(groupSize) && (mode == nil || mode == "affine")
    }
}

private nonisolated struct DeviceModelConfiguration: Decodable {
    let modelType: String
    let textConfig: DeviceModelDimensions?
    let maxOutputTokens: Int?
    let quantization: DeviceModelQuantization?
    let quantizationConfig: DeviceModelQuantization?

    enum CodingKeys: String, CodingKey {
        case modelType = "model_type"
        case textConfig = "text_config"
        case maxOutputTokens = "max_output_tokens"
        case quantization
        case quantizationConfig = "quantization_config"
    }
}

private nonisolated struct DeviceModelDimensions: Decodable {
    let hiddenSize: Int
    let intermediateSize: Int
    let numHiddenLayers: Int
    let numAttentionHeads: Int
    let numKeyValueHeads: Int
    let headDim: Int?
    let rmsNormEps: Float?
    let vocabSize: Int
    let maxPositionEmbeddings: Int
    let maxOutputTokens: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case hiddenSize = "hidden_size"
        case intermediateSize = "intermediate_size"
        case numHiddenLayers = "num_hidden_layers"
        case numAttentionHeads = "num_attention_heads"
        case numKeyValueHeads = "num_key_value_heads"
        case headDim = "head_dim"
        case rmsNormEps = "rms_norm_eps"
        case vocabSize = "vocab_size"
        case maxPositionEmbeddings = "max_position_embeddings"
        case maxOutputTokens = "max_output_tokens"
    }

    func validatedContext(config: DeviceModelConfiguration, groupSize: Int) -> DeviceModelContext? {
        let nested = config.textConfig != nil
        let output = maxOutputTokens ?? config.maxOutputTokens
        guard (1...3_072).contains(hiddenSize), (1...12_288).contains(intermediateSize),
              hiddenSize.isMultiple(of: groupSize), intermediateSize.isMultiple(of: groupSize),
              (1...40).contains(numHiddenLayers), (1...32).contains(numAttentionHeads),
              (1...numAttentionHeads).contains(numKeyValueHeads), numAttentionHeads.isMultiple(of: numKeyValueHeads),
              (1...262_144).contains(vocabSize), (1...262_144).contains(maxPositionEmbeddings),
              output.map({ (1...maxPositionEmbeddings).contains($0) }) ?? true,
              let width = headDim ?? (nested && hiddenSize.isMultiple(of: numAttentionHeads)
                  ? hiddenSize / numAttentionHeads : nil),
              let epsilon = rmsNormEps ?? (nested ? 1e-6 : nil),
              (1...256).contains(width), width.isMultiple(of: 8), epsilon.isFinite, epsilon > 0 else {
            return nil
        }
        // The attention projection can be wider than hidden_size. Bound the FP16 key/value cache separately.
        let projection = numAttentionHeads * width
        guard projection <= 4_096, projection.isMultiple(of: groupSize) else { return nil }
        // The FP16 storage width is fixed even on Intel Macs, where Swift's Float16 is unavailable.
        let bytesPerFP16 = 2
        return DeviceModelContext(
            modelType: config.modelType, positions: maxPositionEmbeddings,
            cacheBytesPerToken: 2 * bytesPerFP16 * numHiddenLayers * numKeyValueHeads * width,
            maxOutputTokens: output
        )
    }
}

private nonisolated struct DeviceTokenizerConfiguration: Decodable {
    let chatTemplate: String?

    enum CodingKeys: String, CodingKey {
        case chatTemplate = "chat_template"
    }
}

private nonisolated struct DeviceModelWeightIndex: Decodable {
    let weightMap: [String: String]

    enum CodingKeys: String, CodingKey {
        case weightMap = "weight_map"
    }
}

private nonisolated extension String {
    func isHexDigest(length: Int) -> Bool {
        utf8.count == length && utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
