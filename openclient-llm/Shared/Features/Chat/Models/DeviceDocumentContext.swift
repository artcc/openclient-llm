//
//  DeviceDocumentContext.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated struct DeviceDocumentContext: Sendable {
    let messages: [ChatMessage]
    let documentBytes: [UUID: Int]

    static func header(for document: ChatMessage.Attachment) -> String {
        "\n\n[Document: \(document.fileName)]\n"
    }

    @concurrent
    static func prepare(
        messages: [ChatMessage],
        compactedCount: Int,
        model: LLMModel,
        repository: any AttachmentRepositoryProtocol
    ) async throws -> Self {
        try Task.checkCancellation()
        var projected = ImageAttachmentContext.messagesForModel(messages, model: model)
        let latestUser = projected.lastIndex { $0.role == .user } ?? projected.endIndex
        var documentBytes: [UUID: Int] = [:]
        for index in projected.indices.dropFirst(compactedCount) {
            let documents = projected[index].attachments.filter { $0.type == .pdf }
            guard !documents.isEmpty else { continue }
            for document in documents {
                try Task.checkCancellation()
                let text: String
                do {
                    let data = try document.transientData ?? repository.load(attachment: document)
                    try Task.checkCancellation()
                    let extracted = PDFTextExtractor.extract(from: data)
                    guard !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw unreadableDocument(for: model)
                    }
                    text = extracted
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    guard index < latestUser else { throw unreadableDocument(for: model) }
                    text = "[Document text unavailable]"
                }
                try Task.checkCancellation()
                // A shared PDF can have a different file name in each message.
                documentBytes[document.id] = text.utf8.count
                projected[index].content += header(for: document) + text
            }
            projected[index].attachments.removeAll { $0.type == .pdf }
        }
        return Self(messages: projected, documentBytes: documentBytes)
    }

    private static func unreadableDocument(for model: LLMModel) -> any Error {
        if model.id == LLMModel.appleDeviceID { return AppleChatError.unreadableDocument }
        return MLXChatError.unreadableDocument
    }
}
