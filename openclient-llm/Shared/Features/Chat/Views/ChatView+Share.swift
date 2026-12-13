//
//  ChatView+Share.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 18/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - Share Extension

extension ChatView {
    func processShareItemIfNeeded(
        viewModel: ChatViewModel,
        shareItem: ShareExtensionItem?,
        onShareItemProcessed: (() -> Void)?
    ) async {
        guard let item = shareItem else { return }

        // Wait until ChatViewModel finishes loading (it fetches models asynchronously).
        // Composer input is ignored while state == .loading.
        for _ in 0..<60 {
            if case .loaded = viewModel.state { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard !Task.isCancelled, !viewModel.isPreparingAppHandoff, case .loaded = viewModel.state else { return }

        if let text = item.text {
            viewModel.send(.inputChanged(text))
        } else if let url = item.url {
            viewModel.send(.inputChanged(url))
        }
        viewModel.prepareSharedAttachments(item.attachments, loadData: ShareExtensionStore.loadAttachmentData)
        ShareExtensionStore.clear()
        onShareItemProcessed?()
    }
}
