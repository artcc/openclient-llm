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

    @concurrent
    static func prepare(
        messages: [ChatMessage],
        compactedCount: Int,
        model: LLMModel,
        repository: any AttachmentRepositoryProtocol
    ) async throws -> Self {
        try Task.checkCancellation()
        var projected = ImageAttachmentContext.messagesForModel(messages, model: model)
        var documentBytes: [UUID: Int] = [:]
        for index in projected.indices.dropFirst(compactedCount) {
            let documents = projected[index].attachments.filter { $0.type == .pdf }
            guard !documents.isEmpty else { continue }
            for document in documents {
                try Task.checkCancellation()
                let data: Data
                do {
                    data = try document.transientData ?? repository.load(attachment: document)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    throw unreadableDocument(for: model)
                }
                try Task.checkCancellation()
                let text = PDFTextExtractor.extract(from: data)
                try Task.checkCancellation()
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw unreadableDocument(for: model)
                }
                let section = "\n\n[Document: \(document.fileName)]\n\(text)"
                documentBytes[document.id] = section.utf8.count
                projected[index].content += section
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
