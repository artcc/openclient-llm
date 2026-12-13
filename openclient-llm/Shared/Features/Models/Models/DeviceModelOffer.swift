//
//  DeviceModelOffer.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import MLXLLM
import MLXLMCommon

nonisolated struct DeviceModelOffer: Codable, Equatable, Sendable {
    let name: String
    let repoID: String
    let revision: String
    var capabilities: [String]?

    var isTrusted: Bool {
        hasValidFormat && hasTrustedSource
    }

    var hasValidFormat: Bool {
        guard name.utf8.count <= 128, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.rangeOfCharacter(from: .controlCharacters) == nil,
              revision.utf8.count == 40, revision.wholeMatch(of: /[0-9a-fA-F]{40}/) != nil else { return false }

        if let capabilities {
            guard capabilities.count <= 16, capabilities.allSatisfy({
                !$0.isEmpty && $0.utf8.count <= 64 && $0.wholeMatch(of: /[a-zA-Z0-9_]+/) != nil
            }) else { return false }
        }
        return Self.isRepositoryID(repoID)
    }

    static func isRepositoryID(_ id: String) -> Bool {
        guard id.utf8.count <= 193, id.utf8.allSatisfy({ $0 < 128 }) else { return false }
        let components = id.split(separator: "/", omittingEmptySubsequences: false)
        return components.count == 2 && components.allSatisfy { component in
            component.wholeMatch(of: /[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,95}/) != nil &&
                !component.hasSuffix(".") && !component.hasSuffix("-") && !component.hasSuffix(".git") &&
                !component.contains("..") && !component.contains("--")
        }
    }

    // Trust is attached to publisher accounts, independently of the models in the remote catalog.
    private static let publishers: Set<Substring> = ["Qwen", "meta-llama", "google", "mistralai", "microsoft"]

    var hasTrustedSource: Bool {
        guard let repository = repoID.split(separator: "/").last, repository.hasSuffix("-4bit"),
              repository.lowercased().split(separator: "-").allSatisfy({
                  !["base", "adapter", "lora", "merge", "ft", "finetune"].contains($0)
              }) else { return false }
        if isConversion {
            // configuration(id:) synthesizes defaults for unknown IDs; contains checks actual membership.
            return LLMRegistry.shared.contains(id: repoID)
        }
        return Self.isFirstParty(repoID) && repository.lowercased().hasSuffix("-mlx-4bit")
    }

    var isConversion: Bool { repoID.hasPrefix("mlx-community/") }

    func matchesOriginal(_ source: String) -> Bool {
        guard isConversion else { return source == repoID }
        guard Self.isRepositoryID(source), Self.isFirstParty(source),
              let name = source.split(separator: "/").last else { return false }
        return repoID == "mlx-community/\(name)-4bit"
    }

    private static func isFirstParty(_ id: String) -> Bool {
        guard let owner = id.split(separator: "/").first else { return false }
        return publishers.contains(owner)
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case repoID = "repo_id"
        case revision
        case capabilities
    }
}
