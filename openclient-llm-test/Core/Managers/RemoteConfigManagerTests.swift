//
//  RemoteConfigManagerTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 09/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class RemoteConfigManagerTests: XCTestCase {
    // MARK: - Properties

    private let endpoint = URL(string: "https://example.com/config.json")
    private var defaults: UserDefaults!
    private var suiteName: String!

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        suiteName = "RemoteConfigManagerTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil

        try await super.tearDown()
    }

    // MARK: - Tests

    func test_decode_dmgUpdate_preservesIndependentStoreAndDMGVersions() throws {
        let dmg = """
        {"enabled":true,"force_update":false,"latest_version":"2.0","update_url":"https://github.com/releases"}
        """
        let json = configJSON(version: "1.0", settingsSection: "", dmgUpdate: dmg)

        let config = try JSONDecoder().decode(RemoteConfig.self, from: Data(json.utf8))

        XCTAssertEqual(config.appUpdate.macos.latestVersion, "1.0")
        XCTAssertEqual(config.appUpdate.macosDMG?.latestVersion, "2.0")
        XCTAssertEqual(config.appUpdate.macosDMG?.updateURL.host, "github.com")
    }

    func test_decode_malformedDMGUpdate_keepsStoreUpdatesAvailable() throws {
        let json = configJSON(version: "1.0", settingsSection: "", dmgUpdate: #"{"enabled":"invalid"}"#)

        let config = try JSONDecoder().decode(RemoteConfig.self, from: Data(json.utf8))

        XCTAssertNil(config.appUpdate.macosDMG)
        XCTAssertEqual(config.appUpdate.macos.latestVersion, "1.0")
        XCTAssertEqual(config.appUpdate.ios.latestVersion, "1.0")
    }

    func test_loadConfig_withoutCache_downloadsAndParsesConfig() async throws {
        // Given
        let manager = RemoteConfigManager(
            endpoint: endpoint,
            dataLoader: try makeLoader(version: "1.0.0"),
            defaults: defaults,
            refreshInterval: 6 * 60 * 60
        )

        // When
        let config = try await manager.loadConfig()

        // Then
        XCTAssertEqual(config.appUpdate.ios.latestVersion, "1.0.0")
        XCTAssertTrue(config.isFeedbackOptionVisible)
        XCTAssertEqual(manager.currentConfig, config)
    }

    func test_loadConfig_withFreshCache_returnsCachedConfig() async throws {
        // Given
        let now = Date(timeIntervalSince1970: 1_000)
        _ = try await makeManager(version: "1.0.0", now: now, refreshInterval: .zero).loadConfig()
        let manager = try makeManager(
            version: "1.1.0",
            now: now.addingTimeInterval(60),
            refreshInterval: 6 * 60 * 60
        )

        // When
        let config = try await manager.loadConfig()

        // Then
        XCTAssertEqual(config.appUpdate.ios.latestVersion, "1.0.0")
        XCTAssertEqual(manager.currentConfig, config)
    }

    func test_loadConfig_withExpiredCache_downloadsLatestConfig() async throws {
        // Given
        let now = Date(timeIntervalSince1970: 1_000)
        _ = try await makeManager(version: "1.0.0", now: now, refreshInterval: .zero).loadConfig()
        let manager = try makeManager(
            version: "1.1.0",
            now: now.addingTimeInterval((6 * 60 * 60) + 1),
            refreshInterval: 6 * 60 * 60
        )

        // When
        let config = try await manager.loadConfig()

        // Then
        XCTAssertEqual(config.appUpdate.ios.latestVersion, "1.1.0")
    }

    func test_loadConfig_whenRefreshFails_returnsCachedConfig() async throws {
        // Given
        let now = Date(timeIntervalSince1970: 1_000)
        _ = try await makeManager(version: "1.0.0", now: now, refreshInterval: .zero).loadConfig()
        let manager = RemoteConfigManager(
            endpoint: endpoint,
            dataLoader: { _ in throw URLError(.notConnectedToInternet) },
            defaults: defaults,
            refreshInterval: .zero,
            now: { now }
        )

        // When
        let config = try await manager.loadConfig()

        // Then
        XCTAssertEqual(config.appUpdate.ios.latestVersion, "1.0.0")
    }

    func test_loadConfig_tipJarDisabled_returnsDisabledFlag() async throws {
        // Given
        let manager = RemoteConfigManager(
            endpoint: endpoint,
            dataLoader: try makeLoader(version: "1.0.0", tipJarEnabled: false),
            defaults: defaults,
            refreshInterval: .zero
        )

        // When
        let config = try await manager.loadConfig()

        // Then
        XCTAssertFalse(config.isTipJarEnabled)
    }

    func test_loadConfig_tipJarMissing_defaultsToEnabled() async throws {
        // Given
        let manager = RemoteConfigManager(
            endpoint: endpoint,
            dataLoader: try makeLoader(version: "1.0.0", tipJarEnabled: nil),
            defaults: defaults,
            refreshInterval: .zero
        )

        // When
        let config = try await manager.loadConfig()

        // Then
        XCTAssertTrue(config.isTipJarEnabled)
    }

    func test_loadConfig_feedbackOptionDisabled_hidesFeedbackOption() async throws {
        let manager = RemoteConfigManager(
            endpoint: endpoint,
            dataLoader: try makeLoader(version: "1.0.0", feedbackOption: false),
            defaults: defaults,
            refreshInterval: .zero
        )

        let config = try await manager.loadConfig()

        XCTAssertFalse(config.isFeedbackOptionVisible)
    }

    func test_loadConfig_showIconPacksConfigured_returnsIdentifiers() async throws {
        // Given
        let manager = RemoteConfigManager(
            endpoint: endpoint,
            dataLoader: try makeLoader(
                version: "1.0.0",
                showIconPacks: ["colors", "christmas"]
            ),
            defaults: defaults,
            refreshInterval: .zero
        )

        // When
        let config = try await manager.loadConfig()

        // Then
        XCTAssertEqual(config.showIconPacks, ["colors", "christmas"])
    }

    func test_loadConfig_showIconPacksMissing_returnsNil() async throws {
        // Given
        let manager = RemoteConfigManager(
            endpoint: endpoint,
            dataLoader: try makeLoader(version: "1.0.0", showIconPacks: nil),
            defaults: defaults,
            refreshInterval: .zero
        )

        // When
        let config = try await manager.loadConfig()

        // Then
        XCTAssertNil(config.showIconPacks)
    }
}

