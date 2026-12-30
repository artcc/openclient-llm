//
//  AttachmentPreviewViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class AttachmentPreviewViewModel {
    enum State: Equatable {
        case loading
        case loaded(Data)
        case failed
    }

    private(set) var state: State = .loading
    private let loadAttachmentUseCase: LoadAttachmentUseCaseProtocol
    private var attachmentID: UUID?

    init(loadAttachmentUseCase: LoadAttachmentUseCaseProtocol = LoadAttachmentUseCase()) {
        self.loadAttachmentUseCase = loadAttachmentUseCase
    }

    func load(_ attachment: ChatMessage.Attachment) async {
        guard !Task.isCancelled else { return }
        if attachmentID == attachment.id, case .loaded = state { return }
        attachmentID = attachment.id
        state = .loading
        do {
            let data = try await loadAttachmentUseCase.execute(attachment)
            guard !Task.isCancelled, attachmentID == attachment.id else { return }
            state = .loaded(data)
        } catch {
            guard !Task.isCancelled, attachmentID == attachment.id else { return }
            state = .failed
        }
    }
}
