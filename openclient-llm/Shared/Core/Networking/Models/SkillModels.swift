//
//  SkillModels.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated struct SkillInfo: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let description: String?
    let version: String?
    let updatedAt: String?
    let visibility: String
    let isPortable: Bool

    init(
        id: String,
        name: String,
        description: String? = nil,
        version: String? = nil,
        updatedAt: String? = nil,
        visibility: String = "public",
        isPortable: Bool = true
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.version = version
        self.updatedAt = updatedAt
        self.visibility = visibility
        self.isPortable = isPortable
    }
}

nonisolated struct SkillHubEntry: Decodable, Sendable {
    struct Source: Decodable, Sendable {
        let source: String?
    }

    let id: String
    let name: String
    let description: String?
    let version: String?
    let updatedAt: String?
    let visibility: String?
    let source: Source?
    let contentUrl: String?
    let downloadUrl: String?
}

nonisolated struct SkillHubPage: Decodable, Sendable {
    let skills: [SkillHubEntry]
    let count: Int
    let nextOffset: Int?

    private enum CodingKeys: String, CodingKey {
        case skills, count, nextOffset
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        count = try container.decode(Int.self, forKey: .count)
        // A missing cursor is a malformed page, not an explicit end of the catalog.
        nextOffset = try container.decode(Int?.self, forKey: .nextOffset)
        var entries = try container.nestedUnkeyedContainer(forKey: .skills)
        var page: [SkillHubEntry] = []
        while !entries.isAtEnd {
            guard page.count < SkillHubResource.pageSize else { throw SkillHubError.invalidResponse }
            page.append(try entries.decode(SkillHubEntry.self))
        }
        skills = page
    }
}
