//
//  ChatViewModelDeviceDocumentTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import UIKit
import XCTest
@testable import openclient_llm

@MainActor
final class ChatViewModelDeviceDocumentTests: XCTestCase {
    func test_prepareRequestContext_smallPDF_budgetsTextAndPreservesOriginalForServer() async throws {
        let document = pdf(data: pdfData("Short document"))
        let message = ChatMessage(role: .user, content: "Read this", attachments: [document])
        let local = LLMModel.mlxDeviceModel(offer: .init(
            name: "Text", repoID: "Qwen/Synthetic-MLX-4bit", revision: String(repeating: "a", count: 40)
        ), contextSize: 4_096)
        let (sut, request) = scenario(model: local, messages: [message])

        let context = try await sut.prepareRequestContext(for: request, systemPrompt: "", tools: [])

        let projected = try XCTUnwrap(context.messages.first)
        XCTAssertEqual(projected.id, message.id)
        XCTAssertTrue(projected.attachments.isEmpty)
        XCTAssertTrue(projected.content.contains("Read this\n\n[Document: report.pdf]\nShort document"))
        XCTAssertEqual(projected.content.components(separatedBy: "Short document").count, 2)
        XCTAssertEqual(context.estimatedInputTokens, (projected.content.utf8.count + 2) / 3 + 8)
        guard case .loaded(let current) = sut.state else { return XCTFail("Expected loaded chat") }
        XCTAssertEqual(current.messages.first, message)
        XCTAssertEqual(current.contextUsage?.isLatestTurnOverBudget, false)
        XCTAssertEqual(current.contextUsage?.estimatedInputTokens, context.estimatedInputTokens + 8)

        let server = LLMModel(id: "server", provider: .local, maxInputTokens: 64_000)
        let (serverChat, serverRequest) = scenario(model: server, messages: [message])
        let remote = try await serverChat.prepareRequestContext(for: serverRequest, systemPrompt: "", tools: [])
        XCTAssertEqual(remote.messages, [message])
        XCTAssertGreaterThanOrEqual(remote.estimatedInputTokens, 33_500)
    }

    func test_prepareRequestContext_sharedPDFWithDifferentNames_estimatesEachHeaderSeparately() async throws {
        let document = pdf(data: pdfData("Shared text"))
        let renamed = ChatMessage.Attachment(
            id: document.id, type: .pdf, fileName: "a-much-longer-report-name.pdf", mimeType: document.mimeType,
            fileRelativePath: document.fileRelativePath, transientData: document.transientData
        )
        let messages = [
            ChatMessage(role: .user, content: "Review", attachments: [document]),
            ChatMessage(role: .assistant, content: "Reviewed"),
            ChatMessage(role: .user, content: "Compare", attachments: [renamed])
        ]
        let model = LLMModel.mlxDeviceModel(offer: .init(
            name: "Text", repoID: "Qwen/Synthetic-MLX-4bit", revision: String(repeating: "a", count: 40)
        ), contextSize: 4_096)
        let (sut, request) = scenario(model: model, messages: messages)

        let context = try await sut.prepareRequestContext(for: request, systemPrompt: "", tools: [])

        XCTAssertTrue(context.messages.first?.content.contains("[Document: \(document.fileName)]") == true)
        XCTAssertTrue(context.messages.last?.content.contains("[Document: \(renamed.fileName)]") == true)
        guard case .loaded(let current) = sut.state else { return XCTFail("Expected loaded chat") }
        XCTAssertEqual(current.contextUsage?.estimatedInputTokens, context.estimatedInputTokens + 8)
    }

    func test_prepareRequestContext_compaction_readsLivePDFOnceOffMainAndPersistsOriginals() async throws {
        let model = LLMModel.mlxDeviceModel(offer: .init(
            name: "Synthetic", repoID: "Qwen/Qwen3-1.7B-MLX-4bit", revision: String(repeating: "a", count: 40)
        ), contextSize: 1_024)
        let document = pdf()
        let messages = [
            ChatMessage(role: .user, content: "Already summarized", attachments: [pdf(data: Data())]),
            ChatMessage(role: .assistant, content: "First answer"),
            ChatMessage(role: .user, content: String(repeating: "a", count: 3_600), attachments: [document]),
            ChatMessage(role: .assistant, content: "Second answer"),
            ChatMessage(role: .user, content: "Latest", attachments: [pdf(data: pdfData("New text"))])
        ]
        let load = expectation(description: "Read one disk-backed PDF")
        load.assertForOverFulfill = true
        let repository = MockAttachmentRepository()
        let bytes = pdfData("Earlier text")
        repository.loadHandler = { @Sendable attachment in
            XCTAssertFalse(Thread.isMainThread)
            XCTAssertEqual(attachment.id, document.id)
            load.fulfill()
            return bytes
        }
        let save = MockSaveConversationUseCase()
        let (sut, request) = scenario(
            model: model, messages: messages, cursor: messages[1].id, attachments: repository, save: save
        )

        let context = try await sut.prepareRequestContext(for: request, systemPrompt: "", tools: [])

        await fulfillment(of: [load], timeout: 1)
        XCTAssertEqual(context.compactedMessageCount, 4)
        XCTAssertEqual(context.messages.map(\.id), [messages[4].id])
        XCTAssertTrue(context.messages.first?.content.contains("New text") == true)
        XCTAssertTrue(context.messages.flatMap(\.attachments).isEmpty)
        let saved = try XCTUnwrap(save.savedConversations.first)
        XCTAssertEqual(saved.contextSummaryCursorMessageId, messages[3].id)
        XCTAssertEqual(Array(saved.messages.dropLast()), messages)
    }

