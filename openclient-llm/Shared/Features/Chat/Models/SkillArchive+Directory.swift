//
//  SkillArchive+Directory.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension SkillArchive {
    nonisolated struct Member {
        let path: String
        let payload: Range<Int>
        let deflated: Bool
        let size: Int
        let checksum: UInt32
    }

    // Restrict input to single-disk ZIP32. Check the directory and local records together before
    // handing any compressed bytes to the decoder. All offsets are at most UInt32 widened to 64-bit Int.
    nonisolated struct Directory {
        let data: Data

        func files() throws -> [String: Member] {
            let end = try directoryEnd()
            guard try dword(end + 4) == 0 else { throw Failure.invalidArchive }
            let count = try word(end + 10)
            let start = try dword(end + 16)
            guard (1...Limits.entries).contains(count), try word(end + 8) == count else {
                throw Failure.invalidArchive
            }

            var cursor = start
            var remaining = Limits.expanded
            var records: [Range<Int>] = []
            var inventory = Inventory()
            for _ in 0..<count {
                try Task.checkCancellation()
                let record = try readRecord(at: &cursor, before: start)
                guard record.member.size <= Limits.file, record.member.size <= remaining else {
                    throw Failure.limitExceeded
                }
                remaining -= record.member.size
                records.append(record.range)
                try inventory.insert(record.member, attributes: record.attributes)
            }
            guard cursor == end else { throw Failure.invalidArchive }
            var expected = 0
            for range in records.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                guard range.lowerBound == expected else { throw Failure.invalidArchive }
                expected = range.upperBound
            }
            guard expected == start else { throw Failure.invalidArchive }
            return inventory.files
        }

        private func directoryEnd() throws -> Int {
            // ZIP32 permits a trailing comment whose byte count is stored in the final record.
            let last = data.count - 22
            let first = max(0, last - Int(UInt16.max))
            for offset in stride(from: last, through: first, by: -1) where data[offset] == 0x50 {
                if try dword(offset) == 0x06054B50, try word(offset + 20) == last - offset,
                   try dword(offset + 12) + dword(offset + 16) == offset {
                    return offset
                }
            }
            throw Failure.invalidArchive
        }

        private func readRecord(at cursor: inout Int, before limit: Int) throws -> Record {
            let central = cursor
            guard try dword(central) == 0x02014B50, try word(central + 34) == 0 else {
                throw Failure.invalidArchive
            }
            let flags = try word(central + 8)
            let method = try word(central + 10)
            let compressed = try dword(central + 20)
            let size = try dword(central + 24)
            let length = try word(central + 28)
            let local = try dword(central + 42)
            // Only UTF-8, data descriptors and the two DEFLATE option bits are supported.
            let stored = method == 0 && compressed == size && flags & 6 == 0
            guard flags & ~0x080E == 0, stored || (method == 8 && compressed > 0),
                  (1...Limits.path).contains(length), try dword(local) == 0x04034B50,
                  try word(local + 6) == flags, try word(local + 8) == method,
                  try word(local + 26) == length else { throw Failure.invalidArchive }

            let centralName = (central + 46)..<(central + 46 + length)
            let localName = (local + 30)..<(local + 30 + length)
            let extraEnd = try centralName.upperBound + word(central + 30)
            let start = try localName.upperBound + word(local + 28)
            cursor = try extraEnd + word(central + 32)
            guard cursor <= data.count, start + compressed <= limit,
                  data[localName] == data[centralName],
                  let path = String(validating: data[centralName], as: UTF8.self) else { throw Failure.invalidArchive }
            try checkExtras(centralName.upperBound..<extraEnd)
            try checkExtras(localName.upperBound..<start)
            let payload = start..<(start + compressed)
            let end = try checkSizes(central: central, local: local, payloadEnd: payload.upperBound, flags: flags)
            guard end <= limit else { throw Failure.invalidArchive }
            let member = Member(
                path: path,
                payload: payload,
                deflated: method == 8,
                size: size,
                checksum: UInt32(try dword(central + 16))
            )
            return Record(member: member, attributes: try dword(central + 38), range: local..<end)
        }

        private func checkSizes(central: Int, local: Int, payloadEnd: Int, flags: Int) throws -> Int {
            // The CRC, compressed and expanded lengths must agree, including streamed ZIPs.
            let expected = data[(central + 16)..<(central + 28)]
            let header = data[(local + 14)..<(local + 26)]
            if flags & 8 == 0 {
                guard header == expected else { throw Failure.invalidArchive }
                return payloadEnd
            }
            let descriptor = try dword(payloadEnd) == 0x08074B50 ? payloadEnd + 4 : payloadEnd
            guard header == expected || header.allSatisfy({ $0 == 0 }), descriptor + 12 <= data.count,
                  data[descriptor..<(descriptor + 12)] == expected else { throw Failure.invalidArchive }
            return descriptor + 12
        }

        private func checkExtras(_ range: Range<Int>) throws {
            var cursor = range.lowerBound
            while cursor < range.upperBound {
                try Task.checkCancellation()
                // Permit common timestamp and Unix UID/GID fields, never alternate names, links or ZIP64.
                guard cursor + 4 <= range.upperBound,
                      [0x5455, 0x7875, 0x7855, 0x000A].contains(try word(cursor)) else {
                    throw Failure.invalidArchive
                }
                cursor += try 4 + word(cursor + 2)
            }
            guard cursor == range.upperBound else { throw Failure.invalidArchive }
        }

        private func word(_ offset: Int) throws -> Int {
            guard offset + 2 <= data.count else { throw Failure.invalidArchive }
            return Int(data[offset]) | Int(data[offset + 1]) << 8
        }

        private func dword(_ offset: Int) throws -> Int {
            try word(offset) | word(offset + 2) << 16
        }
    }
}

