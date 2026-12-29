//
//  RenderMermaidUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import CoreGraphics
import Foundation

struct MermaidRequest: Hashable {
    let code: String
    let isDark: Bool
    let isPrivate: Bool
}

@MainActor
protocol RenderMermaidUseCaseProtocol {
    func render(_ request: MermaidRequest) async -> CGImage?
}

struct RenderMermaidUseCase: RenderMermaidUseCaseProtocol {
    private let renderer: MermaidRendering

    init(renderer: MermaidRendering = MermaidRenderer.shared) {
        self.renderer = renderer
    }

    func render(_ request: MermaidRequest) async -> CGImage? {
        let code = request.code
        guard !Task.isCancelled, code.utf8.count <= 16_384, !code.contains("\0"),
              !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              code.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count <= 250,
              // Keep configuration under app control: reject front matter and inline directives.
              code.range(of: #"(?m)^\h*---\h*$|%%\s*\{"#, options: .regularExpression) == nil else {
            return nil
        }
        return await renderer.render(request)
    }
}
