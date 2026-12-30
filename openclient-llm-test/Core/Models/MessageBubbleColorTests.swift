//
//  MessageBubbleColorTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI
import XCTest
@testable import openclient_llm

@MainActor
final class MessageBubbleColorTests: XCTestCase {
    func test_resolved_presetsInBothAppearances_meetTextContrastMinimum() {
        var environment = EnvironmentValues()
        for selection in [MessageBubbleColor.Selection.blue, .purple, .green, .orange, .gray] {
            let color = MessageBubbleColor(selection: selection)
            for scheme in [ColorScheme.light, .dark] {
                environment.colorScheme = scheme
                let colors = color.resolved(in: environment)
                let background = colors.background.resolve(in: environment)
                let foreground = colors.foreground.resolve(in: environment)

                XCTAssertEqual(background.opacity, 1)
                XCTAssertFalse(colors.hasLowContrast)
                let light = max(luminance(foreground), luminance(background))
                let dark = min(luminance(foreground), luminance(background))
                XCTAssertGreaterThanOrEqual((light + 0.05) / (dark + 0.05), 4.5, "\(selection) \(scheme)")
            }
        }
    }

    func test_resolved_customColors_selectsForegroundAcrossContrastBoundary() {
        let environment = EnvironmentValues()
        for (byte, expected) in [(0, Color.white), (117, .white), (118, .black), (255, .black)] {
            let gray = Color(.sRGB, white: Double(byte) / 255, opacity: 0.4)
            let color = MessageBubbleColor(custom: gray.resolve(in: environment))

            let colors = color.resolved(in: environment)

            XCTAssertEqual(colors.foreground, expected, "Gray \(byte)")
            XCTAssertEqual(colors.background.resolve(in: environment).opacity, 1)
        }
    }

    func test_resolved_customColor_preservesSRGBChannelsAcrossAppearances() {
        var environment = EnvironmentValues()
        environment.colorScheme = .light
        let input = Color(.sRGB, red: 0.2, green: 0.8, blue: 0.4)
        let color = MessageBubbleColor(custom: input.resolve(in: environment))

        environment.colorScheme = .dark
        let colors = color.resolved(in: environment)
        let background = colors.background.resolve(in: environment)

        XCTAssertEqual(background.red, 0.2, accuracy: 0.001)
        XCTAssertEqual(background.green, 0.8, accuracy: 0.001)
        XCTAssertEqual(background.blue, 0.4, accuracy: 0.001)
        XCTAssertEqual(colors.foreground, .black)
    }

    func test_resolved_manualTextColor_honorsSelectionAndReportsLowContrast() {
        let environment = EnvironmentValues()
        for background in [Color.white, .black] {
            var color = MessageBubbleColor(custom: background.resolve(in: environment))
            for selection in [MessageBubbleColor.TextColor.white, .black] {
                color.textColor = selection
                let expected: Color = selection == .white ? .white : .black

                let resolved = color.resolved(in: environment)

                XCTAssertEqual(resolved.foreground, expected)
                XCTAssertEqual(resolved.hasLowContrast, expected == background)
            }
        }
    }

    func test_resolved_whiteText_warnsOnlyBelowMinimumContrast() {
        let environment = EnvironmentValues()
        for byte in [118, 119] {
            let gray = Color(.sRGB, white: Double(byte) / 255)
            var color = MessageBubbleColor(custom: gray.resolve(in: environment))
            color.textColor = .white

            XCTAssertEqual(color.resolved(in: environment).hasLowContrast, byte == 119)
        }
    }

    private func luminance(_ color: Color.Resolved) -> Double {
        func linear(_ channel: Float) -> Double {
            let value = Double(channel)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }
}
