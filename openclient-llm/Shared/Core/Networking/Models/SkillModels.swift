//
//  SkillModels.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - SkillInfo

nonisolated struct SkillInfo: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let displayTitle: String?
    let description: String?
    let latestVersion: String?
    let source: String?
    let type: String?
    let createdAt: String?
    let updatedAt: String?
    let searchScore: Double?

    var displayName: String {
        MCPDisplayText.sanitize(
            displayTitle ?? id,
            fallback: String(localized: "Skill"),
            maximumLength: 160
        )
    }

    var displayDescription: String? {
        description.map {
            MCPDisplayText.sanitize($0, fallback: displayName, maximumLength: 500)
        }
    }
}

// MARK: - Skills list response

nonisolated struct SkillsListResponse: Decodable, Sendable {
    let data: [SkillInfo]
    let nextPage: String?
    let hasMore: Bool

    init(data: [SkillInfo], nextPage: String? = nil, hasMore: Bool = false) {
        self.data = data
        self.nextPage = nextPage
        self.hasMore = hasMore
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self),
           let data = try? container.decode([SkillInfo].self, forKey: .data) {
            self.data = data
            nextPage = try container.decodeIfPresent(String.self, forKey: .nextPage)
            hasMore = (try? container.decode(Bool.self, forKey: .hasMore)) ?? false
            return
        }
        self.data = try [SkillInfo](from: decoder)
        nextPage = nil
        hasMore = false
    }

    private enum CodingKeys: String, CodingKey {
        case data
        case nextPage
        case hasMore
    }
}

// MARK: - Delete skill response

nonisolated struct DeleteSkillResponse: Decodable, Sendable {
    let id: String
    let type: String?
}

// MARK: - Skills container

/// One `container.skills` entry: `{"skill_id": "..."}`.
nonisolated struct SkillContainerEntry: Encodable, Sendable {
    let skillId: String

    enum CodingKeys: String, CodingKey {
        case skillId = "skill_id"
    }
}

/// LiteLLM `container` payload for `POST /chat/completions`:
/// `{"skills": [{"skill_id": "..."}]}`. The LiteLLM skills hook turns each entry into a
/// tool plus an injected SKILL.md system-prompt section server-side.
nonisolated struct SkillContainer: Encodable, Sendable {
    let skills: [SkillContainerEntry]

    init(skillIds: [String]) {
        skills = skillIds.map { SkillContainerEntry(skillId: $0) }
    }
}

// MARK: - Skill generated files

/// Files produced by the LiteLLM skills sandbox, attached to a completion as
/// `_litellm_generated_files`: `[{name, mime_type, content_base64}]`.
nonisolated struct SkillGeneratedFile: Decodable, Sendable {
    let name: String
    let mimeType: String?
    let contentBase64: String

    var data: Data? {
        Data(base64Encoded: contentBase64)
    }
}
