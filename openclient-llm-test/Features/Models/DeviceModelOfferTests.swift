//
//  DeviceModelOfferTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

final class DeviceModelOfferTests: XCTestCase {
    private let revision = "21457c6f51ed54a7c16e988c0844db973815c137"
    private let repoID = "Qwen/Qwen3-1.7B-MLX-4bit"

    func test_hasValidFormat_directReleaseOrConversion_acceptsAnyPublisher() {
        for source in [
            repoID, "Qwen/Qwen3-0.6B-MLX-4bit", "Qwen/Qwen3-4B-MLX-4bit",
            "Qwen/Qwen3.5-2B-MLX-4bit", "mlx-community/Qwen3-1.7B-4bit", "mlx-community/Qwen3.5-2B-4bit",
            "mlx-community/Qwen3.5-0.8B-4bit", "mlx-community/Qwen3.5-4B-4bit",
            "mlx-community/Llama-3.2-1B-Instruct-4bit", "mistralai/Synthetic-MLX-4bit",
            "independent/Synthetic-MLX-4bit", "qwen/Qwen3-4B-MLX-4bit",
            "independent/Synthetic", "personal/Qwen3.5-2B-4bit", "mlx-community/Qwen3.5-2B",
            "mlx-community/Qwen3.5-2B-8bit", "Qwen/Qwen3-4B-MLX-8bit"
        ] {
            let offer = DeviceModelOffer(name: "New name", repoID: source, revision: revision.uppercased())
            XCTAssertTrue(offer.hasValidFormat, source)
        }
    }

    func test_hasValidFormat_modelVariantLabels_doNotBlockOffers() {
        for label in ["Base", "adapter", "LoRA", "merge", "FT", "finetune"] {
            let source = "mlx-community/Synthetic-\(label)-4bit"
            let offer = DeviceModelOffer(name: "Synthetic", repoID: source, revision: revision)
            XCTAssertTrue(offer.hasValidFormat, source)
        }
    }

    func test_hasValidFormat_invalidRepositories_rejectsSourceRegardlessOfName() {
        for source in [
            "https://huggingface.co/\(repoID)", "../\(repoID)", "\(repoID)/..", "\(repoID)%2Fmain",
            "Qwen//Qwen3-4B-MLX-4bit", "Qwen/Qwen3-４B-MLX-4bit", "\(repoID)\n"
        ] {
            let offer = DeviceModelOffer(name: "Qwen3.5 2B", repoID: source, revision: revision)
            XCTAssertFalse(offer.hasValidFormat, source)
            XCTAssertEqual(offer.validationIssue, .invalidRepositoryID)
        }
    }

    func test_hasValidFormat_invalidPinsAndNames_rejectsOffer() {
        for pin in ["main", "v1", "21457c6", revision + "f", String(repeating: "g", count: 40)] {
            let offer = DeviceModelOffer(name: "Qwen", repoID: repoID, revision: pin)
            XCTAssertFalse(offer.hasValidFormat)
            XCTAssertEqual(offer.validationIssue, .invalidRevision)
        }
        for name in ["", "  \t", "Qwen\n3", String(repeating: "a", count: 129)] {
            let offer = DeviceModelOffer(name: name, repoID: repoID, revision: revision)
            XCTAssertFalse(offer.hasValidFormat)
            XCTAssertEqual(offer.validationIssue, .invalidName)
        }
    }

    func test_validationIssue_invalidCapabilities_reportsOnlyTheCategory() {
        var offer = DeviceModelOffer(name: "Model", repoID: repoID, revision: revision)
        for values in [[""], ["bad value"], [String(repeating: "a", count: 65)], Array(repeating: "text", count: 17)] {
            offer.capabilities = values
            XCTAssertFalse(offer.hasValidFormat)
            XCTAssertEqual(offer.validationIssue, .invalidCapabilities)
        }
    }

    func test_codable_pinnedOffer_roundTripsRemoteKeys() throws {
        let json = #"{"name":"Qwen","repo_id":"\#(repoID)","revision":"\#(revision)"}"#
        let offer = try JSONDecoder().decode(DeviceModelOffer.self, from: Data(json.utf8))
        let encoded = try JSONEncoder().encode(offer)

        XCTAssertEqual(offer, DeviceModelOffer(name: "Qwen", repoID: repoID, revision: revision))
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: encoded), [
            "name": "Qwen", "repo_id": repoID, "revision": revision
        ])
    }
}
