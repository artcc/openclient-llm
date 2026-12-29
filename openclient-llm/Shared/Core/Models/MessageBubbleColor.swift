//
//  MessageBubbleColor.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct MessageBubbleColor: RawRepresentable, Equatable, Sendable {
    enum Selection: String, Sendable {
        case blue, purple, green, orange, gray, custom
    }

    enum TextColor: String, Sendable {
        case automatic, white, black
    }

    struct Resolved {
        let background: Color
        let foreground: Color
        let hasLowContrast: Bool
    }

    var selection: Selection
    var textColor: TextColor = .automatic
    private var red: UInt8 = 10
    private var green: UInt8 = 132
    private var blue: UInt8 = 255

    init(selection: Selection = .blue) {
        self.selection = selection
    }

    init(custom: Color.Resolved) {
        func channel(_ value: Float) -> UInt8 {
            UInt8((min(1, max(0, value)) * 255).rounded())
        }

        selection = .custom
        red = channel(custom.red)
        green = channel(custom.green)
        blue = channel(custom.blue)
    }

    mutating func updateCustomColor(_ color: MessageBubbleColor) {
        red = color.red
        green = color.green
        blue = color.blue
    }

    // Keep the last custom color when switching presets, in one observable preference.
    var rawValue: String {
        "\(selection.rawValue):\(red):\(green):\(blue):\(textColor.rawValue)"
    }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: ":", omittingEmptySubsequences: false)
        guard (4...5).contains(parts.count), let selection = Selection(rawValue: String(parts[0])),
              let red = UInt8(parts[1]), let green = UInt8(parts[2]), let blue = UInt8(parts[3]) else { return nil }
        if parts.count == 5 {
            guard let textColor = TextColor(rawValue: String(parts[4])) else { return nil }
            self.textColor = textColor
        }
        self.selection = selection
        self.red = red
        self.green = green
        self.blue = blue
    }

    var background: Color {
        switch selection {
        case .blue: .appAccent
        case .purple: .purple
        case .green: .green
        case .orange: .orange
        case .gray: .gray.mix(with: .primary, by: 0.25)
        case .custom: Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
        }
    }

    func resolved(in environment: EnvironmentValues) -> Resolved {
        var fill = background.resolve(in: environment)
        fill.opacity = 1
        // WCAG relative luminance uses linear sRGB.
        let luminance = 0.2126 * fill.linearRed + 0.7152 * fill.linearGreen + 0.0722 * fill.linearBlue
        let blackContrast = (luminance + 0.05) / 0.05
        let whiteContrast = 1.05 / (luminance + 0.05)
        let useBlack = switch textColor {
        case .automatic: blackContrast >= whiteContrast
        case .white: false
        case .black: true
        }
        return Resolved(
            background: Color(fill),
            foreground: useBlack ? .black : .white,
            hasLowContrast: (useBlack ? blackContrast : whiteContrast) < 4.5
        )
    }
}
