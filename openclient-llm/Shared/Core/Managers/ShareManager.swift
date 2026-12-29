//
//  ShareManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 18/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - ShareManager

@MainActor
protocol ShareManagerProtocol: AnyObject {
    var hasPendingShare: Bool { get set }
    func load() throws -> ShareExtensionItem?
    func loadAttachmentData(_ attachment: ShareExtensionItem.Attachment) -> Data?
    func release(_ item: ShareExtensionItem)
    func clear(_ item: ShareExtensionItem)
}

/// Observable singleton that signals the app when the Share Extension has placed
/// a pending item in the shared App Group container.
@Observable
@MainActor
final class ShareManager: ShareManagerProtocol {
    // MARK: - Properties

    static let shared = ShareManager()

    var hasPendingShare = false

    // MARK: - Init

    private init() {}

    func load() throws -> ShareExtensionItem? {
        try ShareExtensionStore.load()
    }

    func loadAttachmentData(_ attachment: ShareExtensionItem.Attachment) -> Data? {
        ShareExtensionStore.loadAttachmentData(attachment)
    }

    func release(_ item: ShareExtensionItem) {
        ShareExtensionStore.release(item)
    }

    func clear(_ item: ShareExtensionItem) {
        ShareExtensionStore.clear(item)
    }
}
