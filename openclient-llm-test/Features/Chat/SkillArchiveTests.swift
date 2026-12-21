//
//  SkillArchiveTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
import zlib
@testable import openclient_llm

@MainActor
final class SkillArchiveTests: XCTestCase {
    private let document = "---\nname: example\ndescription: Read examples\n---\nInstructions"
    private var root: File { File("SKILL.md", document) }

    func test_init_storedInstructionsOnly_preservesOriginalTextAndZipSize() throws {
        let text = "\u{FEFF}---\r\nname: 'example'\r\ndescription: >-\r\n  Read examples\r\n"
            + "metadata:\r\n  name: ignored\r\n---\r\nInstructions\r\n"
        let zip = makeZIP([File("SKILL.md", text)])
        let slice = (Data([1, 2]) + zip).dropFirst(2)

        let archive = try SkillArchive(data: slice, name: "example")

        XCTAssertEqual(archive.instructions, text)
        XCTAssertEqual(archive.paths, [])
        XCTAssertEqual(archive.byteCount, zip.count)
    }

    func test_read_deflateAndStoredResources_readsExactListedPathsInParallel() async throws {
        var compressed = File("refs/hello.txt", "hello")
        compressed.deflate = Data([0xCB, 0x48, 0xCD, 0xC9, 0xC9, 0x07, 0x00])
        compressed.flags = 8
        let zip = makeZIP([
            root, File("refs/", "", mode: 0o040755), compressed, File("café.JSON", "{}"),
            File("more.yml", "yes"), File("file.csv", "a,b"), File("other.yaml", "key: value"),
            File("skip.zip", "zip"), File("skip.sh", "script"), File("skip.png", "png"),
            File("exec.txt", "script", mode: 0o100755), File("note.md", "See refs")
        ])
        let archive = try SkillArchive(data: zip, name: "example")

        async let first = archive.read(path: "refs/hello.txt")
        async let second = archive.read(path: "café.JSON")
        async let repeated = archive.read(path: "refs/hello.txt")
        let values = try await [first, second, repeated]

        XCTAssertEqual(values, ["hello", "{}", "hello"])
        XCTAssertEqual(archive.paths, [
            "café.JSON", "file.csv", "more.yml", "note.md", "other.yaml", "refs/hello.txt"
        ])
        for path in ["SKILL.md", "REFS/hello.txt", "cafe\u{301}.JSON", "../note.md", "exec.txt", "skip.sh"] {
            try await assertRejected(archive, path: path)
        }
    }

    func test_init_multiChunkDeflateInstructions_checksCompleteOutput() throws {
        let text = document + String(repeating: "x", count: 40_000)
        var file = File("SKILL.md", text)
        // A final uncompressed block inside a raw DEFLATE stream.
        var block = Data([1])
        let length = UInt16(file.bytes.count)
        block.appendLittleEndian(length)
        block.appendLittleEndian(~length)
        block.append(file.bytes)
        file.deflate = block

        let archive = try SkillArchive(data: makeZIP([file]), name: "example")
        XCTAssertEqual(archive.instructions, text)
    }

