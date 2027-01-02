//
//  AppearanceOptions.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

struct AppearanceOptions {
    enum Row {
#if os(iOS)
        case appIcon
#elseif os(macOS)
        case menuBar
#endif
        case theme, messageColors
    }

    struct Item<ID: Hashable>: Identifiable {
        let id: ID
        let title: String
    }

    let rows: [Item<Row>]
    let bubbleColors: [Item<MessageBubbleColor.Selection>]
    let textColors: [Item<MessageBubbleColor.TextColor>]

    init(locale: Locale) {
        func localized(_ title: LocalizedStringResource) -> String {
            var resource = title
            resource.locale = locale
            return String(localized: resource)
        }

        func sorted<ID>(_ options: [(ID, LocalizedStringResource)]) -> [Item<ID>] {
            options.map { id, title in
                Item(id: id, title: localized(title))
            }.sorted {
                $0.title.compare($1.title, options: .caseInsensitive, locale: locale) == .orderedAscending
            }
        }

        var settings: [(Row, LocalizedStringResource)] = [
            (.theme, "Theme"),
            (.messageColors, "Message Bubble Color")
        ]
#if os(iOS)
        settings.append((.appIcon, "App Icon"))
#elseif os(macOS)
        settings.append((.menuBar, "Show in Menu Bar"))
#endif
        rows = sorted(settings)
        bubbleColors = sorted([
            (.blue, "Blue"),
            (.purple, "Purple"),
            (.green, "Green"),
            (.orange, "Orange"),
            (.gray, "Gray")
        ]) + [Item(id: .custom, title: localized("Custom"))]
        textColors = sorted([
            (.automatic, "Automatic"),
            (.white, "White"),
            (.black, "Black")
        ])
    }
}
