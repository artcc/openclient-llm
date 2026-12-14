//
//  RemoteConfigManagerTests+CatalogValidation.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 14/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

extension RemoteConfigManagerTests {
    func test_loadConfig_mixedCatalog_replacesCacheWithValidOffersInOrder() async throws {
        let previous = offer("publisher/Previous")
        _ = try await catalogManager(offers: [previous]).loadConfig()
        let first = offer("mlx-community/Qwen3.5-4B-Adapter")
        let last = offer("independent/Synthetic-Base")
        let catalog = """
        [
          null, false, {"repo_id":"missing/fields"},
          {"name":"Model","repo_id":"\(first.repoID)","revision":"\(first.revision)"},
          {"name":"Invalid","repo_id":"publisher/Previous","revision":"main"},
          {"name":"Invalid","repo_id":"../path","revision":"\(first.revision)"},
          {"name":"Invalid","repo_id":"publisher/Bad","revision":"\(first.revision)","capabilities":["bad value"]},
          {"name":"Invalid","repo_id":"publisher/WrongType","revision":"\(first.revision)","capabilities":[0]},
          {"name":"Model","repo_id":"\(last.repoID)","revision":"\(last.revision)"}
        ]
        """
        let manager = try catalogManager(catalog: catalog, forceUpdate: true)

        let config = try await manager.loadConfig()

        XCTAssertTrue(config.appUpdate.ios.forceUpdate)
        XCTAssertEqual(config.deviceModelOffers, [first, last])
        XCTAssertEqual(try catalogManager(offers: nil).deviceModelOffers, [first, last])
    }

    func test_loadConfig_conflictingRepositories_excludesEveryVariantButPreservesOtherOffers() async throws {
        var first = offer("Publisher/Model")
        first.capabilities = ["functionCalling"]
        let conflict = DeviceModelOffer(
            name: "Replacement", repoID: "publisher/model", revision: String(repeating: "b", count: 40)
        )
        let unique = offer("publisher/Other")
        let manager = try catalogManager(offers: [first, unique, conflict, first])

        let config = try await manager.loadConfig()

        XCTAssertEqual(config.deviceModelOffers, [unique])
        XCTAssertEqual(try catalogManager(offers: nil).deviceModelOffers, [unique])
    }

    func test_loadConfig_catalogLimit_countsInvalidEntriesBeforeFiltering() async throws {
        let offers = (1...256).map { offer("Qwen/Qwen3-\($0)B-MLX-4bit") }
        let config = try await catalogManager(offers: offers).loadConfig()
        XCTAssertEqual(config.deviceModelOffers, offers)

        let oversized = [offer("../invalid")] + offers.reversed()
        let refresh = try catalogManager(offers: oversized, forceUpdate: true)
        _ = try await refresh.loadConfig()

        XCTAssertEqual(refresh.currentConfig?.appUpdate.ios.forceUpdate, true)
        XCTAssertEqual(refresh.deviceModelOffers, offers)
        XCTAssertEqual(try catalogManager(offers: nil).deviceModelOffers, offers)
    }
}
