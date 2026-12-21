//
//  SkillArchive.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import Synchronization
import ZIPFoundation
import zlib

actor SkillArchive {
    nonisolated let instructions: String
    nonisolated let paths: [String]
    nonisolated let byteCount: Int

    private let reservation: Reservation
    private let data: Data
    private let resources: [String: Member]
    private var texts: [String: String] = [:]

    init(data: Data, name: String) throws {
        try Task.checkCancellation()
        guard data.count <= Limits.compressed else { throw Failure.limitExceeded }
        reservation = try Reservation(bytes: data.count + Limits.expanded + Limits.entries * Limits.path)
        // Own a zero-based snapshot even if the caller supplied a slice of a larger buffer.
        let snapshot = data.withUnsafeBytes { Data($0) }
        var files = try Directory(data: snapshot).files()
        guard let root = files.removeValue(forKey: "SKILL.md"), root.path.utf8.elementsEqual("SKILL.md".utf8) else {
            throw Failure.invalidInstructions
        }
        let document = try Self.extract(root, from: snapshot)
        try Self.validateInstructions(document, name: name)
        try Task.checkCancellation()
        instructions = document
        paths = files.keys.sorted()
        byteCount = snapshot.count
        self.data = snapshot
        resources = files
    }

    func read(path: String) throws -> String {
        try Task.checkCancellation()
        guard path.utf8.count <= Limits.path, let member = resources[path],
              member.path.utf8.elementsEqual(path.utf8) else { throw Failure.unknownResource }
        if let text = texts[path] { return text }
        let text = try Self.extract(member, from: data)
        try Task.checkCancellation()
        texts[path] = text
        return text
    }

    nonisolated enum Failure: Error {
        case invalidArchive, invalidInstructions, invalidText, limitExceeded, unknownResource
    }

    nonisolated enum Limits {
        static let compressed = 4 * 1_024 * 1_024
        static let entries = 128
        static let path = 256
        static let file = 512 * 1_024
        static let expanded = 2 * 1_024 * 1_024
    }

    // Reserve the entire potential text cache before parsing, including for concurrent inspections.
    private nonisolated final class Reservation: Sendable {
        static let remaining = Mutex(32 * 1_024 * 1_024)
        let bytes: Int

        init(bytes: Int) throws {
            try Self.remaining.withLock { available in
                guard bytes <= available else { throw Failure.limitExceeded }
                available -= bytes
            }
            self.bytes = bytes
        }

        deinit {
            Self.remaining.withLock { $0 += bytes }
        }
    }

    private static func extract(_ member: Member, from data: Data) throws -> String {
        try Task.checkCancellation()
        let bytes = try member.deflated ? inflate(member, from: data) : data.subdata(in: member.payload)
        guard bytes.count == member.size, bytes.crc32(checksum: 0) == member.checksum else {
            throw Failure.invalidArchive
        }
        guard let text = String(validating: bytes, as: UTF8.self),
              !text.unicodeScalars.contains(where: {
                  $0.properties.generalCategory == .control && $0 != "\n" && $0 != "\r" && $0 != "\t"
              }),
              !text.hasPrefix("#!"), !text.hasPrefix("\u{FEFF}#!") else { throw Failure.invalidText }
        try Task.checkCancellation()
        return text
    }

    // Require an explicit stream end and exact input consumption, including for empty files.
    private static func inflate(_ member: Member, from data: Data) throws -> Data {
        var stream = z_stream()
        let length = Int32(MemoryLayout<z_stream>.size)
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, length) == Z_OK else { throw Failure.invalidArchive }
        defer { inflateEnd(&stream) }

        // The extra byte lets inflate consume the end marker at the declared limit and detects excess output.
        var output = Data(count: member.size + 1)
        try data.withUnsafeBytes { source in
            guard let start = source.bindMemory(to: UInt8.self).baseAddress else { throw Failure.invalidArchive }
            stream.next_in = UnsafeMutablePointer(mutating: start.advanced(by: member.payload.lowerBound))
            stream.avail_in = UInt32(member.payload.count)
            try output.withUnsafeMutableBytes { destination in
                guard let buffer = destination.bindMemory(to: UInt8.self).baseAddress else {
                    throw Failure.invalidArchive
                }
                repeat {
                    try Task.checkCancellation()
                    let offset = Int(stream.total_out)
                    stream.next_out = buffer.advanced(by: offset)
                    stream.avail_out = UInt32(min(16 * 1_024, destination.count - offset))
                    let status = zlib.inflate(&stream, Z_NO_FLUSH)
                    guard stream.total_out <= member.size else { throw Failure.limitExceeded }
                    if status == Z_STREAM_END {
                        guard stream.avail_in == 0, stream.total_out == member.size else {
                            throw Failure.invalidArchive
                        }
                        return
                    }
                    guard status == Z_OK else { throw Failure.invalidArchive }
                } while true
            }
        }
        output.removeLast()
        return output
    }
}