private extension SkillArchive {
    nonisolated struct Record {
        let member: Member
        let attributes: Int
        let range: Range<Int>
    }

    nonisolated struct Inventory {
        private static let extensions = ["md", "markdown", "txt", "json", "yaml", "yml", "csv"]
        var files: [String: Member] = [:]
        private var seen: Set<String> = []
        private var regularFiles: Set<String> = []
        private var parents: Set<String> = []

        mutating func insert(_ member: Member, attributes: Int) throws {
            let path = member.path
            let directory = path.hasSuffix("/")
            let mode = attributes >> 16
            let kind = mode & 0o170000
            guard kind == 0 || kind == (directory ? 0o040000 : 0o100000),
                  attributes & 0x0408 == 0, attributes & 0x10 == 0 || directory,
                  !directory || (member.size == 0 && member.checksum == 0) else { throw Failure.invalidArchive }
            let name = directory ? String(path.dropLast()) : path
            try register(name, directory: directory)
            guard !directory, mode & 0o111 == 0,
                  let suffix = name.lastIndex(of: "."),
                  Self.extensions.contains(name[name.index(after: suffix)...].lowercased()) else { return }
            files[name] = member
        }

        private mutating func register(_ name: String, directory: Bool) throws {
            let forbidden = CharacterSet(charactersIn: "\\:%").union(.controlCharacters).union(.newlines)
            guard !name.isEmpty, name == name.precomposedStringWithCompatibilityMapping,
                  name.rangeOfCharacter(from: forbidden) == nil else {
                throw Failure.invalidArchive
            }
            let key = name.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            guard seen.insert(key).inserted, directory || !parents.contains(key) else { throw Failure.invalidArchive }
            let parts = key.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
            var prefix = ""
            for part in parts {
                guard let component = String(bytes: part, encoding: .utf8),
                      !component.isEmpty, !component.hasSuffix("."),
                      component == component.trimmingCharacters(in: .whitespaces) else {
                    throw Failure.invalidArchive
                }
                if !prefix.isEmpty {
                    guard !regularFiles.contains(prefix) else { throw Failure.invalidArchive }
                    parents.insert(prefix)
                    prefix += "/"
                }
                prefix += component
            }
            if !directory { regularFiles.insert(key) }
        }
    }
}
