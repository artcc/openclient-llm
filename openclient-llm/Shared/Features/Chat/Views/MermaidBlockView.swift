//
//  MermaidBlockView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct MermaidBlockView: View {
    let code: String
    let isPrivate: Bool
    var onLayoutChanged: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let request = MermaidRequest(code: code, isDark: colorScheme == .dark, isPrivate: isPrivate)
        MermaidContent(request: request, onLayoutChanged: onLayoutChanged)
            .id(request)
    }
}

private struct MermaidContent: View {
    let request: MermaidRequest
    let onLayoutChanged: (() -> Void)?

    @State private var viewModel = MermaidBlockViewModel()
    @State private var isVisible = false
    @State private var showsCode = false
    @State private var isExpanded = false

    var body: some View {
        CodeBlockContainer(code: request.code, language: "mermaid") {
            if viewModel.failed {
                Label("Diagram unavailable. Showing code.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .padding([.horizontal, .top], 12)
                CodeBlockText(code: request.code)
            } else {
                controls.padding(10)
                if showsCode {
                    CodeBlockText(code: request.code)
                } else {
                    diagram
                        .padding([.horizontal, .bottom], 10)
                }
            }
        }
        .onScrollVisibilityChange(threshold: 0.01) { isVisible = $0 }
        .task(id: isVisible || isExpanded) {
            await viewModel.render(request, isVisible: isVisible || isExpanded)
        }
        .onChange(of: viewModel.aspectRatio) { onLayoutChanged?() }
        .onChange(of: viewModel.failed) { onLayoutChanged?() }
        .sheet(isPresented: $isExpanded) {
            if let image = viewModel.image {
                MermaidPreviewView(image: image)
            }
        }
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                picker.fixedSize()
                Spacer()
                actions
            }
            VStack(alignment: .leading, spacing: 8) {
                picker
                actions
            }
        }
    }

    private var picker: some View {
        Picker("Mermaid diagram", selection: $showsCode) {
            Text("Diagram").tag(false)
            Text("Code").tag(true)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button("Expand diagram", systemImage: "arrow.up.left.and.arrow.down.right") {
                isExpanded = true
            }
            if let image = viewModel.image {
                MermaidShareLink(image: image)
            } else {
                Image(systemName: "square.and.arrow.up").hidden()
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .disabled(viewModel.image == nil)
    }

    private var diagram: some View {
        Color.clear
            .aspectRatio(viewModel.aspectRatio ?? 2, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: 360)
            .overlay {
                if let image = viewModel.image {
                    Button {
                        isExpanded = true
                    } label: {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mermaid diagram")
                    .accessibilityHint("Expand diagram")
                } else if isVisible {
                    ProgressView().accessibilityLabel("Loading image...")
                }
            }
    }
}

private struct MermaidShareLink: View {
    let image: CGImage

    var body: some View {
        let picture = Image(decorative: image, scale: 1)
        ShareLink(item: picture, preview: SharePreview("Mermaid diagram", image: picture)) {
            Label("Share Image", systemImage: "square.and.arrow.up")
        }
    }
}

private struct MermaidPreviewView: View {
    let image: CGImage

    @State private var zoom: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1

    private var scale: CGFloat { min(8, max(1, zoom * magnification)) }

    var body: some View {
        AppSheet(title: Text("Mermaid diagram")) {
            VStack {
                GeometryReader { proxy in
                    let size = fittedSize(in: proxy.size)
                    ScrollView([.horizontal, .vertical]) {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .frame(width: size.width * scale, height: size.height * scale)
                            .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                            .accessibilityLabel("Mermaid diagram")
                            .accessibilityValue(Text("Zoom \(Int(scale * 100)) percent"))
                    }
                    .defaultScrollAnchor(.center)
                    .simultaneousGesture(
                        MagnifyGesture()
                            .updating($magnification) { value, state, _ in state = value.magnification }
                            .onEnded { zoom = min(8, max(1, zoom * $0.magnification)) }
                    )
                }
                HStack(spacing: 16) {
                    Button("Zoom Out", systemImage: "minus.magnifyingglass") { zoom = max(1, zoom / 2) }
                        .disabled(zoom == 1)
                    Button("Reset Zoom", systemImage: "arrow.counterclockwise") { zoom = 1 }
                    Button("Zoom In", systemImage: "plus.magnifyingglass") { zoom = min(8, zoom * 2) }
                        .disabled(zoom == 8)
                    MermaidShareLink(image: image)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .padding(.bottom)
            }
        }
    }

    private func fittedSize(in viewport: CGSize) -> CGSize {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let ratio = min(viewport.width / width, viewport.height / height)
        return CGSize(width: width * ratio, height: height * ratio)
    }
}

#Preview {
    ScrollView {
        MermaidBlockView(code: "graph LR\n A --> B", isPrivate: true)
        MermaidBlockView(code: "graph LR\n A -->", isPrivate: true)
    }
    .padding()
    .frame(width: 340)
}
