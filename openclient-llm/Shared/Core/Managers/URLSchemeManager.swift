//
//  URLSchemeManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 18/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - URLSchemeManager

@MainActor
protocol URLSchemeManagerProtocol: AnyObject {
    var pendingAction: URLSchemeAction? { get set }
    var pendingResolvedConversation: Conversation? { get set }
}

/// Holds the pending deep link and optional menu bar handoff until Home consumes them.
@Observable
@MainActor
final class URLSchemeManager: URLSchemeManagerProtocol {
    // MARK: - Singleton

    static let shared = URLSchemeManager()

    // MARK: - Properties

    var pendingAction: URLSchemeAction?
    var pendingResolvedConversation: Conversation?

    // MARK: - Init

    private init() {}
}
