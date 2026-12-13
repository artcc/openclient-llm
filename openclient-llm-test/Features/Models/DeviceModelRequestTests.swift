//
//  DeviceModelRequestTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

final class DeviceModelRequestTests: XCTestCase {
    private let offer = DeviceModelOffer(
        name: "Synthetic", repoID: "Qwen/Synthetic-MLX-4bit", revision: String(repeating: "a", count: 40)
    )
    private let file = DeviceModelPlan.File(
        name: "model.safetensors", size: 100, digest: .sha256(String(repeating: "a", count: 64))
    )

    func test_allows_redirects_requiresTrustedDestinationAndPinnedRevision() throws {
        let request = try DeviceModelRequest(offer: offer, file: file, offset: 16)
        let cdn = try XCTUnwrap(URL(string: "https://cas-bridge.xethub.hf.co/xet-bridge-us/key?signature=value"))
        XCTAssertTrue(request.allows(cdn))
        XCTAssertEqual(request.request(to: cdn).value(forHTTPHeaderField: "Range"), "bytes=16-")
        XCTAssertTrue(request.allows(try XCTUnwrap(URL(
            string: "https://huggingface.co/api/resolve-cache/models/\(offer.repoID)/\(offer.revision)/\(file.name)"
        ))))
        for url in [
            "http://cdn-lfs.hf.co/file", "https://cdn-lfs.hf.co.example.org/file", "https://user@cdn-lfs.hf.co/file",
            "https://huggingface.co/\(offer.repoID)/resolve/main/\(file.name)", "https://cdn-lfs.hf.co/%2E%2E/file",
        ] {
            XCTAssertFalse(request.allows(try XCTUnwrap(URL(string: url))))
        }
    }

    func test_validate_huggingFaceAWSRedirect_acceptsInitialAndResumedWeightsOnlyOnTrustedHost() throws {
        let path = "/xet-bridge-us/\(String(repeating: "a", count: 24))/\(String(repeating: "b", count: 64))"
        let cdn = try XCTUnwrap(URL(string: "https://us.aws.cdn.hf.co\(path)?signature=example"))
        let initial = try DeviceModelRequest(offer: offer, file: file)
        let resumed = try DeviceModelRequest(offer: offer, file: file, offset: 16)

        XCTAssertTrue(initial.allows(cdn))
        XCTAssertNoThrow(try initial.validate(XCTUnwrap(HTTPURLResponse(
            url: cdn, statusCode: 200, httpVersion: nil, headerFields: ["Content-Length": "100"]
        ))))
        XCTAssertEqual(resumed.request(to: cdn).value(forHTTPHeaderField: "Range"), "bytes=16-")
        XCTAssertNoThrow(try resumed.validate(XCTUnwrap(HTTPURLResponse(
            url: cdn, statusCode: 206, httpVersion: nil,
            headerFields: ["Content-Length": "84", "Content-Range": "bytes 16-99/100"]
        ))))
        XCTAssertFalse(try DeviceModelRequest(offer: offer).allows(cdn))
        XCTAssertFalse(initial.allows(try XCTUnwrap(URL(string: "https://us.aws.cdn.hf.co.example.org\(path)"))))
        XCTAssertFalse(initial.allows(try XCTUnwrap(URL(string: "http://us.aws.cdn.hf.co\(path)"))))
    }

    func test_validate_resume_requiresExactInterval() throws {
        let request = try DeviceModelRequest(offer: offer, file: file, offset: 16)
        for (code, range) in [(200, "bytes 16-99/100"), (206, "bytes 15-99/100"), (206, "bytes 16-99/101")] {
            let response = try XCTUnwrap(HTTPURLResponse(
                url: request.url, statusCode: code, httpVersion: nil, headerFields: ["Content-Range": range]
            ))
            XCTAssertThrowsError(try request.validate(response))
        }
        let accepted = try XCTUnwrap(HTTPURLResponse(
            url: request.url, statusCode: 206, httpVersion: nil, headerFields: ["Content-Range": "bytes 16-99/100"]
        ))
        XCTAssertNoThrow(try request.validate(accepted))
    }
}
