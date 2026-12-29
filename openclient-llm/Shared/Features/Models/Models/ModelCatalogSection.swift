//
//  ModelCatalogSection.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

struct ModelCatalogSection: Identifiable {
    enum Kind {
        case onDevice, local, cloud, imageAndVision, textToSpeech, realtime, speechToText
    }

    let id: Kind
    let title: String

    static func sorted(locale: Locale) -> [Self] {
        let sections: [(Kind, LocalizedStringResource)] = [
            (.onDevice, "On Device"),
            (.local, "Local"),
            (.cloud, "Cloud"),
            (.imageAndVision, "Image and Vision"),
            (.textToSpeech, "Text to Speech"),
            (.realtime, "Realtime"),
            (.speechToText, "Speech to Text")
        ]
        return sections.map { kind, title in
            var resource = title
            resource.locale = locale
            return Self(id: kind, title: String(localized: resource))
        }.sorted {
            $0.title.compare($1.title, options: .caseInsensitive, locale: locale) == .orderedAscending
        }
    }
}