    func test_prepareRequestContext_unreadableHistoricalPDF_keepsLaterTurnsUsable() async throws {
        let first = ChatMessage(role: .user, content: "Earlier", attachments: [pdf(data: Data())])
        let next = ChatMessage(role: .user, content: "Next")
        let (sut, request) = scenario(model: .appleDeviceModel(contextSize: 4_096), messages: [first, next])

        let context = try await sut.prepareRequestContext(for: request, systemPrompt: "", tools: [])

        XCTAssertTrue(context.messages.first?.content.contains("[Document text unavailable]") == true)
        XCTAssertEqual(context.messages.last, next)
        XCTAssertEqual(request.messages.first, first)
    }

    func test_prepareRequestContext_unreadablePDF_reportsDocumentErrorBeforeBudgeting() async {
        let message = ChatMessage(role: .user, content: "", attachments: [pdf(data: Data())])
        let (sut, request) = scenario(model: .appleDeviceModel(contextSize: 4_096), messages: [message])

        do {
            _ = try await sut.prepareRequestContext(for: request, systemPrompt: "", tools: [])
            XCTFail("Expected an unreadable document error")
        } catch {
            XCTAssertEqual(error as? AppleChatError, .unreadableDocument)
        }
    }

    func test_prepareRequestContext_oversizedPDF_rejectsWholeTurn() async {
        let document = pdf(data: pdfData(String(repeating: "long text ", count: 40)))
        let message = ChatMessage(role: .user, content: "", attachments: [document])
        let (sut, request) = scenario(model: .appleDeviceModel(contextSize: 100), messages: [message])

        do {
            _ = try await sut.prepareRequestContext(for: request, systemPrompt: "", tools: [])
            XCTFail("Expected the latest turn to exceed the budget")
        } catch ChatContextError.latestTurnExceedsContextWindow {
            guard case .loaded(let current) = sut.state else { return XCTFail("Expected loaded chat") }
            XCTAssertEqual(current.contextUsage?.isLatestTurnOverBudget, true)
            XCTAssertEqual(current.messages.first, message)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Private

    private func scenario(
        model: LLMModel,
        messages: [ChatMessage],
        cursor: UUID? = nil,
        attachments: MockAttachmentRepository = MockAttachmentRepository(),
        save: MockSaveConversationUseCase = MockSaveConversationUseCase()
    ) -> (ChatViewModel, ChatViewModel.SendMessageContext) {
        let assistant = ChatMessage(role: .assistant, content: "")
        let conversation = Conversation(
            modelId: model.id, contextSummary: cursor == nil ? nil : "Earlier facts",
            contextSummaryCursorMessageId: cursor, messages: messages
        )
        let sut = ChatViewModel(
            state: .loaded(.init(
                conversation: conversation, messages: messages + [assistant], selectedModel: model
            )),
            saveConversationUseCase: save,
            preferences: .make(settings: MockSettingsManager(), attachments: attachments),
            getUserProfileContextUseCase: MockGetUserProfileContextUseCase(),
            getMemoryContextUseCase: MockGetMemoryContextUseCase(),
            compactConversationUseCase: CompactConversationUseCase(
                repository: MockChatRepository(), attachmentRepository: attachments
            )
        )
        sut.activeAssistantMessageId = assistant.id
        let request = ChatViewModel.SendMessageContext(
            chatID: conversation.id, serverScope: nil, text: "", messages: messages, modelId: model.id,
            assistantId: assistant.id,
            systemPrompt: "", parameters: .default, webSearchEnabled: false, modelCapabilities: model.capabilities,
            selectedModel: model, contextWindowTokens: nil, contextSummary: conversation.contextSummary,
            contextSummaryCursorMessageId: cursor, conversationConfiguration: .default
        )
        return (sut, request)
    }

    private func pdf(data: Data? = nil) -> ChatMessage.Attachment {
        .init(
            type: .pdf, fileName: "report.pdf", mimeType: "application/pdf",
            fileRelativePath: "Attachments/report.pdf", transientData: data
        )
    }

    private func pdfData(_ text: String) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            (text as NSString).draw(in: bounds.insetBy(dx: 20, dy: 20), withAttributes: [
                .font: UIFont.systemFont(ofSize: 12)
            ])
        }
    }
}
