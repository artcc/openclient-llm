//
//  DeviceModelOffer.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated struct DeviceModelOffer: Codable, Equatable, Sendable {
    enum ValidationIssue: String, Sendable {
        case invalidName
        case invalidRepositoryID
        case invalidRevision
        case invalidCapabilities
    }

    let name: String
    let repoID: String
    let revision: String
    var capabilities: [String]?

    var hasValidFormat: Bool { validationIssue == nil }

    var validationIssue: ValidationIssue? {
        guard name.utf8.count <= 128, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.rangeOfCharacter(from: .controlCharacters) == nil else { return .invalidName }
        guard Self.isRepositoryID(repoID) else { return .invalidRepositoryID }
        guard revision.utf8.count == 40, revision.wholeMatch(of: /[0-9a-fA-F]{40}/) != nil else {
            return .invalidRevision
        }

        if let capabilities {
            guard capabilities.count <= 16, capabilities.allSatisfy({
                !$0.isEmpty && $0.utf8.count <= 64 && $0.wholeMatch(of: /[a-zA-Z0-9_]+/) != nil
            }) else { return .invalidCapabilities }
        }
        return nil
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

    var isConversion: Bool { repoID.hasPrefix("mlx-community/") }

    private enum CodingKeys: String, CodingKey {
        case name
        case repoID = "repo_id"
        case revision
        case capabilities
    }
}
