//
//  SaveServerConfigurationUseCaseTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class SaveServerConfigurationUseCaseTests: XCTestCase {
    // MARK: - Properties

    private var sut: SaveServerConfigurationUseCase!
    private var mockSettingsManager: MockSettingsManager!

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        mockSettingsManager = MockSettingsManager()
        sut = SaveServerConfigurationUseCase(settingsManager: mockSettingsManager)
    }

    override func tearDown() async throws {
        sut = nil
        mockSettingsManager = nil

        try await super.tearDown()
    }

    // MARK: - Tests

    func test_execute_savesServerURL() {
        // When
        sut.execute(serverURL: "https://example.com", apiKey: "key")

        // Then
        XCTAssertEqual(mockSettingsManager.serverBaseURL, "https://example.com")
    }

    func test_execute_savesAPIKey() {
        // When
        sut.execute(serverURL: "https://example.com", apiKey: "test-key")

        // Then
        XCTAssertEqual(mockSettingsManager.apiKey, "test-key")
    }

    func test_execute_withEmptyValues_savesEmptyStrings() {
        // When
        sut.execute(serverURL: "", apiKey: "")

        // Then
        XCTAssertEqual(mockSettingsManager.serverBaseURL, "")
        XCTAssertEqual(mockSettingsManager.apiKey, "")
    }

    func test_execute_otherWindowConfiguredDifferentServer_doesNotInheritHeaders() {
        // Given
        let otherWindow = SaveServerConfigurationUseCase(settingsManager: mockSettingsManager)
        XCTAssertTrue(otherWindow.execute(
            serverURL: "https://old.example/v1", apiKey: "",
            customHeaders: [ServerHTTPHeader(name: "X-Test", value: "old")], chatIDHeaderName: "X-Chat-ID"
        ))
        XCTAssertEqual(mockSettingsManager.customHeaders.count, 1)
        XCTAssertEqual(mockSettingsManager.chatIDHeaderName, "X-Chat-ID")

        // When
        XCTAssertTrue(sut.execute(serverURL: "https://new.example/v1", apiKey: ""))

        // Then
        XCTAssertEqual(mockSettingsManager.serverBaseURL, "https://new.example/v1")
        XCTAssertTrue(mockSettingsManager.customHeaders.isEmpty)
        XCTAssertNil(mockSettingsManager.chatIDHeaderName)
    }

    func test_execute_differentBasePath_doesNotInheritHeaders() {
        // Given
        mockSettingsManager.serverBaseURL = "https://example.com/first"
        mockSettingsManager.customHeaders = [ServerHTTPHeader(name: "X-Test", value: "first")]
        mockSettingsManager.chatIDHeaderName = "X-Chat-ID"

        // When
        XCTAssertTrue(sut.execute(serverURL: "https://example.com/second", apiKey: ""))

        // Then
        XCTAssertTrue(mockSettingsManager.customHeaders.isEmpty)
        XCTAssertNil(mockSettingsManager.chatIDHeaderName)
    }

    func test_execute_equivalentServer_preservesHeadersAndAuthorization() {
        // Given
        let headers = [ServerHTTPHeader(name: "X-Test", value: "original")]
        mockSettingsManager.serverBaseURL = "https://EXAMPLE.com:443/v1/"
        mockSettingsManager.customHeaders = headers
        mockSettingsManager.chatIDHeaderName = "X-Chat-ID"
        let scope = mockSettingsManager.mcpAuthorizationScope

        // When
        XCTAssertTrue(sut.execute(serverURL: "https://example.com/v1", apiKey: ""))

        // Then
        XCTAssertEqual(mockSettingsManager.customHeaders, headers)
        XCTAssertEqual(mockSettingsManager.chatIDHeaderName, "X-Chat-ID")
        XCTAssertEqual(mockSettingsManager.mcpAuthorizationScope, scope)
    }
}
