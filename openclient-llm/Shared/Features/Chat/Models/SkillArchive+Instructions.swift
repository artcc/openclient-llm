//
//  SkillArchive+Instructions.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension SkillArchive {
    static func validateInstructions(_ document: String, name: String) throws {
        guard SkillHubResource.isPortableName(name) else { throw Failure.invalidInstructions }
        let text = document.replacingOccurrences(of: "\r\n", with: "\n")
        let start = text.hasPrefix("\u{FEFF}") ? text.dropFirst() : text[...]
        guard let opening = start.prefixMatch(of: /---[ \t]*\n/),
              let end = start[opening.range.upperBound...].firstMatch(of: /\n---[ \t]*\n/),
              start[..<end.range.lowerBound].utf8.count <= 16 * 1_024,
              !start[end.range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.invalidInstructions
        }

        // Read a restricted YAML mapping. Only the required scalar fields are interpreted;
        // optional metadata (including allowed-tools) is always inert.
        let lines = start[opening.range.upperBound..<end.range.lowerBound]
            .split(separator: "\n", omittingEmptySubsequences: false)
        let fields = try requiredFields(lines)
        guard let declaredName = fields["name"], declaredName.utf8.elementsEqual(name.utf8),
              let description = fields["description"], description.unicodeScalars.count <= 1_024,
              !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.invalidInstructions
        }
    }

    private static func requiredFields(_ lines: [Substring]) throws -> [String: String] {
        var fields: [String: String] = [:]
        var seen: Set<String> = []
        var index = 0
        while index < lines.count {
            try Task.checkCancellation()
            let line = lines[index]
            index += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            guard let separator = line.firstIndex(of: ":") else { throw Failure.invalidInstructions }
            let key = String(line[..<separator])
            let value = line[line.index(after: separator)...]
            guard key.wholeMatch(of: /[A-Za-z0-9_-]+/) != nil, seen.insert(key).inserted,
                  value.isEmpty || value.first == " " || value.first == "\t" else {
                throw Failure.invalidInstructions
            }
            let first = index
            while index < lines.count, lines[index].isEmpty || lines[index].hasPrefix(" ") {
                index += 1
            }
            guard key == "name" || key == "description" else { continue }
            fields[key] = try requiredScalar(value, continuation: lines[first..<index])
        }
        return fields
    }

    private static func requiredScalar(_ value: Substring, continuation: ArraySlice<Substring>) throws -> String {
        var scalar = value.trimmingCharacters(in: .whitespaces)
        if scalar.wholeMatch(of: /[|>][-+]?(?:[ \t]+#.*)?/) != nil {
            return continuation.map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: "\n").trimmingCharacters(in: .newlines)
        }
        let lines = continuation.map { $0.trimmingCharacters(in: .whitespaces) }
        if scalar.hasPrefix("\"") || scalar.hasPrefix("'") {
            return try quotedScalar(([scalar] + lines).joined(separator: "\n"))
        }
        let extra = lines.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        if let comment = scalar.range(of: " #") {
            scalar = scalar[..<comment.lowerBound].trimmingCharacters(in: .whitespaces)
        }
        if !extra.isEmpty {
            scalar = ([scalar] + extra).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        }
        guard let first = scalar.first, !"#&*![]{}|>@`".contains(first),
              !["null", "~"].contains(scalar.lowercased()), !scalar.hasPrefix("- "),
              !scalar.contains(": "), !scalar.hasSuffix(":") else { throw Failure.invalidInstructions }
        return scalar
    }

    private static func quotedScalar(_ text: String) throws -> String {
        // A hash inside the quotes is content, including at the start of a continuation.
        guard let match = text.prefixMatch(of: /"(?:\\(?:.|\n)|[^"\\])*"|'(?:''|[^'])*'/),
              text[match.range.upperBound...].wholeMatch(of: /(?:[ \t]+#.*)?(?:\n(?:#.*)?)*/) != nil else {
            throw Failure.invalidInstructions
        }
        let scalar = text[match.range]
        if scalar.hasPrefix("\"") {
            // Fold ordinary breaks and consume escaped breaks, preserving escaped backslashes.
            let folded = scalar.replacing(/\\(?:.|\n)|\n/) { escape in
                switch escape.output {
                case "\\\n": ""
                case "\n": " "
                default: String(escape.output)
                }
            }
            guard let decoded = try? JSONDecoder().decode(String.self, from: Data(folded.utf8)) else {
                throw Failure.invalidInstructions
            }
            return decoded
        }
        let inner = scalar.dropFirst().dropLast().replacingOccurrences(of: "\n", with: " ")
        return inner.replacingOccurrences(of: "''", with: "'")
    }
}
