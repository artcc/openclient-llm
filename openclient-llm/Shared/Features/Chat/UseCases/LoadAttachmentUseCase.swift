//
//  LoadAttachmentUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated protocol LoadAttachmentUseCaseProtocol: Sendable {
    func execute(_ attachment: ChatMessage.Attachment) async throws -> Data
}

nonisolated struct LoadAttachmentUseCase: LoadAttachmentUseCaseProtocol {
    private let repository: AttachmentRepositoryProtocol

    init(repository: AttachmentRepositoryProtocol = AttachmentRepository()) {
        self.repository = repository
    }

    @concurrent
    func execute(_ attachment: ChatMessage.Attachment) async throws -> Data {
        try Task.checkCancellation()
        return try attachment.transientData ?? repository.load(attachment: attachment)
    }
}