// MARK: - Device model offers

extension RemoteConfigManagerTests {
    func test_loadConfig_lateResponse_doesNotRestoreWithdrawnModels() async throws {
        let model = offer("Qwen/Synthetic-MLX-4bit")
        let catalog = try XCTUnwrap(String(data: JSONEncoder().encode([model]), encoding: .utf8))
        let old = try makeLoader(version: "1.0", catalog: catalog)
        let withdrawal = try makeLoader(version: "2.0", catalog: "[]")
        let started = expectation(description: "First request started")
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let manager = RemoteConfigManager(endpoint: endpoint, dataLoader: { request in
            if RequestOrder.isFirst {
                started.fulfill()
                for await _ in gate.stream {}
                return try await old(request)
            }
            return try await withdrawal(request)
        }, defaults: defaults, refreshInterval: .zero)

        let first = Task { try await RequestOrder.$isFirst.withValue(true) { try await manager.loadConfig() } }
        await fulfillment(of: [started], timeout: 2)
        _ = try await manager.loadConfig()
        gate.continuation.finish()
        let result = try await first.value

        XCTAssertEqual(result.deviceModelOffers, [])
        XCTAssertEqual(manager.currentConfig?.deviceModelOffers, [])
        XCTAssertEqual(try catalogManager(offers: nil).currentConfig?.deviceModelOffers, [])
    }

    private enum RequestOrder {
        @TaskLocal static var isFirst = false
    }

    func test_loadConfig_capabilityUpdate_cachedByRevisionAndRejectsOversizedValues() async throws {
        var model = offer("Qwen/Synthetic-MLX-4bit")
        _ = try await catalogManager(offers: [model]).loadConfig()
        model.capabilities = ["text", "thinking", "functionCalling"]
        _ = try await catalogManager(offers: [model]).loadConfig()
        XCTAssertEqual(try catalogManager(offers: nil).deviceModelOffers, [model])

        var invalid = model
        invalid.capabilities = [String(repeating: "a", count: 65)]
        let manager = try catalogManager(offers: [invalid])
        _ = try await manager.loadConfig()
        XCTAssertEqual(manager.deviceModelOffers, [model])
    }

