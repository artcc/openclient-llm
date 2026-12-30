//
//  ConsumeChatInputUseCaseProtocol.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

struct SharedChatInput {
    struct Attachment {
        let data: Data
        let fileName: String
        let type: ChatMessage.AttachmentType
    }

    let text: String?
    let attachments: [Attachment]
}

@MainActor
protocol ConsumeChatInputUseCaseProtocol: AnyObject {
    var destinationID: UUID? { get }
    func consume(for chatID: UUID) -> SharedChatInput?
}
