//
//  SpeechTextSegmentsTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 08/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class SpeechTextSegmentsTests: XCTestCase {
    func test_split_shortMessageLimit_appliesToWholeMessageInCharacters() {
        let sentence = String(repeating: "👩🏽‍💻", count: 119) + "."
        let tail = " É" + String(repeating: "é", count: 178)

        XCTAssertEqual(SpeechTextSegments.split(sentence + tail), [sentence + tail])
        XCTAssertEqual(SpeechTextSegments.split(sentence + tail + "é"), [sentence, tail + "é"])
    }

    func test_split_groupTargets_packWholeSentencesUpToEachTarget() {
        let first = String(repeating: "a", count: 59) + "."
        let second = " B" + String(repeating: "b", count: 57) + "."
        let later = " C" + String(repeating: "c", count: 197) + "."
        let final = "\nResto sin punto"

        let groups = SpeechTextSegments.split(first + second + later + later + final)

        XCTAssertEqual(groups, [first + second, later + later, final])
    }

    func test_split_longTextWithoutPeriods_preservesEverythingInOneGroup() {
        let text = String(repeating: "¿También aquí? Oui！\n\n再见？\tWait… ", count: 40)

        XCTAssertEqual(SpeechTextSegments.split(text), [text])
    }

    func test_split_emptyOrWhitespaceInput_preservesContent() {
        let whitespace = String(repeating: " \n\t", count: 120)

        XCTAssertEqual(SpeechTextSegments.split(""), [])
        XCTAssertEqual(SpeechTextSegments.split(whitespace), [whitespace])
    }

    func test_split_falsePeriods_keepOversizedSentenceIntact() {
        let prefix = String(repeating: "Intro ", count: 85)
        let sentence = prefix + "\n  1. La Dra. García y J. Smith comparan 3.14 y ３．１４, p. ej. en "
            + "https://example.org/v1.2/index.html o www．example．org... luego siguen."
        let tail = " Ahora sí."

        XCTAssertEqual(SpeechTextSegments.split(sentence + tail), [sentence, tail])
    }

    func test_split_multilingualBoundaries_preserveQuotesWhitespaceAndFinalFragment() {
        let japanese = "「" + String(repeating: "続く", count: 65) + "。」"
        let chinese = String(repeating: "你好", count: 205) + "．"
        let tail = "下一句\t\n e\u{301} 👨‍👩‍👧  "
        let text = japanese + chinese + tail

        let groups = SpeechTextSegments.split(text)

        XCTAssertEqual(groups, [japanese, chinese, tail])
        XCTAssertEqual(Array(groups.joined().utf8), Array(text.utf8))
    }

    func test_split_abbreviationsAndNumberedListMarkers_doNotEndTheSentence() {
        let prefix = String(repeating: "Inicio ", count: 50)
        let tail = " Siguiente frase."
        for phrase in [
            "Consulte el art. 5 antes de continuar.",
            "Read chapter no. 5 before continuing.",
            "\n1.2. Configuración del proyecto.",
            "\n> 1. Primer elemento."
        ] {
            let sentence = prefix + phrase
            XCTAssertEqual(SpeechTextSegments.split(sentence + tail), [sentence, tail], phrase)
        }
    }

    func test_split_internationalDomains_keepInternalPeriodsButAllowSentenceBoundaries() {
        let prefix = String(repeating: "Inicio ", count: 50)
        let tail = " Siguiente frase."
        for phrase in [
            "Visita https://例子。中国 para continuar.",
            "Visita https://api2．example para continuar.",
            "Visita https://例子。中国."
        ] {
            let sentence = prefix + phrase
            XCTAssertEqual(SpeechTextSegments.split(sentence + tail), [sentence, tail], phrase)
        }

        XCTAssertEqual(SpeechTextSegments.split(prefix + "例子。中国"), [prefix + "例子。", "中国"])
        let link = "https://例子。中国"
        XCTAssertEqual(SpeechTextSegments.split(prefix + "例子。" + link), [prefix + "例子。", link])
    }

    func test_split_trailingWhitespaceAfterPeriod_staysWithFinalSentence() {
        let sentence = String(repeating: "word ", count: 110) + "fin."
        let text = sentence + "  \r\n"

        XCTAssertEqual(SpeechTextSegments.split(text), [text])
    }
}
