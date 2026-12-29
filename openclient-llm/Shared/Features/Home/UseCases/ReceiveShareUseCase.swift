//
//  ReceiveShareUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol ReceiveShareUseCaseProtocol: ConsumeChatInputUseCaseProtocol {
    var hasPendingShare: Bool { get }
    func receive(for chatID: UUID)
}

@MainActor
final class ReceiveShareUseCase: ReceiveShareUseCaseProtocol {
    private let manager: ShareManagerProtocol
    private var pending: (chatID: UUID, item: ShareExtensionItem)?

    init(manager: ShareManagerProtocol = ShareManager.shared) {
        self.manager = manager
    }

    var hasPendingShare: Bool { manager.hasPendingShare }
    var destinationID: UUID? { pending?.chatID }

    func receive(for chatID: UUID) {
        manager.hasPendingShare = false
        do {
            let item = try manager.load()
            if let previous = pending?.item, previous.createdAt != item?.createdAt {
                manager.clear(previous)
            }
            pending = item.map { (chatID, $0) }
        } catch {
            LogManager.error("Could not read the pending share")
        }
    }

    func consume(for chatID: UUID) -> SharedChatInput? {
        guard let pending, pending.chatID == chatID else { return nil }
        self.pending = nil
        let item = pending.item
        // Attachment preparation is asynchronous. Own the bytes before clearing the inbox.
        let attachments = item.attachments.compactMap { attachment -> SharedChatInput.Attachment? in
            let isImage = attachment.mimeType.hasPrefix("image/")
            guard isImage || attachment.mimeType == "application/pdf",
                  let data = manager.loadAttachmentData(attachment) else { return nil }
            return .init(data: data, fileName: attachment.fileName, type: isImage ? .image : .pdf)
        }
        manager.clear(item)
        return SharedChatInput(text: item.text ?? item.url, attachments: attachments)
    }
}
