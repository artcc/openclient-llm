//
//  ShareExtensionStore.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 18/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - ShareExtensionStore

/// Read-side store used by the main app to retrieve the `ShareExtensionItem` payload
/// left by the Share Extension in the shared App Group container.
/// The app reads pending items through `ShareManager`.
enum ShareExtensionStore {
    // MARK: - Properties

    static let groupIdentifier = "group.com.artcc.openclient-llm"

    private static let pendingItemFileName = "share_pending.json"
    private static let attachmentsFolderName = "SharePending"

    // MARK: - Private

    private static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier)
    }

    // MARK: - Public

    /// Deserialises and returns the pending `ShareExtensionItem`, or `nil` if none exists.
    static func load(in container: URL? = containerURL) throws -> ShareExtensionItem? {
        guard let container else { return nil }
        let fileURL = container.appendingPathComponent(pendingItemFileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(ShareExtensionItem.self, from: data)
    }

    /// Returns the raw bytes for a given `attachment` from the App Group container.
    static func loadAttachmentData(
        _ attachment: ShareExtensionItem.Attachment,
        in container: URL? = containerURL
    ) -> Data? {
        guard let container, let fileURL = attachmentURL(attachment, in: container) else { return nil }
        return try? Data(contentsOf: fileURL)
    }

    /// Another share may have arrived while the destination chat was loading.
    static func clear(_ item: ShareExtensionItem, in container: URL? = containerURL) {
        guard let container else { return }
        if let current = try? load(in: container), current.createdAt == item.createdAt {
            try? FileManager.default.removeItem(at: container.appendingPathComponent(pendingItemFileName))
            removeOlderAttachments(in: container, before: item.createdAt)
        }
        for attachment in item.attachments {
            guard let url = attachmentURL(attachment, in: container) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    // A previous process may have exited before consuming its share. Leave later writes alone, even
    // when the extension has not yet published their JSON.
    private static func removeOlderAttachments(in container: URL, before date: Date) {
        let folder = container.appendingPathComponent(attachmentsFolderName, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        for file in files {
            guard let attributes = try? file.resourceValues(forKeys: [.contentModificationDateKey]),
                  let modified = attributes.contentModificationDate,
                  modified < date,
                  let url = attachmentURL(named: file.lastPathComponent, in: container) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func attachmentURL(_ attachment: ShareExtensionItem.Attachment, in container: URL) -> URL? {
        let parts = attachment.relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == attachmentsFolderName else { return nil }
        return attachmentURL(named: String(parts[1]), in: container)
    }

    private static func attachmentURL(named name: String, in container: URL) -> URL? {
        let folder = container.resolvingSymlinksInPath()
            .appendingPathComponent(attachmentsFolderName, isDirectory: true)
        let file = folder.appendingPathComponent(name)
        guard UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
              file.resolvingSymlinksInPath().path == file.path,
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { return nil }
        return file
    }

    /// Serialises `item` as JSON and writes it atomically to the App Group container.
    /// Used by AppIntents that run inside the main app process (e.g. `SendFileToChatIntent`).
    static func save(_ item: ShareExtensionItem) throws {
        guard let container = containerURL else { return }
        let data = try JSONEncoder().encode(item)
        try data.write(to: container.appendingPathComponent(pendingItemFileName), options: .atomic)
    }

    /// Copies raw attachment bytes to the `SharePending/` folder inside the App Group container.
    /// - Returns: The relative path stored in `ShareExtensionItem.Attachment.relativePath`.
    @discardableResult
    static func writeAttachmentData(_ data: Data, fileName: String) throws -> String {
        guard let container = containerURL else { return "" }
        let folderURL = container.appendingPathComponent(attachmentsFolderName)
        if !FileManager.default.fileExists(atPath: folderURL.path) {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        }
        let ext = URL(fileURLWithPath: fileName).pathExtension
        let uniqueName = UUID().uuidString + (ext.isEmpty ? "" : ".\(ext)")
        let relativePath = "\(attachmentsFolderName)/\(uniqueName)"
        try data.write(to: container.appendingPathComponent(relativePath), options: .atomic)
        return relativePath
    }
}
