//
//  SpeechTextSegments.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated enum SpeechTextSegments {
    private static let shortMessageLimit = 300
    private static let firstGroupTarget = 120
    private static let laterGroupTarget = 400
    private static let periods: Set<Character> = [".", "。", "．"]
    private static let closingMarks: Set<Character> = ["\"", "'", "”", "’", "»", ")", "]", "}", "」", "』", "）", "】"]
    private static let abbreviations: Set<String> = [
        "dr", "dra", "ee", "ej", "etc", "fig", "jr", "mme", "mr", "mrs", "ms", "núm", "p", "prof", "sr", "sra",
        "srta", "ud", "uds", "uu", "vs"
    ]

    static func split(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        guard text.count > shortMessageLimit else { return [text] }

        var groups: [String] = []
        var groupStart = text.startIndex
        var groupLength = 0
        var sentenceStart = text.startIndex
        for end in sentenceEnds(in: text) {
            let length = text[sentenceStart..<end].count
            let target = groups.isEmpty ? firstGroupTarget : laterGroupTarget
            if groupLength > 0, groupLength + length > target {
                groups.append(String(text[groupStart..<sentenceStart]))
                groupStart = sentenceStart
                groupLength = 0
            }
            groupLength += length
            sentenceStart = end
        }

        groups.append(String(text[groupStart...]))
        return groups
    }

    private static func sentenceEnds(in text: String) -> [String.Index] {
        guard let lastContent = text.lastIndex(where: { !$0.isWhitespace }) else { return [text.endIndex] }
        // Explicit URL tokens can contain ideographic domain separators that Foundation reads as sentence ends.
        var links = text.ranges(of: #/(?i:https?://|www[.。．])[^\s<>"「」『』]+/#)[...]
        var ends: [String.Index] = []
        let options: String.EnumerationOptions = [.bySentences, .substringNotRequired]
        text.enumerateSubstrings(in: text.startIndex..., options: options) { _, range, _, _ in
            let candidate = text[range]
            guard let last = candidate.lastIndex(where: { !$0.isWhitespace }), last < lastContent,
                  let period = candidate[...last].lastIndex(where: { !closingMarks.contains($0) }),
                  periods.contains(text[period]), period > range.lowerBound else { return }

            let end = text.index(after: last)
            while let link = links.first, link.upperBound <= end { links.removeFirst() }
            if let link = links.first, link.contains(period) { return }

            let previous = text[text.index(before: period)]
            guard !previous.isWhitespace, !periods.contains(previous), previous != "…" else { return }
            if text[period] == "." {
                guard !isAbbreviation(in: text, before: period) else { return }
                if previous.isNumber, isListMarker(in: text, before: period) { return }
            }
            ends.append(end)
        }
        ends.append(text.endIndex)
        return ends
    }

    private static func isAbbreviation(in text: String, before period: String.Index) -> Bool {
        var start = period
        while start > text.startIndex {
            let previous = text.index(before: start)
            guard text[previous].isLetter else { break }
            start = previous
        }
        let word = text[start..<period]
        if word.count == 1, let initial = word.first {
            if initial.isUppercase { return true }
            // The final initial in dotted abbreviations such as "e.g." and "i.e.".
            if start > text.startIndex, text[text.index(before: start)] == "." { return true }
        }
        return abbreviations.contains(word.lowercased())
    }

    private static func isListMarker(in text: String, before period: String.Index) -> Bool {
        let linePrefix = text[..<period].reversed().drop { $0.isNumber || $0 == "." }
        let previous = linePrefix.first { $0.isNewline || (!$0.isWhitespace && $0 != ">") }
        return previous == nil || previous?.isNewline == true
    }
}
