//
//  HomeReviewPresentation.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import StoreKit
import SwiftUI

struct HomeReviewPresentation: ViewModifier {
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.appearsActive) private var appearsActive

    let viewModel: HomeViewModel
    let conversationID: UUID?
    let showingHistory: Bool
    let folderScope: ConversationFolderScope

    func body(content: Content) -> some View {
        let active = showingHistory && scenePhase == .active && appearsActive
        let requestID = viewModel.pendingReviewRequestID
        content
            .onChange(of: conversationID) { previous, current in
                viewModel.send(.conversationSelectionChanged(
                    previous: previous, current: current, showingHistory: active
                ))
            }
            .onChange(of: active) {
                if !active { viewModel.send(.cancelPendingReview) }
            }
            .onChange(of: folderScope) { viewModel.send(.cancelPendingReview) }
            .onDisappear { viewModel.send(.cancelPendingReview) }
            .task(id: requestID) {
                guard let requestID, active else { return }
                await viewModel.requestReviewIfNeeded(requestID) { requestReview() }
            }
            .background {
                if requestID != nil {
                    ReviewInteractionObserver { viewModel.send(.cancelPendingReview) }
                        .allowsHitTesting(false)
                }
            }
    }
}

#if os(iOS)
// Observe the first input anywhere in this window, including navigation bars, without consuming it.
private struct ReviewInteractionObserver: UIViewRepresentable {
    let onInteraction: () -> Void

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.recognizer.onInteraction = onInteraction
        return view
    }

    func updateUIView(_ uiView: ObserverView, context: Context) {
        uiView.recognizer.onInteraction = onInteraction
    }

    final class ObserverView: UIView {
        let recognizer = InputRecognizer()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            recognizer.view?.removeGestureRecognizer(recognizer)
            window?.addGestureRecognizer(recognizer)
        }
    }

    final class InputRecognizer: UIGestureRecognizer {
        var onInteraction: (() -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            state = .failed
            onInteraction?()
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
            state = .failed
            onInteraction?()
        }
    }
}
#elseif os(macOS)
private struct ReviewInteractionObserver: NSViewRepresentable {
    let onInteraction: () -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
        ) { [weak view] event in
            if let window = view?.window, event.window === window {
                view?.onInteraction?()
            }
            return event
        }
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.onInteraction = onInteraction
    }

    static func dismantleNSView(_ nsView: ObserverView, coordinator: ()) {
        if let monitor = nsView.monitor { NSEvent.removeMonitor(monitor) }
    }

    final class ObserverView: NSView {
        var monitor: Any?
        var onInteraction: (() -> Void)?
    }
}
#endif