    func test_init_invalidInstructions_rejectsPackage() {
        for text in [
            "", "Body", "---\nname: example\n---\nBody",
            "---\nname: example\ndescription: x\n---\n  ",
            "---\nname: other\ndescription: x\n---\nBody",
            "---\nname: example\nname: other\ndescription: x\n---\nBody",
            "---\nmetadata:\n  name: example\ndescription: x\n---\nBody",
            "---\nname: example\ndescription: ''\n---\nBody",
            "---\nname: example\ndescription: [one, two]\n---\nBody",
            "---\nname: example\ndescription:\n  - item\n---\nBody",
            "---\nname: example\ndescription: \(String(repeating: "a", count: 1_025))\n---\nBody"
        ] {
            XCTAssertThrowsError(try SkillArchive(data: makeZIP([File("SKILL.md", text)]), name: "example"))
        }
        var invalid = root
        invalid.bytes.append(0xFF)
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([invalid]), name: "example"))
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([File("dir/SKILL.md", document)]), name: "example"))
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([File("skill.md", document)]), name: "example"))
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([File("SKILL.md", document)]), name: "example"))
    }

    func test_init_yamlCommentsAndFoldedPlainDescription_acceptsOriginalDocument() throws {
        for header in ["First line", ">- # Summary", "| # Summary"] {
            let text = "--- \nname: \"example\" # comment\ndescription: \(header)\n  next line\n---  \nBody"
            let archive = try SkillArchive(data: makeZIP([File("SKILL.md", text)]), name: "example")
            XCTAssertEqual(archive.instructions, text)
        }
    }

    func test_init_multilineQuotedDescription_preservesInstructionsAndChecksClosingQuote() throws {
        for description in [
            "\"Review documents\n  and summarize findings\" # comment",
            "\"Review docu\\\n  ments\"",
            "'Review the user''s\n  #1 document'",
            "\"Review \\\"drafts\\\" #1\n  and #2\""
        ] {
            let text = "---\nname: example\ndescription: \(description)\n---\nBody"
            let archive = try SkillArchive(data: makeZIP([File("SKILL.md", text)]), name: "example")
            XCTAssertEqual(archive.instructions, text)
        }
        for description in ["'Missing\n  end", "\"Closed\" # comment\n  stray text", "'Closed'\n  'again'"] {
            let text = "---\nname: example\ndescription: \(description)\n---\nBody"
            XCTAssertThrowsError(try SkillArchive(data: makeZIP([File("SKILL.md", text)]), name: "example"))
        }
    }

    func test_init_zipComment_requiresExactDeclaredLength() throws {
        var zip = makeZIP([root])
        let comment = Data(String(repeating: "a", count: 40).utf8)
        zip.removeLast(2)
        zip.appendLittleEndian(UInt16(comment.count))
        zip.append(comment)

        XCTAssertEqual(try SkillArchive(data: zip, name: "example").instructions, document)
        XCTAssertThrowsError(try SkillArchive(data: zip.dropLast(), name: "example"))
        XCTAssertThrowsError(try SkillArchive(data: zip + Data([0]), name: "example"))

        // A signature embedded in the comment does not terminate the central directory.
        zip.replaceSubrange((zip.count - 22)..<zip.count, with: Data([0x50, 0x4B, 5, 6]) + Data(count: 18))
        XCTAssertEqual(try SkillArchive(data: zip, name: "example").instructions, document)
    }

    func test_init_unsafePathsOrAmbiguousRecords_rejectsEvenUnlistedFiles() {
        for path in [
            "", "/", "/path", "a//b", "a/../b", "./file", "dir/.", "dir/..", "dir\\file",
            "C:/file", "a\nb", "a\0b", "a\u{202E}b", "%2e%2e/x", "a /b", "foo.", String(repeating: "a", count: 257)
        ] {
            XCTAssertThrowsError(try SkillArchive(data: makeZIP([root, File(path, "")]), name: "example"))
        }
        for files in [
            [root], [File("skill.md", document)], [File("same", ""), File("same/", "")],
            [File("a/b", ""), File("a", "")], [File("A", ""), File("a/b", "")],
            [File("café.txt", ""), File("cafe\u{301}.TXT", "")],
            [File("link", "target", mode: 0o120777)], [File("pipe", "", mode: 0o010600)]
        ] {
            XCTAssertThrowsError(try SkillArchive(data: makeZIP([root] + files), name: "example"))
        }
    }

    func test_init_malformedArchiveOrInconsistentHeaders_rejectsWithoutPartialInventory() {
        let zip = makeZIP([root])
        let central = 30 + "SKILL.md".utf8.count + root.bytes.count
        let end = zip.count - 22
        let offsets = [0, 6, 8, 14, 18, 22, 26, 28, 30, central, central + 28, central + 42, end + 4, end + 8, end + 16]
        for offset in offsets {
            var invalid = zip
            invalid[offset] ^= 0xFF
            XCTAssertThrowsError(try SkillArchive(data: invalid, name: "example"))
        }
        for count in [0, 1, 21, 22, central, end, zip.count - 1] {
            XCTAssertThrowsError(try SkillArchive(data: zip.prefix(count), name: "example"))
        }
        var encrypted = root
        encrypted.flags = 1
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([encrypted]), name: "example"))
        var corrupt = root
        corrupt.badCRC = true
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([corrupt]), name: "example"))
        var overflow = zip
        overflow.replaceSubrange((central + 42)..<(central + 46), with: Data(repeating: 0xFF, count: 4))
        XCTAssertThrowsError(try SkillArchive(data: overflow, name: "example"))
    }

    func test_init_excessiveArchiveCountOrDeclaredSizes_rejectsBeforeResourceReads() {
        var file = File("large.txt", "")
        file.deflate = Data(count: 4 * 1_024 * 1_024)
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([root, file]), name: "example"))
        let emptyFiles = (0..<128).map { File("\($0).txt", "") }
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([root] + emptyFiles), name: "example"))
        file.deflate = Data([3, 0])
        file.declaredSize = 512 * 1_024 + 1
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([root, file]), name: "example"))
        let files = (0..<4).map { index in
            var member = File("\(index).txt", "")
            member.deflate = Data([3, 0])
            member.declaredSize = 512 * 1_024
            return member
        }
        XCTAssertThrowsError(try SkillArchive(data: makeZIP([root] + files), name: "example"))
    }

    func test_read_corruptOrNonTextResources_failsOnlyWhenRequested() async throws {
        var badCRC = File("corrupt.txt", "hello")
        badCRC.badCRC = true
        var invalidUTF8 = File("invalid.md", "")
        invalidUTF8.bytes = Data([0xC0, 0x80])
        let files = [badCRC, invalidUTF8, File("binary.csv", "abc\0"), File("script.txt", "#!/bin/sh")]
        let archive = try SkillArchive(data: makeZIP([root] + files), name: "example")

        XCTAssertEqual(archive.instructions, document)
        XCTAssertEqual(archive.paths, files.map(\.path).sorted())
        for file in files {
            try await assertRejected(archive, path: file.path)
        }
    }

    func test_read_invalidDeflate_rejectsWrongSizesTrailingBytesAndTruncation() async throws {
        let hello = Data([0xCB, 0x48, 0xCD, 0xC9, 0xC9, 0x07, 0x00])
        for (size, payload) in [(4, hello), (6, hello), (5, hello + Data([0])), (5, hello.dropLast())] {
            var file = File("hello.txt", "hello")
            file.deflate = payload
            file.declaredSize = UInt32(size)
            let archive = try SkillArchive(data: makeZIP([root, file]), name: "example")
            try await assertRejected(archive, path: file.path)
        }
    }

    func test_read_cancelledTask_propagatesCancellationEvenForCachedText() async throws {
        let zip = makeZIP([root, File("read.txt", "Text")])
        let archive = try SkillArchive(data: zip, name: "example")
        _ = try await archive.read(path: "read.txt")

        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try SkillArchive(data: zip, name: "example")
                XCTFail("Opening a cancelled archive should fail")
            } catch is CancellationError {}
            return try await archive.read(path: "read.txt")
        }
        do {
            _ = try await cancelled.value
            XCTFail("A cancelled read should fail")
        } catch is CancellationError {}
    }

    private func assertRejected(_ archive: SkillArchive, path: String) async throws {
        do {
            _ = try await archive.read(path: path)
            XCTFail("Unexpectedly read a rejected entry")
        } catch is SkillArchive.Failure {}
    }

    // MARK: - ZIP32 fixtures

    private typealias File = SkillZIPFixture.File

    private func makeZIP(_ files: [File]) -> Data {
        SkillZIPFixture.makeZIP(files)
    }
}

