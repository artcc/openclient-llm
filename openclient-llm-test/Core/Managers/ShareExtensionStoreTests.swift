//
//  ShareExtensionStoreTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ShareExtensionStoreTests: XCTestCase {
    private let root = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)

    override func setUp() async throws {
        try await super.setUp()
        try FileManager.default.createDirectory(at: root.appending(component: "SharePending"),
                                                withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: root)
        try await super.tearDown()
    }

    func test_clear_previousShare_preservesNewerPayloadAndAttachments() throws {
        let first = try writeShare(at: Date(timeIntervalSince1970: 1))
        let second = try writeShare(at: Date(timeIntervalSince1970: 2))
        let firstFile = try XCTUnwrap(first.attachments.first)
        let secondFile = try XCTUnwrap(second.attachments.first)
        XCTAssertEqual(ShareExtensionStore.loadAttachmentData(firstFile, in: root), Data([1]))

        ShareExtensionStore.clear(first, in: root)

        XCTAssertNil(ShareExtensionStore.loadAttachmentData(firstFile, in: root))
        XCTAssertEqual(try ShareExtensionStore.load(in: root)?.createdAt, second.createdAt)
        XCTAssertEqual(ShareExtensionStore.loadAttachmentData(secondFile, in: root), Data([1]))
        ShareExtensionStore.clear(second, in: root)
        XCTAssertNil(try ShareExtensionStore.load(in: root))
        XCTAssertNil(ShareExtensionStore.loadAttachmentData(secondFile, in: root))
    }

    func test_clear_afterRelaunch_removesOrphansButKeepsFilesFromNextShare() throws {
        let previous = try writeShare(at: Date(timeIntervalSince1970: 1))
        let orphan = try XCTUnwrap(previous.attachments.first)
        let oldFile = root.appending(path: orphan.relativePath)
        try FileManager.default.setAttributes([.modificationDate: previous.createdAt], ofItemAtPath: oldFile.path)
        let current = try writeShare(at: Date(timeIntervalSince1970: 2))
        let next = root.appending(path: "SharePending/\(UUID().uuidString).jpg")
        try Data([2]).write(to: next)

        ShareExtensionStore.clear(current, in: root)

        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFile.path))
        XCTAssertEqual(try Data(contentsOf: next), Data([2]))
    }

    func test_loadAttachmentData_unrelatedAppGroupFile_isNeitherReadNorRemoved() throws {
        let name = UUID().uuidString + ".pdf"
        let url = root.appending(component: name)
        try Data([2]).write(to: url)
        let file = ShareExtensionItem.Attachment(
            fileName: name, mimeType: "application/pdf", relativePath: "SharePending/../\(name)"
        )
        let item = ShareExtensionItem(text: nil, url: nil, attachments: [file], createdAt: Date())

        XCTAssertNil(ShareExtensionStore.loadAttachmentData(file, in: root))
        ShareExtensionStore.clear(item, in: root)
        XCTAssertEqual(try Data(contentsOf: url), Data([2]))
    }

    private func writeShare(at date: Date) throws -> ShareExtensionItem {
        let path = "SharePending/\(UUID().uuidString).pdf"
        try Data([1]).write(to: root.appending(path: path))
        let file = ShareExtensionItem.Attachment(fileName: "file.pdf", mimeType: "application/pdf", relativePath: path)
        let item = ShareExtensionItem(text: nil, url: nil, attachments: [file], createdAt: date)
        try JSONEncoder().encode(item).write(to: root.appending(component: "share_pending.json"), options: .atomic)
        return item
    }
}
