//
//  APIClient+Skills.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - LiteLLM Skills

extension APIClient {
    func listSkills(limit: Int?, afterId: String?, beforeId: String?) async throws -> SkillsListResponse {
        LogManager.network("→ GET /v1/skills")
        var queryItems = [
            URLQueryItem(name: "beta", value: "true"),
            URLQueryItem(name: "custom_llm_provider", value: "litellm_proxy")
        ]
        if let limit {
            queryItems.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        if let afterId {
            queryItems.append(URLQueryItem(name: "after_id", value: afterId))
        }
        if let beforeId {
            queryItems.append(URLQueryItem(name: "before_id", value: beforeId))
        }
        let response: SkillsListResponse = try await request(
            endpoint: "v1/skills",
            method: .get,
            body: nil,
            queryItems: queryItems
        )
        LogManager.success("listSkills returned \(response.data.count) skills")
        return response
    }

    func createSkill(displayTitle: String?, file: MultipartFileData) async throws -> SkillInfo {
        LogManager.network("→ MULTIPART POST /v1/skills file=\(file.fileName)")
        var fields = ["custom_llm_provider": "litellm_proxy"]
        if let displayTitle, !displayTitle.isEmpty {
            fields["display_title"] = displayTitle
        }
        let skill: SkillInfo = try await multipartRequest(
            endpoint: "v1/skills",
            fields: fields,
            files: [file],
            queryItems: [URLQueryItem(name: "beta", value: "true")],
            timeoutInterval: 125
        )
        LogManager.success("createSkill id=\(skill.id)")
        return skill
    }

    func deleteSkill(skillId: String) async throws -> DeleteSkillResponse {
        LogManager.network("→ DELETE /v1/skills/\(skillId)")
        let response: DeleteSkillResponse = try await request(
            endpoint: "v1/skills/\(skillId)",
            method: .delete,
            body: nil
        )
        LogManager.success("deleteSkill id=\(response.id)")
        return response
    }
}
