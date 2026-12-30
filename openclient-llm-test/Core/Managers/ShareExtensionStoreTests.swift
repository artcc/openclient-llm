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
    private let inbox = ShareExtensionStore.Inbox()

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

        inbox.clear(first, in: root)

        XCTAssertNil(ShareExtensionStore.loadAttachmentData(firstFile, in: root))
        XCTAssertEqual(try inbox.load(in: root), second)
        XCTAssertEqual(ShareExtensionStore.loadAttachmentData(secondFile, in: root), Data([1]))
        inbox.clear(second, in: root)
        XCTAssertNil(try inbox.load(in: root))
        XCTAssertNil(ShareExtensionStore.loadAttachmentData(secondFile, in: root))
    }

    func test_consume_twoWindowsFinishingInReverseOrder_preservesBothAttachments() throws {
        let manager = FileShareManager(root: root, inbox: inbox)
        let first = ReceiveShareUseCase(manager: manager)
        let second = ReceiveShareUseCase(manager: manager)
        let firstID = UUID()
        let secondID = UUID()
        let earlier = try writeShare(at: Date(timeIntervalSince1970: 1))
        let file = try XCTUnwrap(earlier.attachments.first)
        try FileManager.default.setAttributes(
            [.modificationDate: earlier.createdAt], ofItemAtPath: root.appending(path: file.relativePath).path
        )
        first.receive(for: firstID)
        _ = try writeShare(at: Date(timeIntervalSince1970: 2), bytes: Data([2]))
        second.receive(for: secondID)

        XCTAssertEqual(second.consume(for: secondID)?.attachments.first?.data, Data([2]))
        XCTAssertNil(try inbox.load(in: root))
        XCTAssertEqual(first.consume(for: firstID)?.attachments.first?.data, Data([1]))
        XCTAssertNil(ShareExtensionStore.loadAttachmentData(file, in: root))
    }

    func test_receive_emptyInbox_preservesPendingDestinationAndFile() throws {
        let receiver = ReceiveShareUseCase(manager: FileShareManager(root: root, inbox: inbox))
        let destination = UUID()
        _ = try writeShare(at: Date())
        receiver.receive(for: destination)
        try FileManager.default.removeItem(at: root.appending(component: "share_pending.json"))

        receiver.receive(for: UUID())

        XCTAssertEqual(receiver.destinationID, destination)
        XCTAssertEqual(receiver.consume(for: destination)?.attachments.first?.data, Data([1]))
    }

    func test_receive_sameDeliveryTwice_releasesBothReservationsAfterConsumption() throws {
        let receiver = ReceiveShareUseCase(manager: FileShareManager(root: root, inbox: inbox))
        let destination = UUID()
        let item = try writeShare(at: Date())
        let file = try XCTUnwrap(item.attachments.first)
        receiver.receive(for: UUID())
        receiver.receive(for: destination)

        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(component: "share_pending.json").path))
        XCTAssertEqual(receiver.consume(for: destination)?.attachments.first?.data, Data([1]))
        XCTAssertNil(ShareExtensionStore.loadAttachmentData(file, in: root))
    }

    func test_windowClosedBeforeConsumption_releasesFilesWithoutRemovingPendingDelivery() throws {
        let manager = FileShareManager(root: root, inbox: inbox)
        let item = try writeShare(at: Date())
        let file = try XCTUnwrap(item.attachments.first)
        var first: ReceiveShareUseCase? = ReceiveShareUseCase(manager: manager)
        first?.receive(for: UUID())
        first = nil
        let replacement = ReceiveShareUseCase(manager: manager)
        let id = UUID()
        replacement.receive(for: id)
        XCTAssertEqual(replacement.consume(for: id)?.attachments.first?.data, Data([1]))
        XCTAssertNil(ShareExtensionStore.loadAttachmentData(file, in: root))
    }

    func test_clear_twoWindowsHoldingSameAttachment_releasesFileAfterLastConsumer() throws {
        let manager = FileShareManager(root: root, inbox: inbox)
        let first = ReceiveShareUseCase(manager: manager)
        let second = ReceiveShareUseCase(manager: manager)
        let firstID = UUID()
        let secondID = UUID()
        let item = try writeShare(at: Date())
        let file = try XCTUnwrap(item.attachments.first)
        first.receive(for: firstID)
        second.receive(for: secondID)

        XCTAssertEqual(first.consume(for: firstID)?.attachments.first?.data, Data([1]))
        XCTAssertNil(try inbox.load(in: root))
        XCTAssertEqual(second.consume(for: secondID)?.attachments.first?.data, Data([1]))
        XCTAssertNil(ShareExtensionStore.loadAttachmentData(file, in: root))
    }

    func test_receive_sameTimestampReplacement_retiresOnlySupersededFiles() throws {
        let receiver = ReceiveShareUseCase(manager: FileShareManager(root: root, inbox: inbox))
        let date = Date(timeIntervalSince1970: 1)
        let first = try writeShare(at: date)
        let file = try XCTUnwrap(first.attachments.first)
        receiver.receive(for: UUID())
        let second = try writeShare(at: date, bytes: Data([2]))
        let secondFile = try XCTUnwrap(second.attachments.first)
        let destination = UUID()

        receiver.receive(for: destination)

        XCTAssertNil(ShareExtensionStore.loadAttachmentData(file, in: root))
        let data = try Data(contentsOf: root.appending(component: "share_pending.json"))
        XCTAssertEqual(try JSONDecoder().decode(ShareExtensionItem.self, from: data), second)
        XCTAssertEqual(receiver.consume(for: destination)?.attachments.first?.data, Data([2]))
        XCTAssertNil(ShareExtensionStore.loadAttachmentData(secondFile, in: root))
    }

    func test_clear_republishedContent_preservesNewIdentityAndReferencedFile() throws {
        let first = try writeShare(at: Date(timeIntervalSince1970: 1))
        let second = ShareExtensionItem(text: nil, url: nil, attachments: first.attachments, createdAt: first.createdAt)
        try ShareExtensionStore.save(second, in: root)

        inbox.clear(first, in: root)

        XCTAssertEqual(try inbox.load(in: root), second)
        let file = try XCTUnwrap(second.attachments.first)
        XCTAssertEqual(ShareExtensionStore.loadAttachmentData(file, in: root), Data([1]))
    }

    func test_clear_legacySharesWithSameDate_matchesFullPayload() throws {
        let url = root.appending(component: "share_pending.json")
        try Data(#"{"text":"first","attachments":[],"createdAt":1}"#.utf8).write(to: url, options: .atomic)
        let first = try XCTUnwrap(inbox.load(in: root))
        XCTAssertNil(first.id)
        try Data(#"{"text":"second","attachments":[],"createdAt":1}"#.utf8).write(to: url, options: .atomic)

        inbox.clear(first, in: root)

        let second = try XCTUnwrap(inbox.load(in: root))
        XCTAssertEqual(second.text, "second")
        inbox.clear(second, in: root)
        XCTAssertNil(try inbox.load(in: root))
    }

    func test_clear_unreadableReplacement_keepsInboxAndPotentiallyReferencedFiles() throws {
        let first = try writeShare(at: Date())
        let file = try XCTUnwrap(first.attachments.first)
        let url = root.appending(component: "share_pending.json")
        let invalid = Data("{".utf8)
        try invalid.write(to: url, options: .atomic)

        inbox.clear(first, in: root)

        XCTAssertEqual(try Data(contentsOf: url), invalid)
        XCTAssertEqual(ShareExtensionStore.loadAttachmentData(file, in: root), Data([1]))
    }

    func test_load_afterRelaunch_removesOrphansButKeepsPendingAndUnpublishedFiles() throws {
        let previous = try writeShare(at: Date(timeIntervalSince1970: 1))
        let orphan = try XCTUnwrap(previous.attachments.first)
        let oldFile = root.appending(path: orphan.relativePath)
        try FileManager.default.setAttributes([.modificationDate: previous.createdAt], ofItemAtPath: oldFile.path)
        let current = try writeShare(at: Date(timeIntervalSince1970: 2))
        let pending = try XCTUnwrap(current.attachments.first)
        try FileManager.default.setAttributes(
            [.modificationDate: current.createdAt], ofItemAtPath: root.appending(path: pending.relativePath).path
        )
        let next = root.appending(path: "SharePending/\(UUID().uuidString).jpg")
        try Data([2]).write(to: next)

        XCTAssertEqual(try inbox.load(in: root), current)

        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFile.path))
        XCTAssertEqual(ShareExtensionStore.loadAttachmentData(pending, in: root), Data([1]))
        XCTAssertEqual(try Data(contentsOf: next), Data([2]))
    }

    func test_load_laterInSameProcess_reapsExpiredOrphanAndKeepsAllWindowAttachments() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let orphan = try ShareExtensionStore.writeAttachmentData(Data([0]), fileName: "orphan.pdf", in: root)
        let orphanURL = root.appending(path: orphan)
        try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: orphanURL.path)
        let first = try writeShare(at: start)
        let firstFile = try XCTUnwrap(first.attachments.first)
        try FileManager.default.setAttributes(
            [.modificationDate: start], ofItemAtPath: root.appending(path: firstFile.relativePath).path
        )
        XCTAssertEqual(try inbox.load(in: root, now: start), first)
        XCTAssertEqual(try Data(contentsOf: orphanURL), Data([0]))

        let later = start.addingTimeInterval(90_000)
        let second = try writeShare(at: later, bytes: Data([2]))
        let secondFile = try XCTUnwrap(second.attachments.first)
        XCTAssertEqual(try inbox.load(in: root, now: later), second)

        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanURL.path))
        XCTAssertEqual(ShareExtensionStore.loadAttachmentData(secondFile, in: root), Data([2]))
        inbox.clear(second, in: root)
        XCTAssertEqual(ShareExtensionStore.loadAttachmentData(firstFile, in: root), Data([1]))
        inbox.clear(first, in: root)
        XCTAssertNil(ShareExtensionStore.loadAttachmentData(firstFile, in: root))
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
        inbox.clear(item, in: root)
        XCTAssertEqual(try Data(contentsOf: url), Data([2]))
    }

    private func writeShare(at date: Date, bytes: Data = Data([1])) throws -> ShareExtensionItem {
        let path = try ShareExtensionStore.writeAttachmentData(bytes, fileName: "file.pdf", in: root)
        let file = ShareExtensionItem.Attachment(fileName: "file.pdf", mimeType: "application/pdf", relativePath: path)
        let item = ShareExtensionItem(text: nil, url: nil, attachments: [file], createdAt: date)
        try ShareExtensionStore.save(item, in: root)
        return item
    }
}

@MainActor
private final class FileShareManager: ShareManagerProtocol {
    var hasPendingShare = true
    private let root: URL
    private let inbox: ShareExtensionStore.Inbox

    init(root: URL, inbox: ShareExtensionStore.Inbox) {
        self.root = root
        self.inbox = inbox
    }

    func load() throws -> ShareExtensionItem? { try inbox.load(in: root) }

    func loadAttachmentData(_ attachment: ShareExtensionItem.Attachment) -> Data? {
        ShareExtensionStore.loadAttachmentData(attachment, in: root)
    }

    func release(_ item: ShareExtensionItem) {
        inbox.release(item)
    }

    func clear(_ item: ShareExtensionItem) {
        inbox.clear(item, in: root)
    }
}
