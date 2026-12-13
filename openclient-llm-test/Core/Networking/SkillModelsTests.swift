//
//  SkillModelsTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class SkillModelsTests: XCTestCase {
    func test_decodeSkillInfo_withLiteLLMPayload_returnsAllFields() throws {
        // Given
        let data = Data("""
        {
        "id":"litellm_skill_abc123",
        "created_at":"2026-12-01T10:00:00Z",
        "display_title":"PDF Summarizer",
        "latest_version":"1",
        "source":"custom",
        "type":"skill",
        "updated_at":"2026-12-02T10:00:00Z",
        "description":"Summarizes PDFs",
        "search_score":0.91
        }
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        // When
        let skill = try decoder.decode(SkillInfo.self, from: data)

        // Then
        XCTAssertEqual(skill.id, "litellm_skill_abc123")
        XCTAssertEqual(skill.displayTitle, "PDF Summarizer")
        XCTAssertEqual(skill.description, "Summarizes PDFs")
        XCTAssertEqual(skill.latestVersion, "1")
        XCTAssertEqual(skill.source, "custom")
        XCTAssertEqual(skill.createdAt, "2026-12-01T10:00:00Z")
        XCTAssertEqual(skill.updatedAt, "2026-12-02T10:00:00Z")
        XCTAssertEqual(skill.searchScore, 0.91)
        XCTAssertEqual(skill.displayName, "PDF Summarizer")
    }

    func test_decodeSkillInfo_withoutDisplayTitle_fallsBackToId() throws {
        // Given
        let data = Data("""
        {
        "id":"litellm_skill_abc123",
        "created_at":"2026-12-01T10:00:00Z",
        "source":"custom",
        "type":"skill",
        "updated_at":"2026-12-01T10:00:00Z"
        }
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        // When
        let skill = try decoder.decode(SkillInfo.self, from: data)

        // Then
        XCTAssertEqual(skill.displayName, "litellm_skill_abc123")
        XCTAssertNil(skill.description)
    }

    func test_decodeSkillsListResponse_withDataEnvelope_returnsSkillsAndPaging() throws {
        // Given
        let data = Data("""
        {
        "data":[{
        "id":"litellm_skill_a",
        "created_at":"2026-12-01T10:00:00Z",
        "source":"custom",
        "type":"skill",
        "updated_at":"2026-12-01T10:00:00Z"
        }],
        "next_page":"cursor-2",
        "has_more":true
        }
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        // When
        let response = try decoder.decode(SkillsListResponse.self, from: data)

        // Then
        XCTAssertEqual(response.data.map(\.id), ["litellm_skill_a"])
        XCTAssertEqual(response.nextPage, "cursor-2")
        XCTAssertTrue(response.hasMore)
    }

    func test_decodeSkillsListResponse_withBareArray_returnsSkills() throws {
        // Given
        let data = Data("""
        [{
        "id":"litellm_skill_a",
        "created_at":"2026-12-01T10:00:00Z",
        "source":"custom",
        "type":"skill",
        "updated_at":"2026-12-01T10:00:00Z"
        }]
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        // When
        let response = try decoder.decode(SkillsListResponse.self, from: data)

        // Then
        XCTAssertEqual(response.data.map(\.id), ["litellm_skill_a"])
        XCTAssertNil(response.nextPage)
        XCTAssertFalse(response.hasMore)
    }

    func test_decodeDeleteSkillResponse_returnsIdAndType() throws {
        // Given
        let data = Data("""
        {"id":"litellm_skill_a","type":"skill_deleted"}
        """.utf8)

        // When
        let response = try JSONDecoder().decode(DeleteSkillResponse.self, from: data)

        // Then
        XCTAssertEqual(response.id, "litellm_skill_a")
        XCTAssertEqual(response.type, "skill_deleted")
    }

    func test_decodeChatCompletionResponse_withGeneratedFiles_decodesUnderscoredKey() throws {
        // Given
        let data = Data("""
        {
        "id":"resp-1",
        "choices":[{"message":{"role":"assistant","content":"Done"},"finish_reason":"stop"}],
        "usage":null,
        "_litellm_generated_files":[{"name":"chart.png","mime_type":"image/png","content_base64":"AAEC"}]
        }
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        // When
        let response = try decoder.decode(ChatCompletionResponse.self, from: data)

        // Then
        let file = try XCTUnwrap(response.litellmGeneratedFiles?.first)
        XCTAssertEqual(file.name, "chart.png")
        XCTAssertEqual(file.mimeType, "image/png")
        XCTAssertEqual(file.contentBase64, "AAEC")
        XCTAssertEqual(file.data, Data(base64Encoded: "AAEC"))
    }

    func test_decodeChatCompletionStreamResponse_withGeneratedFiles_decodesUnderscoredKey() throws {
        // Given
        let data = Data("""
        {
        "id":"resp-1",
        "choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":null}],
        "usage":null,
        "_litellm_generated_files":[{"name":"report.pdf","mime_type":"application/pdf","content_base64":"AAEC"}]
        }
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        // When
        let chunk = try decoder.decode(ChatCompletionStreamResponse.self, from: data)

        // Then
        XCTAssertEqual(chunk.litellmGeneratedFiles?.first?.name, "report.pdf")
        XCTAssertEqual(chunk.choices.first?.delta.content, "hi")
    }

    func test_skillContainer_encodesSkillIdEntries() throws {
        // Given
        let container = SkillContainer(skillIds: ["litellm_skill_a", "litellm_skill_b"])

        // When
        let data = try JSONEncoder().encode(container)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        // Then
        let skills = try XCTUnwrap(payload["skills"] as? [[String: String]])
        XCTAssertEqual(skills.map { $0["skill_id"] }, ["litellm_skill_a", "litellm_skill_b"])
    }

    func test_agentCompletionAccumulator_chunkWithGeneratedFiles_carriesThemToCompletedResponse() throws {
        // Given
        var accumulator = AgentCompletionAccumulator()
        let fileChunk = ChatCompletionStreamResponse(
            id: "resp-1",
            choices: [.init(
                index: 0,
                delta: .init(
                    role: nil,
                    content: nil,
                    reasoningContent: nil,
                    images: nil,
                    toolCalls: nil
                ),
                finishReason: nil
            )],
            usage: nil,
            litellmGeneratedFiles: [
                SkillGeneratedFile(name: "chart.png", mimeType: "image/png", contentBase64: "AAEC")
            ]
        )
        _ = try accumulator.append(fileChunk)
        _ = try accumulator.append(ChatCompletionStreamResponse(
            id: "resp-1",
            choices: [.init(
                index: 0,
                delta: .init(
                    role: nil,
                    content: "Done",
                    reasoningContent: nil,
                    images: nil,
                    toolCalls: nil
                ),
                finishReason: "stop"
            )],
            usage: nil
        ))

        // When
        let response = try accumulator.completedResponse()

        // Then
        XCTAssertEqual(response.litellmGeneratedFiles?.first?.name, "chart.png")
        XCTAssertEqual(response.choices.first?.message.content, "Done")
    }
}
