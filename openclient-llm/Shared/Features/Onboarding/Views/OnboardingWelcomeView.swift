//
//  OnboardingWelcomeView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 07/09/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct OnboardingWelcomeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var isWelcomeFocused: Bool
    @ScaledMetric(relativeTo: .title3) private var iconWidth: CGFloat = 30

    let isLaunching: Bool
    let onSetUp: () -> Void
    let onSetUpLater: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 670
            ScrollView {
                VStack(spacing: 0) {
                    LaunchSplashView(isLaunching: isLaunching)

                    if !isLaunching {
                        introduction
                            .padding(.top, compact ? 8 : 16)
                            .transition(reveal(after: 0.1))

                        benefits
                            .padding(.top, compact ? 18 : 32)
                            .transition(reveal(after: 0.18))

                        actions
                            .padding(.top, compact ? 22 : 40)
                            .transition(reveal(after: 0.26))
                    }
                }
                .frame(maxWidth: 440)
                .padding(.horizontal, 24)
                .padding(.vertical, compact ? 8 : 20)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollDisabled(isLaunching)
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
            .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: isLaunching)
        }
        .background(Color.launchBackground, ignoresSafeAreaEdges: .all)
        .tint(Color.appAccent)
    }

    private func reveal(after delay: Double) -> AnyTransition {
        reduceMotion ? .identity : .opacity.animation(.easeOut(duration: 0.3).delay(delay))
    }

    private var introduction: some View {
        VStack(spacing: 8) {
            Text("Your AI, Your Way")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isWelcomeFocused)
                .onAppear { isWelcomeFocused = true }
            Text("Use the models available on your server, all in one conversation app.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 14) {
            benefit("Your choice of models", icon: "square.stack.3d.up")
            benefit("Your server, your control", icon: "lock.shield")
            benefit("Free and open source", icon: "chevron.left.forwardslash.chevron.right")
        }
    }

    private func benefit(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.appAccent)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            Text(title)
                .font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Button(action: onSetUp) {
                Text("Set Up Your Server")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)

            Button(action: onSetUpLater) {
                Text("Set Up Later")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityHint("Finish onboarding without saving these server settings.")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 360)
    }
}

#Preview("Launch to welcome") {
    @Previewable @State var isLaunching = true

    OnboardingWelcomeView(isLaunching: isLaunching, onSetUp: {}, onSetUpLater: {})
        .task {
            do {
                try await Task.sleep(for: .seconds(1))
                isLaunching = false
            } catch {
                return
            }
        }
}

#Preview("Welcome, compact and dark") {
    OnboardingWelcomeView(isLaunching: false, onSetUp: {}, onSetUpLater: {})
        .frame(width: 375, height: 600)
        .preferredColorScheme(.dark)
}

#Preview("Welcome, large text") {
    OnboardingWelcomeView(isLaunching: false, onSetUp: {}, onSetUpLater: {})
        .environment(\.dynamicTypeSize, .accessibility2)
}
