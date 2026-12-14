//
//  DeviceModelPlan.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import Hub
import MLX
import MLXLLM
import MLXLMCommon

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
    // Older download plans lack this estimate. Installed models rebuild it from the verified configuration.
    var logitsBytes: Int?
    var isQuantized: Bool?

    func window(cacheBudget: Int) -> Int? {
        let logits = logitsBytes ?? 0
        guard positions > 0, cacheBytesPerToken > 0, logits >= 0, cacheBudget >= logits else { return nil }
        let tokens = (cacheBudget - logits) / cacheBytesPerToken
        return tokens > 0 ? min(positions, tokens) : nil
    }

    func workingBytes(for tokens: Int) -> Int? {
        guard tokens > 0, let limit = window(cacheBudget: .max), tokens <= limit else { return nil }
        return tokens * cacheBytesPerToken + (logitsBytes ?? 0)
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
            guard size > 0, name.utf8.count <= 255, !name.contains(".."),
                  name.wholeMatch(of: /[a-zA-Z0-9_.-]+/) != nil,
                  isWeight ? name != ".safetensors" : size <= (DeviceModelPlan.assetLimits[name] ?? 0) else {
                throw DeviceModelStoreError.invalidMetadata
            }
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
    let license: String?
    let originalRepository: String
    let files: [File]
    // Optional on older plans. Installed models always use the verified files instead of this preview.
    var context: DeviceModelContext?

    static let indexName = "model.safetensors.index.json"
    static let maximumTensors = 32_768
    static let assetLimits: [String: Int64] = [
        "config.json": 256_000,
        "tokenizer_config.json": 2_000_000,
        "tokenizer.json": 64_000_000,
        "chat_template.jinja": 512_000,
        "chat_template.json": 512_000,
        "generation_config.json": 128_000,
        "special_tokens_map.json": 128_000,
        indexName: 4_000_000,
        "LICENSE": 256_000, "LICENSE.md": 256_000, "LICENSE.txt": 256_000,
        "NOTICE": 256_000, "NOTICE.md": 256_000, "NOTICE.txt": 256_000,
    ]

    init(offer: DeviceModelOffer, metadata: Data) throws {
        try self.init(listing: Listing(offer: offer, metadata: metadata), indexData: nil)
    }

    init(listing: Listing, indexData: Data?) throws {
        offer = listing.offer
        if offer.isConversion, let source = listing.baseModel, DeviceModelOffer.isRepositoryID(source) {
            originalRepository = source
        } else {
            // Older receipts require a repository ID even when no distinct origin is known.
            originalRepository = offer.repoID
        }
        license = listing.license
        files = try listing.selectedFiles(indexData: indexData)
        totalBytes = try Self.byteCount(of: files)
        try validate()
    }

    private static func byteCount(of files: [File]) throws -> Int64 {
        try files.reduce(Int64.zero) { total, file in
            let (sum, overflow) = total.addingReportingOverflow(file.size)
            guard !overflow else { throw DeviceModelStoreError.invalidMetadata }
            return sum
        }
    }

    var hasTrustedSource: Bool {
        offer.hasValidFormat && (offer.isConversion || originalRepository == offer.repoID)
    }

    // Untrusted releases remain removable. Always validate paths before accessing files.
    func validate(recovering: Bool = false) throws {
        guard offer.hasValidFormat, DeviceModelOffer.isRepositoryID(originalRepository), recovering || hasTrustedSource,
              files.count <= 128 else { throw DeviceModelStoreError.invalidMetadata }
        for file in files { try file.validate() }
        let names = Set(files.map(\.name))
        guard Set(names.map { $0.lowercased() }).count == files.count, totalBytes == (try Self.byteCount(of: files)),
              names.isSuperset(of: ["config.json", "tokenizer.json"]),
              !names.isDisjoint(with: ["tokenizer_config.json", "chat_template.jinja", "chat_template.json"]) else {
            throw DeviceModelStoreError.invalidMetadata
        }
        let weights = files.filter(\.isWeight)
        guard (1...64).contains(weights.count) else {
            throw DeviceModelStoreError.invalidMetadata
        }
        if !names.contains(Self.indexName) {
            try Listing.validateUnindexed(weights)
        }
    }

    func validateConfiguration(_ data: Data) throws -> DeviceModelContext {
        guard let config = try? JSONDecoder().decode(DeviceModelConfiguration.self, from: data) else {
            LogManager.warning("Invalid model config or quantization release=\(DeviceModelDownloadLog.release(offer))")
            throw DeviceModelStoreError.unsupported
        }
        var textData = data
        if config.hasTextConfig {
            // A second set of attention dimensions could be interpreted by a different factory.
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let nested = root["text_config"] as? [String: Any],
                  DeviceModelDimensions.CodingKeys.allCases.allSatisfy({ key in
                      if key == .maxOutputTokens, nested[key.rawValue] == nil { return true }
                      guard let value = root[key.rawValue] else { return true }
                      return (value as? NSObject)?.isEqual(nested[key.rawValue]) == true
                  }), let encoded = try? JSONSerialization.data(withJSONObject: nested) else {
                LogManager.warning("Model nested dimensions conflict release=\(DeviceModelDownloadLog.release(offer))")
                throw DeviceModelStoreError.unsupported
            }
            textData = encoded
        }
        guard let dimensions = try? config.dimensions(root: data, text: textData),
              let context = dimensions.validatedContext(config: config) else {
            LogManager.warning("Model dimensions out of bounds release=\(DeviceModelDownloadLog.release(offer))")
            throw DeviceModelStoreError.unsupported
        }
        return context
    }

    func validateTokenizer(_ data: Data) throws {
        guard let config = try? JSONDecoder().decode(Config.self, from: data), config.dictionary() != nil,
              files.contains(where: { $0.name == "chat_template.jinja" || $0.name == "chat_template.json" })
                || DeviceModelTokenizer.hasTemplate(config) else {
            LogManager.warning("Model tokenizer or template invalid release=\(DeviceModelDownloadLog.release(offer))")
            throw DeviceModelStoreError.unsupported
        }
    }

    func weightMap(_ data: Data) throws -> [String: String] {
        let map = try Self.decodeWeightMap(data)
        guard Set(map.values) == Set(files.filter(\.isWeight).map(\.name)) else {
            LogManager.warning("Model weight index invalid release=\(DeviceModelDownloadLog.release(offer))")
            throw DeviceModelStoreError.invalidMetadata
        }
        return map
    }

    static func decodeWeightMap(_ data: Data) throws -> [String: String] {
        guard let index = try? JSONDecoder().decode(DeviceModelWeightIndex.self, from: data),
              (1...maximumTensors).contains(index.weightMap.count) else {
            throw DeviceModelStoreError.invalidMetadata
        }
        return index.weightMap
    }
}

