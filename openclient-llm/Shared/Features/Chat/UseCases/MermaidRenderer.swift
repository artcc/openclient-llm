//
//  MermaidRenderer.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import ImageIO
@preconcurrency import WebKit

@MainActor
protocol MermaidRendering {
    func render(_ request: MermaidRequest) async -> CGImage?
}

/// One offscreen web view for all chats. Each render gets a fresh document and isolated JS globals.
@MainActor
final class MermaidRenderer: NSObject, MermaidRendering {
    static let shared = MermaidRenderer()

    private struct Job {
        let id: UUID
        let request: MermaidRequest
        let continuation: CheckedContinuation<CGImage?, Never>

        var cacheKey: NSString {
            ((request.isDark ? "dark:" : "light:") + request.code) as NSString
        }
    }

    private let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 32
        return cache
    }()
    private var queue: [Job] = []
    private var active: Job?
    private var webView: WKWebView?
    private var navigation: WKNavigation?
    private var isLoadingDocument = false
    private var timeout: Task<Void, Never>?
    private var idleRelease: Task<Void, Never>?

    func render(_ request: MermaidRequest) async -> CGImage? {
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(returning: nil)
                    return
                }
                queue.append(Job(id: id, request: request, continuation: continuation))
                startNext()
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }
}

private extension MermaidRenderer {
    func startNext() {
        guard active == nil else { return }
        while !queue.isEmpty {
            let job = queue.removeFirst()
            if !job.request.isPrivate, let cached = cache.object(forKey: job.cacheKey) {
                job.continuation.resume(returning: cached)
                continue
            }
            idleRelease?.cancel()
            active = job
            let id = job.id
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                self?.finish(id: id, image: nil)
            }
            Task { await loadDocument(for: id) }
            return
        }
        guard webView != nil else { return }
        idleRelease?.cancel()
        idleRelease = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.webView = nil
        }
    }

    func cancel(_ id: UUID) {
        if let index = queue.firstIndex(where: { $0.id == id }) {
            queue.remove(at: index).continuation.resume(returning: nil)
        } else {
            finish(id: id, image: nil)
        }
    }

    func finish(id: UUID, image: CGImage?) {
        guard let job = active, job.id == id else { return }
        timeout?.cancel()
        timeout = nil
        navigation = nil
        active = nil
        if let image, !job.request.isPrivate {
            cache.setObject(image, forKey: job.cacheKey, cost: image.bytesPerRow * image.height)
        } else {
            // Discard potentially stuck processes and never reuse a private document.
            webView?.navigationDelegate = nil
            webView?.stopLoading()
            webView = nil
        }
        job.continuation.resume(returning: image)
        startNext()
    }

    func loadDocument(for id: UUID) async {
        do {
            guard active?.id == id else { return }
            let scripts = webView == nil ? try await Self.loadScripts() : []
            guard active?.id == id else { return }
            if webView == nil { webView = makeWebView(scripts: scripts) }
            isLoadingDocument = true
            navigation = webView?.loadHTMLString(try Self.resource("renderer", extension: "html"), baseURL: nil)
            if navigation == nil { finish(id: id, image: nil) }
        } catch {
            finish(id: id, image: nil)
        }
    }

    @concurrent
    static func loadScripts() async throws -> [String] {
        try ["mermaid.min", "renderer"].map { try resource($0, extension: "js") }
    }

    func makeWebView(scripts: [String]) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        for source in scripts {
            let script = WKUserScript(
                source: source,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true,
                in: .defaultClient
            )
            configuration.userContentController.addUserScript(script)
        }
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        view.navigationDelegate = self
        return view
    }

    nonisolated static func resource(_ name: String, extension suffix: String) throws -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: suffix, subdirectory: "Mermaid") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func draw(_ job: Job, in view: WKWebView) {
        let id = job.id
        view.callAsyncJavaScript(
            "return await globalThis.renderDiagram(source, dark)",
            arguments: ["source": job.request.code, "dark": job.request.isDark],
            in: nil,
            in: .defaultClient
        ) { [weak self] result in
            guard let self, active?.id == id else { return }
            guard case .success(let value) = result, let png = value as? String else {
                finish(id: id, image: nil)
                return
            }
            Task {
                let image = await Self.decode(png)
                finish(id: id, image: image)
            }
        }
    }

    @concurrent
    static func decode(_ png: String) async -> CGImage? {
        guard png.utf8.count <= 8_000_000, let data = Data(base64Encoded: png),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              (1...4096).contains(width), (1...4096).contains(height), width * height <= 4_000_000 else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

extension MermaidRenderer: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async
        -> WKNavigationActionPolicy {
        let allowed = webView === self.webView && isLoadingDocument
            && navigationAction.targetFrame?.isMainFrame == true
            && navigationAction.request.url?.absoluteString == "about:blank"
        if allowed { isLoadingDocument = false }
        return allowed ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView, navigation === self.navigation, let active else { return }
        draw(active, in: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView, navigation === self.navigation, let active else { return }
        finish(id: active.id, image: nil)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFail: navigation, withError: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        self.webView = nil
        if let active { finish(id: active.id, image: nil) }
    }
}
