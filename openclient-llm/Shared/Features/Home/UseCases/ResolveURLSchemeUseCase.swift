//
//  ResolveURLSchemeUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

enum URLSchemeDestination {
    case newChat(id: UUID)
    case search
    case conversation(Conversation)
    case lookup(id: UUID)
}

@MainActor
protocol ResolveURLSchemeUseCaseProtocol: ConsumeChatInputUseCaseProtocol {
    var pendingAction: URLSchemeAction? { get }
    func consumeAction() -> URLSchemeDestination?
}

@MainActor
final class ResolveURLSchemeUseCase: ResolveURLSchemeUseCaseProtocol {
    private let manager: URLSchemeManagerProtocol
    private var prefill: (chatID: UUID, text: String)?

    init(manager: URLSchemeManagerProtocol = URLSchemeManager.shared) {
        self.manager = manager
    }

    var pendingAction: URLSchemeAction? { manager.pendingAction }
    var destinationID: UUID? { prefill?.chatID }

    func consumeAction() -> URLSchemeDestination? {
        guard let action = manager.pendingAction else { return nil }
        let resolved = manager.pendingResolvedConversation
        manager.pendingAction = nil
        manager.pendingResolvedConversation = nil

        switch action {
        case .newChat:
            return .newChat(id: UUID())
        case .search:
            return .search
        case .chat(let text, let url):
            let id = UUID()
            let parts = [text, url].compactMap { $0 }.filter { !$0.isEmpty }
            if !parts.isEmpty { prefill = (id, parts.joined(separator: "\n")) }
            return .newChat(id: id)
        case .conversation(let id):
            if let resolved, resolved.id == id { return .conversation(resolved) }
            return .lookup(id: id)
        }
    }

    func consume(for chatID: UUID) -> SharedChatInput? {
        guard let prefill, prefill.chatID == chatID else { return nil }
        self.prefill = nil
        return SharedChatInput(text: prefill.text, attachments: [])
    }
}
