//
//  MermaidBlockViewModelTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class MermaidBlockViewModelTests: XCTestCase {
    private let request = MermaidRequest(code: "graph TD\n A-->B", isDark: false, isPrivate: false)

    func test_render_hiddenBlock_releasesImageAndRetainsLayout() async throws {
        let useCase = DiagramStub()
        let model = MermaidBlockViewModel(renderMermaidUseCase: useCase)
        await model.render(request, isVisible: false)
        XCTAssertEqual(useCase.calls, 0)
        await model.render(request, isVisible: true)
        XCTAssertNotNil(model.image)

        await model.render(request, isVisible: false)

        XCTAssertNil(model.image)
        XCTAssertEqual(model.aspectRatio, 2)
        XCTAssertEqual(useCase.calls, 1)
    }

    func test_render_cancelledDuringRender_dropsLateImageWithoutShowingError() async {
        let useCase = DiagramStub()
        useCase.cancelDuringRender = true
        let model = MermaidBlockViewModel(renderMermaidUseCase: useCase)

        await Task { await model.render(request, isVisible: true) }.value

        XCTAssertFalse(model.failed)
        XCTAssertNil(model.image)
    }
}

@MainActor
private final class DiagramStub: RenderMermaidUseCaseProtocol {
    var calls = 0
    var cancelDuringRender = false

    func render(_ request: MermaidRequest) async -> CGImage? {
        calls += 1
        if cancelDuringRender {
            withUnsafeCurrentTask { $0?.cancel() }
        }
        return CGContext(
            data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        )?.makeImage()
    }
}
