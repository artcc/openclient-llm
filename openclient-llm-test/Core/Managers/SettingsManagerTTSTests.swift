//
//  SettingsManagerTTSTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 02/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class SettingsManagerTTSTests: XCTestCase {
    // MARK: - Properties

    private var sut: SettingsManager!
    private var mockKeychain: MockKeychainManager!
    private let suiteName = "com.artcc.openclient-llm.test.tts"

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        UserDefaults().removePersistentDomain(forName: suiteName)
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create test UserDefaults")
            return
        }
        mockKeychain = MockKeychainManager()
        sut = SettingsManager(defaults: defaults, keychainManager: mockKeychain)
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
        sut = nil
        mockKeychain = nil

        try await super.tearDown()
    }

    // MARK: - Tests — selectedTTSModelId

    func test_getSelectedTTSModelId_defaultIsNil() {
        XCTAssertNil(sut.getSelectedTTSModelId())
    }

    func test_setSelectedTTSModelId_persistsValue() {
        // When
        sut.setSelectedTTSModelId("tts-1")

        // Then
        XCTAssertEqual(sut.getSelectedTTSModelId(), "tts-1")
    }

    func test_setSelectedTTSModelId_nil_clearsValue() {
        // Given
        sut.setSelectedTTSModelId("tts-1")

        // When
        sut.setSelectedTTSModelId(nil)

        // Then
        XCTAssertNil(sut.getSelectedTTSModelId())
    }

    // MARK: - Tests — selectedTTSVoice

    func test_getSelectedTTSVoice_defaultIsAlloy() {
        XCTAssertEqual(sut.getSelectedTTSVoice(forModelId: "tts-1"), TTSVoice.alloy.rawValue)
    }

    func test_getSelectedTTSVoice_paddedLegacyValue_returnsTrimmedId() {
        sut.defaults.set("\t Studio Voice-7 \n", forKey: "tts_voice_tts-1")

        XCTAssertEqual(sut.getSelectedTTSVoice(forModelId: "tts-1"), "Studio Voice-7")
    }

    func test_getSelectedTTSVoice_blankLegacyValue_returnsAlloy() {
        sut.defaults.set(" \t\n", forKey: "tts_voice_tts-1")

        XCTAssertEqual(sut.getSelectedTTSVoice(forModelId: "tts-1"), TTSVoice.alloy.rawValue)
    }

    func test_setSelectedTTSVoice_blankInput_preservesPreviousVoice() {
        // Given
        sut.setSelectedTTSVoice("nova", forModelId: "tts-1")

        // When
        sut.setSelectedTTSVoice(" \t\n", forModelId: "tts-1")

        // Then
        XCTAssertEqual(sut.getSelectedTTSVoice(forModelId: "tts-1"), "nova")
    }

    func test_getSelectedTTSVoice_differentModelsAreIndependent() {
        // When
        sut.setSelectedTTSVoice("nova", forModelId: "tts-1")
        sut.setSelectedTTSVoice("echo", forModelId: "tts-2")

        // Then
        XCTAssertEqual(sut.getSelectedTTSVoice(forModelId: "tts-1"), "nova")
        XCTAssertEqual(sut.getSelectedTTSVoice(forModelId: "tts-2"), "echo")
    }

    func test_setSelectedTTSVoice_paddedCustomVoiceId_persistsTrimmedId() {
        // When
        sut.setSelectedTTSVoice("  Studio Voice-7\n", forModelId: "tts-el")

        // Then
        XCTAssertEqual(sut.defaults.string(forKey: "tts_voice_tts-el"), "Studio Voice-7")
    }

    // MARK: - Tests — deleteAll

    func test_deleteAll_withMultipleTTSModels_clearsSelectionAndAllVoices() {
        // Given
        sut.setSelectedTTSModelId("tts-1")
        sut.setSelectedTTSVoice("nova", forModelId: "tts-1")
        sut.setSelectedTTSVoice("Custom Voice", forModelId: "removed-model")
        sut.defaults.set("keep", forKey: "other_tts_voice_preference")

        // When
        sut.deleteAll()

        // Then
        XCTAssertNil(sut.getSelectedTTSModelId())
        XCTAssertEqual(sut.getSelectedTTSVoice(forModelId: "tts-1"), TTSVoice.alloy.rawValue)
        XCTAssertEqual(sut.getSelectedTTSVoice(forModelId: "removed-model"), TTSVoice.alloy.rawValue)
        XCTAssertEqual(sut.defaults.string(forKey: "other_tts_voice_preference"), "keep")
    }
}
