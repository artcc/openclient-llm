//
//  DeviceModelDownloadLogTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

final class DeviceModelDownloadLogTests: XCTestCase {
    func test_release_renamedOrRevisedOffer_correlatesOnlyTheSamePinnedRelease() {
        let repo = "Qwen/Synthetic-MLX-4bit"
        let revision = String(repeating: "a", count: 40)
        let original = DeviceModelOffer(name: "Original", repoID: repo, revision: revision)
        let renamed = DeviceModelOffer(name: "New label", repoID: repo, revision: revision.uppercased())
        let updated = DeviceModelOffer(name: "Original", repoID: repo, revision: String(repeating: "b", count: 40))

        let id = DeviceModelDownloadLog.release(original)

        XCTAssertNotNil(id.wholeMatch(of: /[0-9a-f]{12}/))
        XCTAssertEqual(id, DeviceModelDownloadLog.release(renamed))
        XCTAssertNotEqual(id, DeviceModelDownloadLog.release(updated))
    }

    func test_logContext_remoteNamesAndDigests_onlyIncludesSafeRequestFields() throws {
        let offer = DeviceModelOffer(
            name: "Remote label", repoID: "Qwen/Synthetic-MLX-4bit", revision: String(repeating: "f", count: 40)
        )
        let file = DeviceModelPlan.File(
            name: "remote-name.safetensors", size: 100, digest: .sha256(String(repeating: "e", count: 64))
        )

        let request = try DeviceModelRequest(offer: offer, file: file, offset: 16)

        XCTAssertTrue(request.logContext.contains("asset=weights"))
        XCTAssertTrue(request.logContext.contains("offset=16"))
        for field in [offer.name, offer.repoID, offer.revision, file.name, request.url.absoluteString] {
            XCTAssertFalse(request.logContext.contains(field))
        }
        XCTAssertFalse(request.logContext.contains(String(repeating: "e", count: 64)))
    }

    func test_reason_untrustedErrorDetails_preservesOnlyKnownCategoriesAndCodes() throws {
        let url = try XCTUnwrap(URL(string: "https://example.invalid/signed"))
        let info: [String: Any] = [NSLocalizedDescriptionKey: "Remote text", NSURLErrorFailingURLErrorKey: url]
        let network = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: info)
        let unknown = NSError(domain: "untrusted domain", code: 42, userInfo: info)

        XCTAssertEqual(DeviceModelDownloadLog.reason(network), "url:\(NSURLErrorTimedOut)")
        XCTAssertEqual(DeviceModelDownloadLog.reason(unknown), "unknown")
        XCTAssertEqual(DeviceModelDownloadLog.reason(DeviceModelStoreError.invalidRange), "invalidRange")
    }
}
