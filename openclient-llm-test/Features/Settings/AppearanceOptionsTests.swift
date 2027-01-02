//
//  AppearanceOptionsTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class AppearanceOptionsTests: XCTestCase {
    func test_bubbleColors_englishAndSpanish_orderPresetsByTitleAndKeepCustomLast() {
        let english = AppearanceOptions(locale: Locale(identifier: "en-US"))
        let spanish = AppearanceOptions(locale: Locale(identifier: "es-ES"))

        XCTAssertEqual(english.bubbleColors.map(\.id), [.blue, .gray, .green, .orange, .purple, .custom])
        XCTAssertEqual(spanish.bubbleColors.map(\.id), [.blue, .gray, .orange, .purple, .green, .custom])
        XCTAssertEqual(
            spanish.bubbleColors.map(\.title),
            ["Azul", "Gris", "Naranja", "Púrpura", "Verde", "Personalizado"]
        )
        XCTAssertEqual(english.textColors.map(\.id), [.automatic, .black, .white])
        XCTAssertEqual(spanish.textColors.map(\.id), [.automatic, .white, .black])
    }

    func test_bubbleColors_allAppLanguages_keepCustomLast() {
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertFalse(languages.isEmpty)
        for language in languages {
            let options = AppearanceOptions(locale: Locale(identifier: language))
            XCTAssertEqual(options.bubbleColors.last?.id, .custom, language)
            XCTAssertEqual(Set(options.bubbleColors.map(\.id)).count, 6, language)
        }
    }

    func test_rows_allAppLanguages_sortIncludingThemeAndKeepMessageColorsTogether() {
        for language in Bundle.main.localizations where language != "Base" {
            let locale = Locale(identifier: language)
            let rows = AppearanceOptions(locale: locale).rows
            XCTAssertEqual(Set(rows.map(\.id)), [.theme, .appIcon, .messageColors], language)
            let titles = rows.map(\.title)
            XCTAssertEqual(titles, titles.sorted {
                $0.compare($1, options: .caseInsensitive, locale: locale) == .orderedAscending
            }, language)
        }
    }

    func test_rows_englishAndSpanish_orderColorGroupByBubbleTitle() {
        let english = AppearanceOptions(locale: Locale(identifier: "en-US"))
        let spanish = AppearanceOptions(locale: Locale(identifier: "es-ES"))

        XCTAssertEqual(english.rows.map(\.id), [.appIcon, .messageColors, .theme])
        XCTAssertEqual(spanish.rows.map(\.id), [.messageColors, .appIcon, .theme])
        XCTAssertEqual(spanish.rows.first?.title, "Color de las burbujas")
    }
}
