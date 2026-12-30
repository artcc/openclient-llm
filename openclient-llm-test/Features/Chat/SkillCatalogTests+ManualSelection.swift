//
//  SkillCatalogTests+ManualSelection.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 30/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension SkillCatalogTests {
    func test_selectSkill_repeatedSlashSelections_preserveOrderAndOnlyConsumeConfirmedPrefixes() async throws {
        let reviewer = await enableBothSkills()
        let chat = try makeChat()

        chat.editComposerText("/rev")
        chat.selectSkill(reviewer, replacingPrefix: "/rev")
        XCTAssertEqual(chat.composerText, "")
        chat.editComposerText("/exa  Review /literal")
        chat.selectSkill(skill, replacingPrefix: "/exa")
        chat.selectSkill(reviewer)

        XCTAssertEqual(chat.selectedSkills, [reviewer, skill])
        XCTAssertEqual(chat.composerText, "  Review /literal")
        chat.editComposerText("/rev Keep this")
        chat.selectSkill(reviewer, replacingPrefix: "/rev")
        XCTAssertEqual(chat.selectedSkills, [reviewer, skill])
        XCTAssertEqual(chat.composerText, "/rev Keep this")
        let downloads = await hub.downloads
        XCTAssertEqual(downloads, 0)
    }

    func test_removeSkill_duringPreparation_cancelsSendAndKeepsOtherSelection() async throws {
        let reviewer = await enableBothSkills()
        let chat = try makeChat()
        chat.selectSkill(reviewer)
        chat.selectSkill(skill)
        chat.send(.sendTapped)
        let preparation = try XCTUnwrap(chat.skillPreparation)

        chat.removeSkill(reviewer)
        await preparation.value

        XCTAssertTrue(preparation.isCancelled)
        XCTAssertFalse(chat.isPreparingSkill)
        XCTAssertEqual(chat.composerText, "Review")
        XCTAssertEqual(chat.selectedSkills, [skill])
        XCTAssertTrue(stream.receivedMessages.isEmpty)
        chat.selectSkill(reviewer)
        XCTAssertEqual(chat.selectedSkills, [skill, reviewer])
    }

    func test_select_sameResourcePathInTwoSkills_readsEachPackageIndependently() async throws {
        let reviewer = await enableBothSkills()
        let run = try XCTUnwrap(catalog.makeRun(chatID: UUID(), authorized: { true }))

        try await run.select([reviewer, skill])
        let reviewNote = try await run.read(skill: reviewer.name, path: "note.md")
        let exampleNote = try await run.read(skill: skill.name, path: "note.md")

        XCTAssertEqual(run.manual.map(\.name), [reviewer.name, skill.name])
        XCTAssertEqual(reviewNote, "Reviewer note")
        XCTAssertEqual(exampleNote, "Original")
        let downloads = await hub.downloads
        XCTAssertEqual(downloads, 2)
    }

    func test_select_secondDownloadFails_doesNotPublishPartialActivation() async throws {
        let reviewer = await enableBothSkills()
        let run = try XCTUnwrap(catalog.makeRun(chatID: UUID(), authorized: { true }))
        await hub.failNextDownload(of: reviewer)

        do {
            try await run.select([skill, reviewer])
            XCTFail("Accepted an incomplete selection")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
        }

        XCTAssertTrue(run.manual.isEmpty)
        XCTAssertEqual(try run.manualSuffix(supportsTools: true), "")
    }

    func test_send_withoutFunctionCalling_deliversOnceAndKeepsHistoryLiteral() async throws {
        let reviewer = await enableBothSkills()
        let chat = try makeChat()
        chat.selectSkill(reviewer)
        chat.editComposerText("/exa  Review this")
        chat.selectSkill(skill, replacingPrefix: "/exa")
        chat.selectSkill(reviewer)
        XCTAssertEqual(chat.composerText, "  Review this")

        await send(chat)

        XCTAssertTrue(chat.selectedSkills.isEmpty)
        let request = try XCTUnwrap(stream.receivedMessages.first)
        let user = try XCTUnwrap(request.last)
        XCTAssertEqual(user.role, .user)
        let first = try XCTUnwrap(user.content.range(of: "Reviewer instructions"))
        let second = try XCTUnwrap(user.content.range(of: "Private instructions"))
        XCTAssertLessThan(first.lowerBound, second.lowerBound)
        XCTAssertFalse(user.content.contains("note.md"))
        XCTAssertFalse(user.content.contains("checklist.md"))
        XCTAssertEqual(save.savedConversations.last?.messages.first?.content, "Review this")

        chat.send(.regenerateLastResponse)
        await chat.streamTask?.value
        XCTAssertEqual(stream.receivedMessages.last?.last?.content, "Review this")
        chat.send(.inputChanged("/example"))
        await send(chat)
        XCTAssertEqual(stream.receivedMessages.last?.last?.content, "/example")
        XCTAssertEqual(stream.receivedMessages.count, 3)
        XCTAssertEqual(agent.executeCallCount, 0)
        let saved = try XCTUnwrap(String(data: JSONEncoder().encode(save.savedConversations), encoding: .utf8))
        for text in ["Reviewer instructions", "Private instructions"] {
            XCTAssertEqual(user.content.components(separatedBy: text).count, 2)
            XCTAssertFalse(request.dropLast().contains { $0.content.contains(text) })
            XCTAssertFalse(stream.receivedMessages.dropFirst().joined().contains { $0.content.contains(text) })
            XCTAssertFalse(saved.contains(text))
        }
        let downloads = await hub.downloads
        XCTAssertEqual(downloads, 2)
    }

    func test_send_privateAgent_exposesManualResourcesOnlyForSelectedTurn() async throws {
        let reviewer = await enableBothSkills()
        let chat = try makeChat(model: LLMModel(id: "model", capabilities: [.functionCalling]), isPrivate: true)
        chat.selectSkill(skill)
        chat.selectSkill(reviewer)

        await send(chat)

        XCTAssertTrue(chat.selectedSkills.isEmpty)
        XCTAssertTrue(agent.receivedToolNames.contains("read_skill_resource"))
        XCTAssertTrue(agent.receivedToolNames.contains("search_skills"))
        XCTAssertFalse(agent.receivedToolNames.contains("save_memory"))
        let state = try XCTUnwrap(agent.receivedToolContext?.toolRegistry.skillState)
        let tool = SkillTool(operation: .read, state: state)
        XCTAssertNotNil(tool.request(arguments: #"{"skill":"example","path":"note.md"}"#))
        XCTAssertNotNil(tool.request(arguments: #"{"skill":"reviewer","path":"checklist.md"}"#))
        XCTAssertNil(tool.request(arguments: #"{"skill":"example","path":"checklist.md"}"#))
        let request = try XCTUnwrap(agent.receivedMessages.first?.last?.content)
        let material = ["Private instructions", "Reviewer instructions", "note.md", "checklist.md"]
        for text in material { XCTAssertTrue(request.contains(text)) }
        XCTAssertFalse(request.contains("Reviewer note"))

        chat.send(.inputChanged("Again"))
        await send(chat)
        XCTAssertEqual(agent.executeCallCount, 2)
        XCTAssertFalse(agent.receivedToolNames.contains("read_skill_resource"))
        let followUp = try XCTUnwrap(agent.receivedMessages.last)
        for text in material { XCTAssertFalse(followUp.contains { $0.content.contains(text) }) }
        XCTAssertTrue(save.savedConversations.isEmpty)
    }

    func test_send_secondDownloadFails_keepsDraftAndBothSelectionsForRetry() async throws {
        let reviewer = await enableBothSkills()
        let chat = try makeChat()
        chat.selectSkill(skill)
        chat.selectSkill(reviewer)
        await hub.failNextDownload(of: reviewer)

        await send(chat)

        guard case .loaded(let state) = chat.state else { return XCTFail("Missing chat") }
        XCTAssertNotNil(state.errorMessage)
        XCTAssertTrue(state.messages.isEmpty)
        XCTAssertEqual(chat.composerText, "Review")
        XCTAssertEqual(chat.selectedSkills, [skill, reviewer])
        XCTAssertTrue(stream.receivedMessages.isEmpty)
        XCTAssertTrue(save.savedConversations.isEmpty)
        let downloads = await hub.downloads
        XCTAssertEqual(downloads, 2)

        await send(chat)
        XCTAssertEqual(stream.receivedMessages.count, 1)
        let message = try XCTUnwrap(stream.receivedMessages.first?.last?.content)
        XCTAssertTrue(message.contains("Private instructions"))
        XCTAssertTrue(message.contains("Reviewer instructions"))
        XCTAssertTrue(chat.selectedSkills.isEmpty)
    }

    func test_send_secondSkillRevoked_abortsSendAndRetainsOnlyValidSelection() async throws {
        let reviewer = await enableBothSkills()
        let chat = try makeChat()
        chat.selectSkill(skill)
        chat.selectSkill(reviewer)
        await hub.update(entries: [skill])

        await send(chat)

        XCTAssertFalse(catalog.isEnabled(reviewer))
        XCTAssertFalse(chat.isPreparingSkill)
        XCTAssertEqual(chat.selectedSkills, [skill])
        XCTAssertEqual(chat.composerText, "Review")
        XCTAssertTrue(stream.receivedMessages.isEmpty)
        XCTAssertTrue(save.savedConversations.isEmpty)
        let downloads = await hub.downloads
        XCTAssertEqual(downloads, 1)
    }

    func test_send_combinedInstructionsExceedWindow_preservesDraftUntilOneIsRemoved() async throws {
        let instructions = String(repeating: "Read this. ", count: 160)
        await hub.replaceDocument("---\nname: example\ndescription: Read examples\n---\n\(instructions)")
        let reviewer = await enableBothSkills(instructions: instructions)
        let chat = try makeChat(model: LLMModel(id: "small", maxInputTokens: 1_000))
        chat.selectSkill(reviewer)
        chat.selectSkill(skill)

        await send(chat)

        guard case .loaded(let state) = chat.state else { return XCTFail("Missing chat") }
        XCTAssertNotNil(state.errorMessage)
        XCTAssertTrue(state.messages.isEmpty)
        XCTAssertEqual(chat.composerText, "Review")
        XCTAssertEqual(chat.selectedSkills, [reviewer, skill])
        XCTAssertTrue(stream.receivedMessages.isEmpty)
        chat.removeSkill(reviewer)
        await send(chat)
        XCTAssertEqual(stream.receivedMessages.count, 1)
        XCTAssertTrue(chat.selectedSkills.isEmpty)
    }

    func test_send_localModelRejectsPrompt_restoresOrderedSelectionWithDraft() async throws {
        let reviewer = await enableBothSkills()
        let chat = try makeChat(model: .appleDeviceModel(contextSize: 4_096))
        guard case .loaded(let state) = chat.state else { return XCTFail("Missing chat") }
        chat.send(.serverToolsChanged(try XCTUnwrap(chat.serverToolOffer(for: state))))
        await catalog.discovery?.value
        chat.selectSkill(reviewer)
        chat.selectSkill(skill)
        agent.events = []
        agent.error = AppleChatError.contextExceeded

        await send(chat)

        XCTAssertEqual(agent.executeCallCount, 1)
        XCTAssertEqual(chat.composerText, "Review")
        XCTAssertEqual(chat.selectedSkills, [reviewer, skill])
        XCTAssertTrue(save.savedConversations.isEmpty)
        chat.send(.serverToolsChanged(nil))
        XCTAssertTrue(chat.selectedSkills.isEmpty)
    }

    private func enableBothSkills(instructions: String = "Reviewer instructions") async -> SkillInfo {
        let reviewer = SkillInfo(id: "review-id", name: "reviewer", version: "1")
        let document = "---\nname: reviewer\ndescription: Review changes\n---\n\(instructions)"
        await hub.add(reviewer, document: document, resources: [
            .init("note.md", "Reviewer note"), .init("checklist.md", "Review steps")
        ])
        await refresh()
        catalog.setEnabled(true, for: [skill, reviewer])
        return reviewer
    }
}
