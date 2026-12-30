//
//  RenderMermaidUseCaseTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class RenderMermaidUseCaseTests: XCTestCase {
    func test_render_unsupportedInputs_rejectsBeforeStartingRenderer() async {
        let spy = RendererSpy()
        let useCase = RenderMermaidUseCase(renderer: spy)
        for code in [
            " \n", "graph LR\0", String(repeating: "a", count: 16_385),
            String(repeating: "A\n", count: 250),
            "---\nconfig:\n  securityLevel: loose\n---\ngraph LR\nA-->B",
            "%%{init: {}}%%\nflowchart LR\nA-->B"
        ] {
            let image = await useCase.render(MermaidRequest(code: code, isDark: false, isPrivate: false))
            XCTAssertNil(image)
        }
        XCTAssertTrue(spy.requests.isEmpty)
    }

    func test_render_validInput_forwardsOriginalCodeThemeAndPrivacy() async {
        let spy = RendererSpy()
        let useCase = RenderMermaidUseCase(renderer: spy)
        let request = MermaidRequest(code: "graph LR\n A---B", isDark: true, isPrivate: true)

        _ = await useCase.render(request)

        XCTAssertEqual(spy.requests, [request])
    }
}

@MainActor
private final class RendererSpy: MermaidRendering {
    var requests: [MermaidRequest] = []

    func render(_ request: MermaidRequest) async -> CGImage? {
        requests.append(request)
        return nil
    }
}
