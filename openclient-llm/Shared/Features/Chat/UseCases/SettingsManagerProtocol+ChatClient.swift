//
//  SettingsManagerProtocol+ChatClient.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension SettingsManagerProtocol {
    func chatRepository(id: UUID, attachments: AttachmentRepositoryProtocol, images: Bool = false) -> ChatRepository {
        ChatRepository(
            apiClient: chatClient(id: id, streamTimeoutInterval: images ? 600 : 60),
            attachmentRepository: attachments, responseModalities: images ? ["image", "text"] : nil,
            requestTimeoutInterval: images ? 600 : 60
        )
    }

    func chatClient(id: UUID, streamTimeoutInterval: TimeInterval = 60) -> APIClient {
        APIClient(
            serverBaseURL: getServerBaseURL(), apiKey: getAPIKey(),
            customHeaders: getCustomHeaders(), chatIDHeaderName: getChatIDHeaderName(),
            chatID: id, streamTimeoutInterval: streamTimeoutInterval
        )
    }
}
