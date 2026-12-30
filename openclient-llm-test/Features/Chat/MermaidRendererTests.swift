//
//  MermaidRendererTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class MermaidRendererTests: XCTestCase {
    func test_render_bundledEngine_drawsFlowchartAndSequenceInBothThemes() async throws {
        let renderer = MermaidRenderer()
        let code = "flowchart TD\n  A[Inicio] --> B{Sesión}\n B -->|Sí| C[Fin]"
        let light = MermaidRequest(code: code, isDark: false, isPrivate: false)
        let dark = MermaidRequest(code: code, isDark: true, isPrivate: false)
        let sequence = MermaidRequest(
            code: "sequenceDiagram\n Alice->>Bob: Hello `Bob` ${name}",
            isDark: true,
            isPrivate: true
        )

        let first = await renderer.render(light)
        let second = await renderer.render(dark)
        let third = await renderer.render(sequence)
        let cached = await renderer.render(light)

        let image = try XCTUnwrap(first)
        XCTAssertGreaterThan(image.width, 100)
        XCTAssertGreaterThan(image.height, 100)
        XCTAssertNotNil(cached)
        let darkImage = try XCTUnwrap(second)
        let sequenceImage = try XCTUnwrap(third)
        let lightPixels = try thumbnail(image)
        let darkPixels = try thumbnail(darkImage)
        XCTAssertNotEqual(lightPixels, darkPixels)
        XCTAssertGreaterThan(Set(lightPixels).count, 8)
        XCTAssertGreaterThan(Set(darkPixels).count, 8)
        XCTAssertGreaterThan(Set(try thumbnail(sequenceImage)).count, 8)
    }

    func test_render_syntaxErrorAndExcessiveComplexity_failWithoutBlockingNextRequest() async {
        let renderer = MermaidRenderer()
        let oversized = (1...105).map { "A\($0)" }.joined(separator: " --> ")
        for code in ["graph LR\n A -->", "graph LR\n\(oversized)"] {
            let result = await renderer.render(MermaidRequest(code: code, isDark: false, isPrivate: false))
            XCTAssertNil(result)
        }
        let request = MermaidRequest(code: "pie\n \"A\": 1\n \"B\": 2", isDark: false, isPrivate: true)
        let image = await renderer.render(request)
        let another = await renderer.render(request)
        XCTAssertNotNil(image)
        XCTAssertNotNil(another)
        XCTAssertFalse(image === another)
    }

    func test_render_cancelledRequest_doesNotBlockAnotherDiagram() async {
        let renderer = MermaidRenderer()
        let request = MermaidRequest(code: "graph LR\n A --> B", isDark: false, isPrivate: false)
        let cancelled = Task { await renderer.render(request) }
        cancelled.cancel()

        let image = await renderer.render(request)
        let ignored = await cancelled.value

        XCTAssertNil(ignored)
        XCTAssertNotNil(image)
    }

    private func thumbnail(_ image: CGImage) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: 64 * 64)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        return pixels
    }
}