private nonisolated extension BaseConfiguration.Quantization {
    // MLX checks these combinations when creating the quantized layers, after download.
    var isSupported: Bool {
        switch mode {
        case .affine: [1, 2, 3, 4, 5, 6, 8].contains(bits) && [32, 64, 128].contains(groupSize)
        case .mxfp4: bits == 4 && groupSize == 32
        case .mxfp8: bits == 8 && groupSize == 32
        case .nvfp4: bits == 4 && groupSize == 16
        @unknown default: false
        }
    }
}

private nonisolated struct DeviceModelConfiguration: Decodable {
    let modelType: String
    let hasTextConfig: Bool
    let maxOutputTokens: Int?
    let groupSize: Int?
    let usesFP32: Bool

    enum CodingKeys: String, CodingKey {
        case textConfig = "text_config"
        case maxOutputTokens = "max_output_tokens"
        case quantizationConfig = "quantization_config"
        case dtype
        case torchDtype = "torch_dtype"
    }

    init(from decoder: Decoder) throws {
        let base = try BaseConfiguration(from: decoder)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let mirror = try values.decodeIfPresent(BaseConfiguration.Quantization.self, forKey: .quantizationConfig)
        if let layers = base.perLayerQuantization, let quantization = layers.quantization {
            guard quantization.isSupported, mirror.map({ $0.asTuple == quantization.asTuple }) ?? true else {
                throw DeviceModelStoreError.unsupported
            }
            for option in layers.perLayerQuantization.values {
                guard case .quantize(let layer) = option else { continue }
                guard layer.isSupported else { throw DeviceModelStoreError.unsupported }
            }
            // A per-layer override does not impose its group size on unrelated projections.
            groupSize = quantization.groupSize
        } else {
            guard mirror == nil else { throw DeviceModelStoreError.unsupported }
            groupSize = nil
        }
        modelType = base.modelType
        hasTextConfig = values.contains(.textConfig) && (try? values.decodeNil(forKey: .textConfig)) == false
        maxOutputTokens = try values.decodeIfPresent(Int.self, forKey: .maxOutputTokens)
        let dtype = try values.decodeIfPresent(String.self, forKey: .dtype)
            ?? values.decodeIfPresent(String.self, forKey: .torchDtype)
        usesFP32 = dtype == "float32" || (dtype == nil && groupSize == nil)
    }

    func dimensions(root: Data, text: Data) throws -> DeviceModelDimensions {
        let decoder = JSONDecoder()
        let resolved: Data
        // The registry identifies factories but does not decode their configurations. Round-trip public
        // SDK configurations to obtain their defaults without constructing a model or allocating weights.
        switch modelType {
        case "qwen3":
            let config = try decoder.decode(Qwen3Configuration.self, from: root)
            try config.validateModelConfiguration()
            resolved = try JSONEncoder().encode(config)
        case "llama", "mistral":
            let config = try decoder.decode(LlamaConfiguration.self, from: root)
            resolved = try JSONEncoder().encode(config)
        case "qwen3_5", "qwen3_5_moe", "qwen3_8", "qwen3_8_moe", "qwen3_5_text", "qwen3_8_text":
            let source = modelType.hasSuffix("_text") ? root : text
            let inputs = try decoder.decode(DeviceModelTextInputs.self, from: source)
            // The SDK divides by heads and allocates a layer schedule while decoding. Each layer
            // needs at least one tensor in the bounded set of SafeTensors headers.
            guard inputs.heads.map({ $0 > 0 }) ?? true,
                  inputs.layers.map({ (1...DeviceModelPlan.maximumTensors).contains($0) }) ?? true else {
                throw DeviceModelStoreError.unsupported
            }
            let config = try decoder.decode(Qwen35TextConfiguration.self, from: source)
            try Self.validateLinearAttention(config)
            resolved = try JSONEncoder().encode(config)
        default:
            resolved = text
        }
        var dimensions = try decoder.decode(DeviceModelDimensions.self, from: resolved)
        if hasTextConfig {
            dimensions.maxOutputTokens = try decoder.decode(DeviceModelTextInputs.self, from: text).maxOutputTokens
        }
        return dimensions
    }

    private static func validateLinearAttention(_ config: Qwen35TextConfiguration) throws {
        let dimensions = [config.linearNumKeyHeads, config.linearNumValueHeads, config.linearKeyHeadDim,
                          config.linearValueHeadDim, config.linearConvKernelDim]
        guard dimensions.allSatisfy({ $0 > 0 && Int32(exactly: $0) != nil }),
              config.linearNumValueHeads.isMultiple(of: config.linearNumKeyHeads) else {
            throw DeviceModelStoreError.unsupported
        }
        let keys = config.linearNumKeyHeads * config.linearKeyHeadDim
        let values = config.linearNumValueHeads * config.linearValueHeadDim
        guard keys <= (Int(Int32.max) - values) / 2 else {
            throw DeviceModelStoreError.unsupported
        }
    }
}

