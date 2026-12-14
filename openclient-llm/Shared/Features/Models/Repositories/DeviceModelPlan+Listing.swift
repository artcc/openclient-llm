//
//  DeviceModelPlan+Listing.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated extension DeviceModelPlan {
    struct Listing: Sendable {
        let offer: DeviceModelOffer
        let license: String?
        let baseModel: String?
        private let assets: [File]
        private let weights: [Sibling]

        var index: File? { assets.first { $0.name == indexName } }

        init(offer: DeviceModelOffer, metadata: Data) throws {
            guard offer.hasValidFormat, metadata.count <= 1_000_000,
                  let listing = try? JSONDecoder().decode(Response.self, from: metadata),
                  listing.id == offer.repoID, listing.sha.lowercased() == offer.commit else {
                LogManager.warning("Invalid model listing release=\(DeviceModelDownloadLog.release(offer))")
                throw DeviceModelStoreError.invalidMetadata
            }
            self.offer = offer
            license = listing.cardData?.license
            baseModel = listing.cardData?.baseModel
            var selected: [File] = []
            var candidates: [Sibling] = []
            var names = Set<String>()
            for item in listing.siblings {
                let name = item.rfilename
                if assetLimits[name] != nil {
                    guard names.insert(name).inserted else { throw DeviceModelStoreError.invalidMetadata }
                    selected.append(try item.file())
                } else if name.hasSuffix(".safetensors"), !name.contains("/") {
                    candidates.append(item)
                }
            }
            assets = selected
            weights = candidates
        }

        func selectedFiles(indexData: Data?) throws -> [File] {
            let selected: [Sibling]
            if let index {
                guard let indexData else { throw DeviceModelStoreError.invalidMetadata }
                try DeviceModelVerifier.verifyDigest(indexData, file: index, offer: offer)
                let names = Set(try DeviceModelPlan.decodeWeightMap(indexData).values)
                selected = weights.filter { names.contains($0.rfilename) }
                guard Set(selected.map(\.rfilename)) == names else { throw DeviceModelStoreError.invalidMetadata }
            } else {
                selected = Self.conventionalWeights(weights)
            }
            guard (1...64).contains(selected.count) else { throw DeviceModelStoreError.invalidMetadata }
            return (assets + (try selected.map { try $0.file() })).sorted { $0.name < $1.name }
        }

        // Match MLXLMCommon's package-internal automatic selection when there is no index.
        private static func conventionalWeights(_ files: [Sibling]) -> [Sibling] {
            for prefix in ["model", "weight"] {
                let matches = files.filter { $0.rfilename.hasPrefix(prefix) }
                if !matches.isEmpty { return matches }
            }
            return files
        }

        static func validateUnindexed(_ weights: [File]) throws {
            let names = Set(weights.map(\.name))
            for name in names {
                guard let match = name.wholeMatch(of: /(.*)-([0-9]{5})-of-([0-9]{5})\.safetensors/) else { continue }
                guard let count = Int(match.3), (1...weights.count).contains(count),
                      let number = Int(match.2), (1...count).contains(number) else {
                    throw DeviceModelStoreError.invalidMetadata
                }
                for part in 1...count {
                    let suffix = String(format: "-%05d-of-%05d.safetensors", part, count)
                    guard names.contains(String(match.1) + suffix) else { throw DeviceModelStoreError.invalidMetadata }
                }
            }
        }
    }
}

private nonisolated struct Response: Decodable {
    let id: String
    let sha: String
    let cardData: Card?
    let siblings: [Sibling]
}

private nonisolated struct Card: Decodable {
    let license: String?
    let baseModel: String?

    enum CodingKeys: String, CodingKey {
        case license
        case baseModel = "base_model"
    }

    init(from decoder: Decoder) throws {
        let values = try? decoder.container(keyedBy: CodingKeys.self)
        let labels = try? values?.decode([String].self, forKey: .license)
        let label = labels?.joined(separator: ", ") ?? (try? values?.decode(String.self, forKey: .license))
        let text = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        license = !text.isEmpty && text.utf8.count <= 256 && text.rangeOfCharacter(from: .controlCharacters) == nil
            ? text : nil
        if let sources = try? values?.decode([String].self, forKey: .baseModel) {
            baseModel = sources.count == 1 ? sources.first : nil
        } else {
            baseModel = try? values?.decode(String.self, forKey: .baseModel)
        }
    }
}

private nonisolated struct Sibling: Decodable, Sendable {
    struct LargeFile: Decodable, Sendable {
        let sha256: String
    }

    let rfilename: String
    let blobId: String?
    let size: Int64?
    let lfs: LargeFile?

    func file() throws -> DeviceModelPlan.File {
        guard let size else { throw DeviceModelStoreError.invalidMetadata }
        let digest: DeviceModelPlan.FileDigest
        if let lfs {
            digest = .sha256(lfs.sha256)
        } else if let blobId {
            digest = .gitBlob(blobId)
        } else {
            throw DeviceModelStoreError.invalidMetadata
        }
        let file = DeviceModelPlan.File(name: rfilename, size: size, digest: digest)
        try file.validate()
        return file
    }
}
