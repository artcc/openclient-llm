//
//  MermaidBlockViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import CoreGraphics
import Observation

@MainActor
@Observable
final class MermaidBlockViewModel {
    private let renderMermaidUseCase: RenderMermaidUseCaseProtocol
    private(set) var image: CGImage?
    private(set) var aspectRatio: CGFloat?
    private(set) var failed = false

    init(renderMermaidUseCase: RenderMermaidUseCaseProtocol = RenderMermaidUseCase()) {
        self.renderMermaidUseCase = renderMermaidUseCase
    }

    func render(_ request: MermaidRequest, isVisible: Bool) async {
        guard isVisible else {
            // The chat uses a non-lazy stack. Keep the layout, release the pixels.
            image = nil
            return
        }
        guard image == nil, !failed else { return }
        let result = await renderMermaidUseCase.render(request)
        guard !Task.isCancelled else { return }
        guard let result else {
            failed = true
            return
        }
        aspectRatio = CGFloat(result.width) / CGFloat(result.height)
        image = result
    }
}