enum SkillZIPFixture {
    struct File {
        let path: String
        let mode: UInt32
        var bytes: Data
        var deflate: Data?
        var flags: UInt16 = 0
        var badCRC = false
        var declaredSize: UInt32?

        init(_ path: String, _ text: String, mode: UInt32 = 0o100644) {
            self.path = path
            self.mode = mode
            bytes = Data(text.utf8)
        }
    }

    private static func sizeFields(_ file: File, payload: Data) -> Data {
        let checksum = file.bytes.withUnsafeBytes { bytes in
            UInt32(zlib.crc32(0, bytes.bindMemory(to: UInt8.self).baseAddress, UInt32(bytes.count)))
        }
        var sizes = Data()
        sizes.appendLittleEndian(file.badCRC ? checksum ^ 1 : checksum)
        sizes.appendLittleEndian(UInt32(payload.count))
        sizes.appendLittleEndian(file.declaredSize ?? UInt32(file.bytes.count))
        return sizes
    }

    static func makeZIP(_ files: [File]) -> Data {
        var zip = Data()
        var directory = Data()
        for file in files {
            let offset = UInt32(zip.count)
            let name = Data(file.path.utf8)
            let payload = file.deflate ?? file.bytes
            let sizes = sizeFields(file, payload: payload)
            var common = Data()
            common.appendLittleEndian(UInt16(20))
            common.appendLittleEndian(file.flags | 0x0800)
            common.appendLittleEndian(UInt16(file.deflate == nil ? 0 : 8))
            common.appendLittleEndian(UInt32(0))

            zip.appendLittleEndian(UInt32(0x04034B50))
            zip.append(common)
            zip.append(file.flags & 8 == 0 ? sizes : Data(count: 12))
            zip.appendLittleEndian(UInt16(name.count))
            zip.appendLittleEndian(UInt16(0))
            zip.append(name)
            zip.append(payload)
            if file.flags & 8 != 0 {
                zip.appendLittleEndian(UInt32(0x08074B50))
                zip.append(sizes)
            }

            directory.appendLittleEndian(UInt32(0x02014B50))
            directory.appendLittleEndian(UInt16(0x0314))
            directory.append(common)
            directory.append(sizes)
            directory.appendLittleEndian(UInt16(name.count))
            directory.append(Data(count: 8))
            directory.appendLittleEndian(file.mode << 16)
            directory.appendLittleEndian(offset)
            directory.append(name)
        }
        let start = UInt32(zip.count)
        zip.append(directory)
        zip.appendLittleEndian(UInt32(0x06054B50))
        zip.appendLittleEndian(UInt32(0))
        zip.appendLittleEndian(UInt16(files.count))
        zip.appendLittleEndian(UInt16(files.count))
        zip.appendLittleEndian(UInt32(directory.count))
        zip.appendLittleEndian(start)
        zip.appendLittleEndian(UInt16(0))
        return zip
    }
}

private extension Data {
    mutating func appendLittleEndian<Value: FixedWidthInteger>(_ value: Value) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
