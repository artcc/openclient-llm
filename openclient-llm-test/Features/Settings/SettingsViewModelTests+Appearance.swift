//
//  SettingsViewModelTests+Appearance.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI
import XCTest
@testable import openclient_llm

extension SettingsViewModelTests {
    func test_showInMenuBarToggled_loadedSettings_updatesPreferenceImmediately() {
        sut.send(.viewAppeared)

        for enabled in [false, true] {
            sut.send(.showInMenuBarToggled(enabled))

            XCTAssertEqual(sut.showInMenuBar, enabled)
            XCTAssertEqual(mockSettingsManager.showInMenuBar, enabled)
        }
    }

    func test_messageBubbleColorSelected_loadedSettings_updatesPreviewAndPreferenceImmediately() {
        mockSettingsManager.messageBubbleColor = MessageBubbleColor(selection: .purple)
        mockSettingsManager.appTheme = .dark
        sut.send(.viewAppeared)
        guard case .loaded(let initial) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertEqual(initial.messageBubbleColor.selection, .purple)

        sut.send(.messageBubbleColorSelected(.orange))

        guard case .loaded(let updated) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertEqual(updated.messageBubbleColor.selection, .orange)
        XCTAssertEqual(mockSettingsManager.messageBubbleColor, updated.messageBubbleColor)
        XCTAssertEqual(updated.appTheme, .dark)
    }

    func test_messageTextColorSelected_changingBackground_preservesChoiceUntilAutomaticIsSelected() {
        sut.send(.viewAppeared)
        sut.send(.messageTextColorSelected(.white))
        sut.send(.messageBubbleColorSelected(.custom))
        sut.send(.customBubbleColorChanged(MessageBubbleColor(custom: Color.white.resolve(in: .init()))))

        guard case .loaded(let updated) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertEqual(updated.messageBubbleColor.textColor, .white)
        XCTAssertTrue(updated.messageBubbleColor.resolved(in: .init()).hasLowContrast)
        XCTAssertEqual(mockSettingsManager.messageBubbleColor, updated.messageBubbleColor)

        sut.send(.messageTextColorSelected(.automatic))
        guard case .loaded(let restored) = sut.state else { return XCTFail("Expected loaded settings") }
        XCTAssertEqual(restored.messageBubbleColor.resolved(in: .init()).foreground, .black)
        XCTAssertFalse(restored.messageBubbleColor.resolved(in: .init()).hasLowContrast)
        XCTAssertEqual(mockSettingsManager.messageBubbleColor.textColor, .automatic)
    }

    func test_messageBubbleColorSelected_otherWindowEditedCustomColor_preservesLatestValue() {
        sut.send(.viewAppeared)
        let otherWindow = makeSettingsViewModel(isTipJarAvailable: true)
        otherWindow.send(.viewAppeared)
        let custom = MessageBubbleColor(custom: Color.red.resolve(in: EnvironmentValues()))
        otherWindow.send(.messageBubbleColorSelected(.custom))
        otherWindow.send(.customBubbleColorChanged(custom))

        sut.send(.messageBubbleColorSelected(.green))
        otherWindow.send(.customBubbleColorChanged(MessageBubbleColor(custom: Color.black.resolve(in: .init()))))
        otherWindow.send(.messageBubbleColorRefreshed)

        guard case .loaded(let refreshed) = otherWindow.state else { return XCTFail("Expected loaded settings") }
        XCTAssertEqual(refreshed.messageBubbleColor.selection, .green)
        sut.send(.messageBubbleColorSelected(.custom))
        XCTAssertEqual(mockSettingsManager.messageBubbleColor, custom)
    }
}
