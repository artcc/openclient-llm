//
//  SkillsRepository.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated protocol SkillsRepositoryProtocol: Sendable {
    func catalog() async throws -> [SkillInfo]
    func detail(name: String) async throws -> SkillInfo
    func preview(name: String) async throws -> String
    func archive(name: String) async throws -> Data
}

nonisolated struct SkillsRepository: SkillsRepositoryProtocol {
    private let apiClient: APIClient
    private static let maximumPages = 20
    private static let maximumRecords = maximumPages * SkillHubResource.pageSize

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    @concurrent
    func catalog() async throws -> [SkillInfo] {
        var skills: [SkillInfo] = []
        var identifiers = Set<String>()
        var names = Set<String>()
        var total: Int?
        for _ in 0..<Self.maximumPages {
            try Task.checkCancellation()
            let offset = skills.count
            let page: SkillHubPage = try await apiClient.skillHubJSON(.catalog(offset: offset))
            try Task.checkCancellation()
            guard (0...Self.maximumRecords).contains(page.count),
                  total == nil || total == page.count,
                  page.skills.count <= page.count - offset else { throw SkillHubError.invalidResponse }
            total = page.count
            for entry in page.skills {
                let skill = try Self.map(entry)
                guard identifiers.insert(skill.id).inserted, names.insert(skill.name).inserted else {
                    throw SkillHubError.invalidResponse
                }
                skills.append(skill)
            }
            try Task.checkCancellation()
            guard let next = page.nextOffset else {
                guard skills.count == page.count else { throw SkillHubError.invalidResponse }
                return skills
            }
            guard next > offset, next == skills.count, next < page.count else {
                throw SkillHubError.invalidResponse
            }
        }
        throw SkillHubError.invalidResponse
    }

    @concurrent
    func detail(name: String) async throws -> SkillInfo {
        let entry: SkillHubEntry = try await apiClient.skillHubJSON(.detail(name))
        try Task.checkCancellation()
        guard entry.name == name else { throw SkillHubError.accessDenied }
        return try Self.map(entry)
    }

    @concurrent
    func preview(name: String) async throws -> String {
        let data = try await apiClient.skillHubRequest(.preview(name))
        try Task.checkCancellation()
        guard let markdown = String(validating: data, as: UTF8.self), !markdown.utf8.contains(0),
              !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SkillHubError.invalidResponse
        }
        try Task.checkCancellation()
        return markdown
    }

    func archive(name: String) async throws -> Data {
        let data = try await apiClient.skillHubRequest(.archive(name))
        try Task.checkCancellation()
        guard data.starts(with: [0x50, 0x4B, 0x03, 0x04]) else { throw SkillHubError.invalidResponse }
        return data
    }

    private static func map(_ entry: SkillHubEntry) throws -> SkillInfo {
        let visibility = entry.visibility ?? "public"
        guard isValidIdentity(entry.id), isValidIdentity(entry.name),
              visibility == "public" || visibility == "private" else { throw SkillHubError.invalidResponse }

        // Links indicate managed content only. A reverse proxy may advertise a different host or prefix.
        let portable = SkillHubResource.isPortableName(entry.name)
            && (entry.source == nil || entry.source?.source == "archive")
            && hasManagedPath(entry.contentUrl, suffix: "/skill-hub/skills/\(entry.name)/content")
            && hasManagedPath(entry.downloadUrl, suffix: "/skill-hub/skills/\(entry.name)/archive")
        return SkillInfo(
            id: entry.id,
            name: entry.name,
            description: entry.description,
            version: entry.version,
            updatedAt: entry.updatedAt,
            visibility: visibility,
            isPortable: portable
        )
    }

    private static func hasManagedPath(_ link: String?, suffix: String) -> Bool {
        guard let link, let components = URLComponents(string: link, encodingInvalidCharacters: false),
              components.user == nil, components.password == nil,
              components.percentEncodedPath.hasSuffix(suffix) else { return false }
        if let scheme = components.scheme {
            return ["http", "https"].contains(scheme.lowercased()) && components.host?.isEmpty == false
        }
        return components.host == nil && components.percentEncodedPath.hasPrefix("/")
    }

    private static func isValidIdentity(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 256
            && value.rangeOfCharacter(from: .controlCharacters) == nil
            && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
