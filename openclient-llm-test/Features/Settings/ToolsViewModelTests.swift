//
//  ToolsViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 11/09/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation
import XCTest
@testable import openclient_llm

@MainActor
final class ToolsViewModelTests: XCTestCase {
    func test_send_externalChangeAndReopen_refreshesLiveTools() async {
        let settings = MockSettingsManager()
        let sut = ToolsViewModel(builtIns: ManageBuiltInToolsUseCase(settings: settings))
        sut.send(.viewAppeared)
        let changed = expectation(description: "Tools refreshed")
        withObservationTracking { _ = sut.state } onChange: { changed.fulfill() }
        settings.disabledBuiltInTools = [.webSearch]
        NotificationCenter.default.post(name: .builtInToolSettingsDidChange, object: nil)
        await fulfillment(of: [changed], timeout: 1)
        guard case .loaded(let updated) = sut.state else { return XCTFail("Missing tools") }
        XCTAssertFalse(updated.enabledTools.contains(.webSearch))

        sut.send(.viewDisappeared)
        settings.disabledBuiltInTools = []
        sut.send(.viewAppeared)
        XCTAssertEqual(sut.state, .loaded(.init(enabledTools: Set(BuiltInTool.allCases))))
    }

    func test_send_viewAppeared_loadsSavedToolPreferences() {
        // Given
        let settings = MockSettingsManager()
        settings.disabledBuiltInTools = [.saveMemory, .generateImage]
        let sut = ToolsViewModel(builtIns: ManageBuiltInToolsUseCase(settings: settings))

        // When
        sut.send(.viewAppeared)

        // Then
        XCTAssertEqual(sut.state, .loaded(.init(
            enabledTools: Set(BuiltInTool.allCases).subtracting([.saveMemory, .generateImage])
        )))
    }

    func test_send_toolToggled_persistsOnlySelectedToolAndUpdatesState() {
        // Given
        let settings = MockSettingsManager()
        let sut = ToolsViewModel(builtIns: ManageBuiltInToolsUseCase(settings: settings))
        sut.send(.viewAppeared)

        // When
        sut.send(.toolToggled(.deleteMemory, enabled: false))

        // Then
        XCTAssertEqual(settings.disabledBuiltInTools, [.deleteMemory])
        XCTAssertEqual(sut.state, .loaded(.init(
            enabledTools: Set(BuiltInTool.allCases).subtracting([.deleteMemory])
        )))
    }

    func test_send_reenableTool_restoresSavedPreference() {
        // Given
        let settings = MockSettingsManager()
        settings.disabledBuiltInTools = [.currentDatetime]
        let sut = ToolsViewModel(builtIns: ManageBuiltInToolsUseCase(settings: settings))
        sut.send(.viewAppeared)

        // When
        sut.send(.toolToggled(.currentDatetime, enabled: true))
        let reopened = ToolsViewModel(builtIns: ManageBuiltInToolsUseCase(settings: settings))
        reopened.send(.viewAppeared)

        // Then
        XCTAssertTrue(settings.disabledBuiltInTools.isEmpty)
        XCTAssertEqual(reopened.state, .loaded(.init(enabledTools: Set(BuiltInTool.allCases))))
    }
}