private nonisolated struct DeviceModelTextInputs: Decodable {
    let heads: Int?
    let layers: Int?
    let maxOutputTokens: Int?

    enum CodingKeys: String, CodingKey {
        case heads = "num_attention_heads"
        case layers = "num_hidden_layers"
        case maxOutputTokens = "max_output_tokens"
    }
}

private nonisolated struct DeviceModelDimensions: Decodable {
    let hiddenSize: Int
    let intermediateSize: Int?
    let numHiddenLayers: Int
    let numAttentionHeads: Int
    let numKeyValueHeads: Int?
    let headDim: Int?
    let rmsNormEps: Float?
    // MLX represents tensor dimensions, including the embedding row count, as Int32.
    let vocabSize: Int32
    let maxPositionEmbeddings: Int
    var maxOutputTokens: Int?
    let ropeScaling: [String: StringOrNumber]?
    let ropeTheta: Float?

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
        case ropeScaling = "rope_scaling"
        case ropeTheta = "rope_theta"
    }

    func validatedContext(config: DeviceModelConfiguration) -> DeviceModelContext? {
        let groupSize = config.groupSize ?? 1
        func isAlignedDimension(_ size: Int) -> Bool {
            size > 0 && Int32(exactly: size) != nil && size.isMultiple(of: groupSize)
        }

        let kvHeads = numKeyValueHeads ?? numAttentionHeads
        let output = maxOutputTokens ?? config.maxOutputTokens
        guard isAlignedDimension(hiddenSize), intermediateSize.map(isAlignedDimension) ?? true,
              numHiddenLayers > 0, numAttentionHeads > 0, kvHeads > 0, numAttentionHeads.isMultiple(of: kvHeads),
              vocabSize > 0, maxPositionEmbeddings > 0,
              output.map({ (1...maxPositionEmbeddings).contains($0) }) ?? true,
              let width = headDim ?? (hiddenSize.isMultiple(of: numAttentionHeads)
                  ? hiddenSize / numAttentionHeads : nil),
              width > 0, width.isMultiple(of: 2), numAttentionHeads <= Int(Int32.max) / width,
              rmsNormEps.map({ $0.isFinite && $0 > 0 }) ?? true,
              ropeTheta.map({ $0.isFinite && $0 > 0 }) ?? true,
              (try? validateRoPEConfiguration(ropeScaling)) != nil else {
            return nil
        }
        // The attention projection can be wider than hidden_size.
        let projection = numAttentionHeads * width
        guard projection.isMultiple(of: groupSize) else { return nil }
        let bytesPerLayer = 2 * (config.usesFP32 ? 4 : 2) * kvHeads * width
        let (cacheBytesPerToken, overflow) = numHiddenLayers.multipliedReportingOverflow(by: bytesPerLayer)
        guard !overflow else { return nil }
        return DeviceModelContext(
            modelType: config.modelType, positions: maxPositionEmbeddings,
            cacheBytesPerToken: cacheBytesPerToken,
            maxOutputTokens: output, logitsBytes: Int(vocabSize) * MemoryLayout<Float>.size,
            isQuantized: config.groupSize != nil
        )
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
