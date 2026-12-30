//
//  SkillCatalogTests+Persistence.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension SkillCatalogTests {
    func test_send_summarySaveFailed_rollsBackBeforeSendingAndKeepsDraft() async throws {
        let chat = try makeOverflowingChat()
        save.failureAtCall = 1

        await send(chat)

        guard case .loaded(let current) = chat.state else { return XCTFail("Missing chat") }
        XCTAssertNil(current.conversation?.contextSummary)
        XCTAssertNil(current.conversation?.contextSummaryCursorMessageId)
        XCTAssertEqual(current.messages.count, 1)
        XCTAssertEqual(current.errorMessage, ChatContextError.automaticCompactionFailed.localizedDescription)
        XCTAssertEqual(chat.composerText, "Review")
        XCTAssertEqual(chat.selectedSkills, [skill])
        XCTAssertTrue(stream.receivedMessages.isEmpty)
    }

    func test_send_defaultsChangedDuringCompaction_usesOriginalParameters() async throws {
        settings.setGlobalChatModelConfiguration(.init(parameters: .init(temperature: 0.3)))
        let chat = try makeOverflowingChat()
        compact.onExecute = { [settings] _, _ in
            settings?.setGlobalChatModelConfiguration(.init(parameters: .init(temperature: 0.7)))
        }

        await send(chat)

        XCTAssertEqual(compact.callCount, 1)
        XCTAssertEqual(stream.receivedParameters.first?.temperature, 0.3)
        XCTAssertEqual(settings.getGlobalChatModelConfiguration().parameters.temperature, 0.7)
    }

    func test_send_previousSaveInProgress_acceptsManualFollowUpOnce() async throws {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat()
        let gate = pauseFirstSave()
        chat.send(.sendTapped)
        await fulfillment(of: [gate.started], timeout: 2)

        chat.send(.inputChanged("Follow up"))
        chat.selectSkill(skill)
        chat.send(.sendTapped)
        let preparation = chat.skillPreparation
        await gate.resume.open()
        await preparation?.value
        await chat.streamTask?.value

        XCTAssertEqual(stream.receivedMessages.count, 2)
        XCTAssertTrue(stream.receivedMessages.last?.last?.content.contains("Private instructions") == true)
        XCTAssertTrue(chat.selectedSkills.isEmpty)
        XCTAssertEqual(save.savedConversations.last?.messages.filter { $0.content == "Follow up" }.count, 1)
    }

    func test_send_previousSaveFailsAndSkillCancelled_keepsPersistenceRetry() async throws {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat()
        let gate = pauseFirstSave(failing: true)
        chat.send(.sendTapped)
        let previous = chat.streamTask
        await fulfillment(of: [gate.started], timeout: 2)

        chat.send(.inputChanged("Follow up"))
        chat.selectSkill(skill)
        chat.send(.sendTapped)
        chat.removeSkill(skill)
        await gate.resume.open()
        await previous?.value
        _ = await chat.persistenceTask?.value

        XCTAssertEqual(save.executeCallCount, 2)
        XCTAssertEqual(save.savedConversations.last?.messages.last?.content, "Answer")
        XCTAssertEqual(chat.composerText, "Follow up")
    }

    func test_send_favouriteChangedDuringPreparation_preservesFavouriteAndSends() async throws {
        let chat = try makeOverflowingChat()
        let id = try XCTUnwrap(compact.result?.cursorMessageId)
        chat.send(.sendTapped)
        chat.send(.toggleFavourite(id))
        await chat.skillPreparation?.value
        await chat.streamTask?.value

        XCTAssertEqual(stream.receivedMessages.count, 1)
        XCTAssertEqual(save.savedConversations.last?.messages.first?.isFavourite, true)
    }

    func test_send_cancelledDuringSummaryWrite_restoresDurableHistory() async throws {
        let chat = try makeOverflowingChat()
        let gate = pauseFirstSave()
        chat.send(.sendTapped)
        let preparation = chat.skillPreparation
        await fulfillment(of: [gate.started], timeout: 2)
        chat.removeSkill(skill)
        let restoration = chat.persistenceTask
        await gate.resume.open()
        await preparation?.value
        _ = await restoration?.value

        let saved = try XCTUnwrap(save.savedConversations.last)
        XCTAssertNil(saved.contextSummary)
        XCTAssertNil(saved.contextSummaryCursorMessageId)
        XCTAssertEqual(saved.messages.count, 1)
        XCTAssertTrue(stream.receivedMessages.isEmpty)
        XCTAssertEqual(chat.composerText, "Review")
    }

    func test_send_multipleCompactions_writesOnlyTheFinalSummary() async throws {
        let chat = try makeOverflowingChat()
        guard case .loaded(var current) = chat.state else { return XCTFail("Missing chat") }
        let second = ChatMessage(role: .user, content: String(repeating: "b", count: 1_200))
        current.messages.append(second)
        current.conversation?.messages = current.messages
        chat.state = .loaded(current)
        compact.results = [compact.result, CompactedConversation(summary: "Final", cursorMessageId: second.id)]

        await send(chat)

        XCTAssertEqual(compact.callCount, 2)
        XCTAssertEqual(compact.receivedConfigurations.last?.existingSummary, "Earlier")
        XCTAssertEqual(save.savedConversations.first?.contextSummary, "Final")
        XCTAssertFalse(save.savedConversations.contains { $0.contextSummary == "Earlier" })
        XCTAssertEqual(stream.receivedMessages.count, 1)
    }

    func test_regenerate_pendingSummarySave_doesNotReuseProvisionalSummaryOrSkill() async throws {
        let chat = try makeOverflowingChat()
        guard case .loaded(var current) = chat.state else { return XCTFail("Missing chat") }
        current.messages += [
            ChatMessage(role: .assistant, content: "OK"),
            ChatMessage(role: .user, content: "Again"),
            ChatMessage(role: .assistant, content: "Yes")
        ]
        current.conversation?.messages = current.messages
        chat.state = .loaded(current)
        let gate = pauseFirstSave(failing: true)
        chat.send(.sendTapped)
        await fulfillment(of: [gate.started], timeout: 2)
        compact.result = nil

        chat.send(.regenerateLastResponse)
        XCTAssertFalse(chat.isPreparingSkill)
        await gate.resume.open()
        await chat.streamTask?.value

        // The original history fits once the manual skill is no longer part of the request.
        let request = try XCTUnwrap(stream.receivedMessages.first)
        XCTAssertEqual(request.map(\.id), current.messages.dropLast().map(\.id))
        XCTAssertFalse(request.contains {
            $0.content.contains("Earlier") || $0.content.contains("Private instructions")
        })
        XCTAssertEqual(chat.composerText, "Review")
        guard case .loaded(let after) = chat.state else { return XCTFail("Missing chat") }
        XCTAssertNil(after.conversation?.contextSummary)
    }

    private func pauseFirstSave(failing: Bool = false) -> (started: XCTestExpectation, resume: TestAsyncGate) {
        let gate = TestAsyncGate()
        let saving = expectation(description: "Saving the first snapshot")
        save.asyncExecuteHandler = { conversation, _, call in
            if call == 1 {
                saving.fulfill()
                await gate.wait()
                if failing { throw CocoaError(.fileWriteUnknown) }
            }
            return conversation
        }
        return (saving, gate)
    }
}