    func test_loadConfig_reorderedAndRenamedOffers_publishesOnlyChangesAndPersistsWithdrawal() async throws {
        let small = offer("Qwen/Qwen3-0.6B-MLX-4bit")
        let medium = offer("mlx-community/Qwen3.5-2B-4bit")
        let renamed = offer(small.repoID, name: "Compact")
        let original = try catalogManager(offers: [small, medium])
        _ = try await original.loadConfig()

        let updated = try catalogManager(offers: [medium, renamed])
        XCTAssertEqual(updated.deviceModelOffers, [small, medium])
        let recorder = OfferRecorder()
        let observer = NotificationCenter.default.addObserver(
            forName: .deviceModelOffersDidChange, object: updated, queue: .main
        ) { _ in
            MainActor.assumeIsolated { recorder.snapshots.append(updated.deviceModelOffers) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        _ = try await updated.loadConfig()
        _ = try await updated.loadConfig()

        XCTAssertEqual(recorder.snapshots, [[medium, renamed]])
        let withdrawal = try catalogManager(offers: [])
        XCTAssertEqual(withdrawal.deviceModelOffers, [medium, renamed])
        _ = try await withdrawal.loadConfig()
        XCTAssertEqual(withdrawal.deviceModelOffers, [])
        XCTAssertEqual(try catalogManager(offers: nil).currentConfig?.deviceModelOffers, [])
    }

    func test_loadConfig_invalidCatalog_keepsLastGoodOffersAndAppliesForcedUpdateOffline() async throws {
        let original = offer("Qwen/Qwen3-1.7B-MLX-4bit")
        let other = offer("Qwen/Qwen3-4B-MLX-4bit")
        let conflict = offer(other.repoID, name: "Duplicate")
        let invalid = DeviceModelOffer(name: "Unpinned", repoID: original.repoID, revision: "main")
        _ = try await catalogManager(offers: [original]).loadConfig()

        let catalogs: [[DeviceModelOffer]?] = [
            nil, [other, conflict], [other, invalid], [offer("personal/Qwen3-4B-MLX-4bit")]
        ]
        for offers in catalogs {
            let manager = try catalogManager(offers: offers, forceUpdate: true)
            let config = try await manager.loadConfig()
            XCTAssertTrue(config.appUpdate.ios.forceUpdate)
            XCTAssertEqual(manager.deviceModelOffers, [original])
        }

        let offline = RemoteConfigManager(
            endpoint: endpoint, dataLoader: { _ in throw URLError(.notConnectedToInternet) },
            defaults: defaults, refreshInterval: .zero
        )
        XCTAssertEqual(offline.deviceModelOffers, [original])
        let cached = try await offline.loadConfig()
        XCTAssertTrue(cached.appUpdate.ios.forceUpdate)
        XCTAssertEqual(cached.deviceModelOffers, [original])
    }

    func test_decode_malformedCatalog_doesNotSuppressOtherSectionsOrWithdrawOffers() throws {
        for catalog in ["null", "{}", "[false]", #"[{"repo_id":"Qwen/Qwen3-4B-MLX-4bit"}]"#] {
            let json = configJSON(version: "2.0", settingsSection: "", catalog: catalog, forceUpdate: true)
            let config = try JSONDecoder().decode(RemoteConfig.self, from: Data(json.utf8))
            XCTAssertNil(config.deviceModelOffers)
            XCTAssertTrue(config.appUpdate.ios.forceUpdate)
            XCTAssertEqual(config.banner.items["en"]?.title, "Title")
        }
    }

    func test_loadConfig_mixedSourcesAndOverflow_filtersUnsupportedOffersAndRejectsOversizedLists() async throws {
        let supported = offer("Qwen/Qwen3-4B-MLX-4bit")
        let unlisted = offer("mlx-community/Qwen3.5-4B-4bit")
        let manager = try catalogManager(offers: [unlisted, supported])
        _ = try await manager.loadConfig()
        XCTAssertEqual(manager.deviceModelOffers, [supported])

        let oversized = (1...33).map { offer("Qwen/Qwen3-\($0)B-MLX-4bit") }
        let refresh = try catalogManager(offers: oversized)
        _ = try await refresh.loadConfig()
        XCTAssertEqual(refresh.deviceModelOffers, [supported])
    }

    func test_init_cachedCatalog_revalidatesOnlyTheActiveEnvironment() throws {
#if DEBUG
        let active = "remoteConfig.dev.cachedConfig"
        let other = "remoteConfig.cachedConfig"
#else
        let active = "remoteConfig.cachedConfig"
        let other = "remoteConfig.dev.cachedConfig"
#endif
        let supported = offer("Qwen/Qwen3-1.7B-MLX-4bit")
        let unlisted = offer("mlx-community/Qwen3.5-0.8B-4bit")
        let data = try JSONEncoder().encode([supported, unlisted])
        let catalog = try XCTUnwrap(String(data: data, encoding: .utf8))
        let json = configJSON(version: "2.0", settingsSection: "", catalog: catalog)
        defaults.set(Data(json.utf8), forKey: other)
        XCTAssertTrue(try catalogManager(offers: nil).deviceModelOffers.isEmpty)

        defaults.set(Data(json.utf8), forKey: active)
        XCTAssertEqual(try catalogManager(offers: nil).deviceModelOffers, [supported])
    }
}

// MARK: - Private

private extension RemoteConfigManagerTests {
    @MainActor
    final class OfferRecorder {
        var snapshots: [[DeviceModelOffer]] = []
    }

    func offer(_ repoID: String, name: String = "Model") -> DeviceModelOffer {
        DeviceModelOffer(name: name, repoID: repoID, revision: String(repeating: "a", count: 40))
    }

    func catalogManager(offers: [DeviceModelOffer]?, forceUpdate: Bool = false) throws -> RemoteConfigManager {
        let catalog = try offers.map { try XCTUnwrap(String(data: try JSONEncoder().encode($0), encoding: .utf8)) }
        return RemoteConfigManager(
            endpoint: endpoint,
            dataLoader: try makeLoader(version: "2.0", catalog: catalog, forceUpdate: forceUpdate),
            defaults: defaults,
            refreshInterval: .zero
        )
    }

    func makeManager(
        version: String,
        now: Date,
        refreshInterval: TimeInterval
    ) throws -> RemoteConfigManager {
        RemoteConfigManager(
            endpoint: endpoint,
            dataLoader: try makeLoader(version: version),
            defaults: defaults,
            refreshInterval: refreshInterval,
            now: { now }
        )
    }

    func makeLoader(
        version: String,
        tipJarEnabled: Bool? = true,
        feedbackOption: Bool? = nil,
        showIconPacks: [String]? = nil,
        catalog: String? = nil,
        forceUpdate: Bool = false
    ) throws -> RemoteConfigDataLoader {
        let endpoint = try XCTUnwrap(endpoint)
        let response = try XCTUnwrap(
            HTTPURLResponse(url: endpoint, statusCode: 200, httpVersion: nil, headerFields: nil)
        )
        let settingsSection = settingsSectionJSON(
            tipJarEnabled: tipJarEnabled,
            feedbackOption: feedbackOption,
            showIconPacks: showIconPacks
        )
        let json = configJSON(
            version: version, settingsSection: settingsSection, catalog: catalog, forceUpdate: forceUpdate
        )
        let data = Data(json.utf8)
        return { _ in (data, response) }
    }

    func configJSON(
        version: String,
        settingsSection: String,
        dmgUpdate: String? = nil,
        catalog: String? = nil,
        forceUpdate: Bool = false
    ) -> String {
        let dmgField = dmgUpdate.map { "\"macos_dmg\": \($0)," } ?? ""
        let catalogField = catalog.map { "\"on_device_models\": \($0)," } ?? ""
        return """
        {
          "schema_version": 1,
          \(catalogField)
        \(settingsSection)
          "maintenance_mode": { "enabled": false },
          "app_update": {
            \(dmgField)
            "ios": {
              "enabled": true,
              "force_update": \(forceUpdate),
              "latest_version": "\(version)",
              "update_url": "https://apps.apple.com/app/id6761379499"
            },
            "macos": {
              "enabled": true,
              "force_update": false,
              "latest_version": "\(version)",
              "update_url": "https://apps.apple.com/app/id6761379499"
            }
          },
          "banner": {
            "active": false,
            "dismiss_banner_key": "test-banner",
            "platforms": ["ios", "macos"],
            "items": {
              "en": {
                "title": "Title",
                "subtitle": "Subtitle",
                "cta": "Close",
                "action": "close",
                "url": "",
                "emoji": ""
              }
            }
          }
        }
        """
    }

    func settingsSectionJSON(tipJarEnabled: Bool?, feedbackOption: Bool?, showIconPacks: [String]?) -> String {
        guard tipJarEnabled != nil || feedbackOption != nil || showIconPacks != nil else { return "" }
        let feedback = feedbackOption.map { ", \"feedback_option\": \($0)" } ?? ""
        let packValues = showIconPacks?.map { "\"\($0)\"" }.joined(separator: ", ")
        let packs = packValues.map { ", \"show_icon_packs\": [\($0)]" } ?? ""
        return """
          "settings_section": { "tip_option": \(tipJarEnabled ?? true)\(feedback)\(packs) },
        """
    }
}
