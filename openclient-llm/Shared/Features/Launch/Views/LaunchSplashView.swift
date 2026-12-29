//
//  LaunchSplashView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 12/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import AVFoundation
import Combine
import SwiftUI

struct LaunchSplashView: View {
    @Environment(LaunchViewModel.self) private var viewModel: LaunchViewModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var videoLayer: AVPlayerLayer?
    @State private var isReady = false
    @State private var showsTitle = false
    @State private var playbackFinished = false

    let isLaunching: Bool

    private var showsStill: Bool {
        reduceMotion || playbackFinished || (videoLayer == nil && (!isLaunching || showsTitle))
    }

    var body: some View {
        VStack(spacing: -6) {
            logo
                .frame(width: 200, height: 200)
                .shadow(color: .blue.opacity(0.2), radius: 10, y: 8)
                .background { aurora }
                .accessibilityHidden(true)

            Text("OpenClient")
                .font(.poppins(.semiBold, size: 26, relativeTo: .title))
                .tracking(-0.5)
                .foregroundStyle(Color.launchTitle)
                .opacity(showsStill || showsTitle ? 1 : 0)
                .offset(y: showsStill || showsTitle ? 0 : 5)
                .overlay(alignment: .bottom) {
                    if isLaunching && playbackFinished {
                        ProgressView()
                            .controlSize(.small)
                            .offset(y: 32)
                            .transition(.identity)
                    }
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("OpenClient")
        .accessibilityValue("Loading", isEnabled: isLaunching)
        .task {
            guard isLaunching, !playbackFinished else { return }
            startPlayback()
            do {
                // Fall back to the still if playback never starts or stalls before the end notification.
                try await Task.sleep(for: .milliseconds(1500))
                if isReady {
                    try await Task.sleep(for: .milliseconds(1500))
                }
                if !playbackFinished { finishPlayback() }
            } catch {
                return
            }
        }
        .onChange(of: reduceMotion) { _, enabled in
            if enabled {
                stopPlayback()
                showsTitle = true
            }
        }
        .onDisappear { finishPlayback() }
    }

    private var aurora: some View {
        let illuminated = isReady || showsStill
        return ZStack {
            glow(.launchBlueGlow, radius: 292)
                .offset(x: -71, y: 56)
            glow(.launchCyanGlow, radius: 257)
                .offset(x: 54, y: -63)
            glow(.launchCenterGlow, radius: 146)
        }
        .scaleEffect(illuminated ? 1 : 0.72)
        .opacity(illuminated ? 1 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.62).delay(0.1), value: illuminated)
        .allowsHitTesting(false)
    }

    private func glow(_ color: Color, radius: CGFloat) -> some View {
        RadialGradient(colors: [color, color.opacity(0)], center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
    }

    @ViewBuilder private var logo: some View {
        if showsStill {
            AppLogoImage()
        } else {
            ZStack {
                if !isReady {
                    Image("LaunchStandby").resizable()
                }
                if let videoLayer {
                    LaunchVideoSurface(videoLayer: videoLayer)
                        .onReceive(videoLayer.publisher(for: \.isReadyForDisplay).receive(on: RunLoop.main)) {
                            isReady = $0
                        }
                        .onReceive(
                            NotificationCenter.default
                                .publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
                                .receive(on: RunLoop.main)
                        ) { notification in
                            guard let item = notification.object as? AVPlayerItem,
                                  item === videoLayer.player?.currentItem else { return }
                            finishPlayback()
                        }
                }
            }
        }
    }

    private func startPlayback() {
        stopPlayback()
        guard !reduceMotion,
              let url = Bundle.main.url(forResource: "LaunchLogo", withExtension: "mov") else {
            showsTitle = true
            return
        }

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // Another window may already be playing or recording chat audio.
        guard session.category == .soloAmbient || session.category == .ambient else {
            showsTitle = true
            return
        }
        do {
            try session.setCategory(.ambient)
        } catch {
            viewModel?.log(.init(.error, "Failed to configure the launch audio session"))
            showsTitle = true
            return
        }
        #endif

        let player = AVPlayer(url: url)
        player.isMuted = true
        player.allowsExternalPlayback = false
        let layer = AVPlayerLayer(player: player)
        layer.isOpaque = false
        videoLayer = layer
        player.play()
        withAnimation(.easeOut(duration: 0.3).delay(0.5)) {
            showsTitle = true
        }
    }

    private func stopPlayback() {
        videoLayer?.player?.pause()
        videoLayer = nil
        isReady = false
    }

    private func finishPlayback() {
        stopPlayback()
        playbackFinished = true
    }
}

#if os(iOS)
private struct LaunchVideoSurface: UIViewRepresentable {
    let videoLayer: AVPlayerLayer

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.videoLayer = videoLayer
        view.layer.addSublayer(videoLayer)
        return view
    }

    func updateUIView(_ uiView: Surface, context: Context) {}

    final class Surface: UIView {
        weak var videoLayer: AVPlayerLayer?

        override func layoutSubviews() {
            super.layoutSubviews()
            videoLayer?.frame = bounds
        }
    }
}
#else
private struct LaunchVideoSurface: NSViewRepresentable {
    let videoLayer: AVPlayerLayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = videoLayer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
#endif

#Preview {
    LaunchSplashView(isLaunching: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.launchBackground, ignoresSafeAreaEdges: .all)
}

#Preview("Dark") {
    LaunchSplashView(isLaunching: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.launchBackground, ignoresSafeAreaEdges: .all)
        .preferredColorScheme(.dark)
}
