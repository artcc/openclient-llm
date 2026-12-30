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
        let english = AppearanceOptions(locale: Locale(identifier: "en-US"), showsCustomColor: false)
        let spanish = AppearanceOptions(locale: Locale(identifier: "es-ES"), showsCustomColor: false)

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
            let options = AppearanceOptions(locale: Locale(identifier: language), showsCustomColor: true)
            XCTAssertEqual(options.bubbleColors.last?.id, .custom, language)
            XCTAssertEqual(Set(options.bubbleColors.map(\.id)).count, 6, language)
        }
    }

    func test_rows_allAppLanguages_keepThemeFirstWithOrWithoutCustomColor() {
        for language in Bundle.main.localizations where language != "Base" {
            let locale = Locale(identifier: language)
            for showsCustomColor in [false, true] {
                let options = AppearanceOptions(locale: locale, showsCustomColor: showsCustomColor)
                XCTAssertEqual(options.rows.first?.id, .theme, language)
            }
        }
    }

    func test_rows_localizedTitles_includeCustomColorOnlyWhenSelected() {
        let english = AppearanceOptions(locale: Locale(identifier: "en-US"), showsCustomColor: false)
        let spanish = AppearanceOptions(locale: Locale(identifier: "es-ES"), showsCustomColor: true)

        XCTAssertEqual(english.rows.map(\.id), [.theme, .appIcon, .bubbleColor, .textColor])
        XCTAssertEqual(spanish.rows.map(\.id), [.theme, .bubbleColor, .textColor, .customColor, .appIcon])
    }
}
