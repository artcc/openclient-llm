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
    private static let inbox = Inbox()

    // MARK: - Private

    private static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier)
    }

    // MARK: - Public

    /// Deserialises and returns the pending `ShareExtensionItem`, or `nil` if none exists.
    static func load(in container: URL? = containerURL) throws -> ShareExtensionItem? {
        guard let container else { return nil }
        return try inbox.load(in: container)
    }

    // All windows share one inbox. Each load reserves its files until the receiver releases or consumes them.
    final class Inbox {
        private var activeFiles: [String: Int] = [:]
        private var lastCleanup = Date.distantPast

        func load(in container: URL, now: Date = Date()) throws -> ShareExtensionItem? {
            let fileURL = container.appendingPathComponent(pendingItemFileName)
            return try CloudFileCoordinator().read(at: fileURL) { url in
                let item = try readItem(at: url)
                for attachment in item?.attachments ?? [] {
                    activeFiles[attachment.relativePath, default: 0] += 1
                }
                if now < lastCleanup || now.timeIntervalSince(lastCleanup) >= 3_600 {
                    removeOrphans(in: container, keeping: Set(activeFiles.keys), now: now)
                    lastCleanup = now
                }
                return item
            }
        }

        func release(_ item: ShareExtensionItem) {
            for attachment in item.attachments {
                let path = attachment.relativePath
                guard let count = activeFiles[path] else { continue }
                activeFiles[path] = count > 1 ? count - 1 : nil
            }
        }

        func clear(_ item: ShareExtensionItem, in container: URL) {
            release(item)
            ShareExtensionStore.removeItem(item, in: container, keeping: Set(activeFiles.keys))
        }
    }

    /// Returns the raw bytes for a given `attachment` from the App Group container.
    static func loadAttachmentData(
        _ attachment: ShareExtensionItem.Attachment,
        in container: URL? = containerURL
    ) -> Data? {
        guard let container, let fileURL = attachmentURL(attachment, in: container) else { return nil }
        return try? Data(contentsOf: fileURL)
    }

    static func release(_ item: ShareExtensionItem) {
        inbox.release(item)
    }

    /// Another share may have arrived while the destination chat was loading.
    static func clear(_ item: ShareExtensionItem, in container: URL? = containerURL) {
        guard let container else { return }
        inbox.clear(item, in: container)
    }

    private static func removeItem(_ item: ShareExtensionItem, in container: URL, keeping active: Set<String>) {
        let fileURL = container.appendingPathComponent(pendingItemFileName)
        do {
            try CloudFileCoordinator().write(at: fileURL, options: []) { url in
                let current = try readItem(at: url)
                let matches = current == item
                if matches { try FileManager.default.removeItem(at: url) }
                let retained = matches ? active : active.union(current?.attachments.map(\.relativePath) ?? [])
                for attachment in item.attachments where !retained.contains(attachment.relativePath) {
                    guard let file = attachmentURL(attachment, in: container) else { continue }
                    try? FileManager.default.removeItem(at: file)
                }
            }
        } catch {
            LogManager.error("Could not clear the pending share")
        }
    }

    private static func readItem(at url: URL) throws -> ShareExtensionItem? {
        do {
            return try JSONDecoder().decode(ShareExtensionItem.self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    private static func removeOrphans(in container: URL, keeping retained: Set<String>, now: Date) {
        // The extension writes files before publishing the JSON. Give unpublished files a day of grace.
        let cutoff = now.addingTimeInterval(-86_400)
        let folder = container.appendingPathComponent(attachmentsFolderName, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        for file in files {
            guard !retained.contains("\(attachmentsFolderName)/\(file.lastPathComponent)"),
                  let attributes = try? file.resourceValues(forKeys: [.contentModificationDateKey]),
                  let modified = attributes.contentModificationDate,
                  modified < cutoff,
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
    static func save(_ item: ShareExtensionItem, in container: URL? = containerURL) throws {
        guard let container else { return }
        let data = try JSONEncoder().encode(item)
        try CloudFileCoordinator().write(at: container.appendingPathComponent(pendingItemFileName)) { url in
            try data.write(to: url, options: .atomic)
        }
    }

    /// Copies raw attachment bytes to the `SharePending/` folder inside the App Group container.
    /// - Returns: The relative path stored in `ShareExtensionItem.Attachment.relativePath`.
    @discardableResult
    static func writeAttachmentData(
        _ data: Data,
        fileName: String,
        in container: URL? = containerURL
    ) throws -> String {
        guard let container else { return "" }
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
