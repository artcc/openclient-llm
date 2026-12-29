//
//  ModelCatalogSectionTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ModelCatalogSectionTests: XCTestCase {
    func test_sorted_englishAndSpanish_orderSectionsByDisplayedTitle() {
        let english = ModelCatalogSection.sorted(locale: Locale(identifier: "en-US"))
        let spanish = ModelCatalogSection.sorted(locale: Locale(identifier: "es-ES"))

        XCTAssertEqual(
            english.map(\.id),
            [.cloud, .imageAndVision, .local, .onDevice, .realtime, .speechToText, .textToSpeech]
        )
        XCTAssertEqual(
            spanish.map(\.id),
            [.cloud, .onDevice, .imageAndVision, .local, .textToSpeech, .realtime, .speechToText]
        )
        XCTAssertEqual(
            spanish.map(\.title),
            ["Cloud", "En el dispositivo", "Imagen y visión", "Local", "Texto a voz", "Tiempo real", "Voz a texto"]
        )
    }

    func test_sorted_allAppLanguages_keepUniqueSectionIdentitiesAndLocalizedOrder() {
        for language in Bundle.main.localizations where language != "Base" {
            let locale = Locale(identifier: language)
            let sections = ModelCatalogSection.sorted(locale: locale)

            XCTAssertEqual(Set(sections.map(\.id)).count, 7, language)
            for (first, second) in zip(sections, sections.dropFirst()) {
                XCTAssertEqual(
                    first.title.compare(second.title, options: .caseInsensitive, locale: locale),
                    .orderedAscending, language
                )
            }
        }
    }
}
