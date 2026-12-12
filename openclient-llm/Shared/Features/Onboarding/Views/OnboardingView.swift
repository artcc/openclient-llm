//
//  OnboardingView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct OnboardingView: View {
    // MARK: - Properties

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: OnboardingViewModel?
    @State private var serverURL: String = ""
    @State private var apiKey: String = ""
    @State private var isAPIKeyVisible = false
#if os(macOS)
    @State private var setupContentHeight: CGFloat?
#endif

    var isLaunching = false
    let onComplete: () -> Void

    private var loadedState: OnboardingViewModel.LoadedState? {
        guard case .loaded(let state) = viewModel?.state else { return nil }
        return state
    }

    // MARK: - View

    var body: some View {
        Group {
            if let loadedState, loadedState.currentStep != .welcome {
                setupView(loadedState)
            } else {
                OnboardingWelcomeView(
                    isLaunching: loadedState == nil,
                    onSetUp: { viewModel?.send(.getStartedTapped) },
                    onSetUpLater: { viewModel?.send(.skipTapped) }
                )
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: loadedState?.currentStep ?? .welcome)
        .onChange(of: isLaunching, initial: true) { _, launching in
            guard !launching, viewModel == nil else { return }
            let model = OnboardingViewModel()
            model.onComplete = onComplete
            model.send(.viewAppeared)
            if case .loaded(let initialState) = model.state {
                serverURL = initialState.serverURL
                apiKey = initialState.apiKey
            }
            viewModel = model
        }
    }
}

// MARK: - Private

private extension OnboardingView {
    var backgroundColor: Color {
#if os(macOS)
        Color.launchBackground
#else
        Color(uiColor: .systemBackground)
#endif
    }

    func setupView(_ loadedState: OnboardingViewModel.LoadedState) -> some View {
        GlassEffectContainer(spacing: 24) {
#if os(macOS)
            macOSLayout(loadedState)
#else
            VStack(spacing: 0) {
                topBar(loadedState)
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 20)

                ScrollView {
                    stepContent(loadedState)
                        .frame(maxWidth: 520, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
#if os(iOS)
                .scrollDismissesKeyboard(.interactively)
#endif
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomAction(loadedState)
                        .frame(maxWidth: 520, alignment: .trailing)
                        .padding(.horizontal, 24)
                        .padding(.top, 16)
                        .padding(.bottom, 12)
                        .frame(maxWidth: .infinity)
                        .background(backgroundColor)
                }
            }
#endif
        }
        .background(backgroundColor.ignoresSafeArea())
        .tint(Color.appAccent)
    }

#if os(macOS)
    func macOSLayout(_ loadedState: OnboardingViewModel.LoadedState) -> some View {
        let card = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 0) {
            topBar(loadedState)
                .tint(nil)
                .padding(.horizontal, 32)
                .padding(.top, 24)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                stepContent(loadedState)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 24)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height.rounded(.up)
                    } action: { height in
                        setupContentHeight = height
                    }
            }
            .id(loadedState.currentStep)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: setupContentHeight)

            macOSFooter(loadedState)
                .padding(.horizontal, 32)
                .padding(.bottom, 24)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 600, maxHeight: 660)
        .background {
            card.fill(.background)
                .shadow(color: .black.opacity(0.12), radius: 24, y: 10)
        }
        .overlay {
            card.strokeBorder(.primary.opacity(0.1))
                .allowsHitTesting(false)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { macOSBackdrop }
    }

    func macOSFooter(_ loadedState: OnboardingViewModel.LoadedState) -> some View {
        VStack(spacing: 16) {
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    skippingNotice.fixedSize()
                    Spacer(minLength: 0)
                    primaryAction(loadedState).fixedSize()
                }
                bottomAction(loadedState)
            }
        }
    }

    var macOSBackdrop: some View {
        ZStack {
            RadialGradient(
                colors: [.launchBlueGlow, .clear],
                center: UnitPoint(x: 0.3, y: 0.7),
                startRadius: 0,
                endRadius: 540
            )
            RadialGradient(
                colors: [.launchCyanGlow, .clear],
                center: UnitPoint(x: 0.7, y: 0.3),
                startRadius: 0,
                endRadius: 500
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
#endif

    func topBar(_ loadedState: OnboardingViewModel.LoadedState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button {
                    viewModel?.send(.backTapped)
                } label: {
                    Label("Back", systemImage: "chevron.left")
#if os(iOS)
                        .frame(minHeight: 44)
#endif
                }
                .buttonStyle(.glass)

                Spacer(minLength: 16)

                Button {
                    viewModel?.send(.skipTapped)
                } label: {
                    Text("Skip")
#if os(iOS)
                        .frame(minWidth: 44, minHeight: 44)
#endif
                }
                .buttonStyle(.glass)
                .accessibilityHint("Finish onboarding without saving these server settings.")
            }

            stepIndicator(currentStep: loadedState.currentStep)
        }
    }

    func stepIndicator(currentStep: OnboardingStep) -> some View {
        let number = currentStep == .serverConfiguration ? 1 : 2
        let name = currentStep == .serverConfiguration
            ? String(localized: "Server configuration") : String(localized: "Finish setup")
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(name)
                    Spacer(minLength: 12)
                    Text("\(number) of 2")
                        .monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                    Text("\(number) of 2")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { index in
                    Capsule()
                        .fill(index < number ? Color.appAccent : Color.secondary.opacity(0.2))
                        .frame(height: 3)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text("Step \(number) of 2"))
    }

    @ViewBuilder
    func stepContent(_ loadedState: OnboardingViewModel.LoadedState) -> some View {
        if loadedState.currentStep == .serverConfiguration {
            OnboardingServerConfigurationView(
                serverURL: $serverURL,
                apiKey: $apiKey,
                isAPIKeyVisible: $isAPIKeyVisible,
                state: loadedState,
                onEvent: { viewModel?.send($0) }
            )
        } else {
            allSetStep(loadedState)
        }
    }

    func allSetStep(_ loadedState: OnboardingViewModel.LoadedState) -> some View {
        let persistenceError: String?
        if case .failure(let message) = loadedState.connectionStatus {
            persistenceError = message
        } else {
            persistenceError = nil
        }
        return VStack(alignment: .leading, spacing: 24) {
            OnboardingCompletionStatusView(hasPersistenceError: persistenceError != nil)

            if !loadedState.serverURL.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Server URL", systemImage: "server.rack")
                        .font(.subheadline.weight(.medium))
                    Text(loadedState.serverURL)
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.background.secondary, in: .rect(cornerRadius: 16))
            }

            if let persistenceError {
                OnboardingPersistenceErrorView(
                    message: persistenceError,
                    attempt: loadedState.persistenceFailureCount
                )
            }
        }
    }

    func bottomAction(_ loadedState: OnboardingViewModel.LoadedState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            skippingNotice

            primaryAction(loadedState)
        }
    }

    var skippingNotice: some View {
        Text("Skipping won't save these server settings.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    func primaryAction(_ loadedState: OnboardingViewModel.LoadedState) -> some View {
        Button {
            viewModel?.send(loadedState.currentStep == .serverConfiguration ? .nextTapped : .startChattingTapped)
        } label: {
            Text(actionTitle(loadedState))
                .font(.headline)
                .multilineTextAlignment(.center)
#if os(iOS)
                .frame(maxWidth: .infinity, minHeight: 44)
#endif
        }
        .buttonStyle(.glassProminent)
#if os(macOS)
        .frame(maxWidth: .infinity, alignment: .trailing)
#endif
        .controlSize(.large)
        .disabled(loadedState.currentStep == .serverConfiguration && loadedState.connectionStatus != .success)
    }

    func actionTitle(_ loadedState: OnboardingViewModel.LoadedState) -> String {
        if loadedState.currentStep == .serverConfiguration {
            String(localized: "Continue")
        } else if case .failure = loadedState.connectionStatus {
            String(localized: "Try Again")
        } else {
            String(localized: "Finish Setup")
        }
    }
}

#if os(macOS)
fileprivate extension OnboardingView {
    init(previewState: OnboardingViewModel.LoadedState) {
        self.init(onComplete: {})
        _viewModel = State(initialValue: OnboardingViewModel(state: .loaded(previewState)))
        _serverURL = State(initialValue: previewState.serverURL)
    }
}

#Preview("Server setup, large window") {
    OnboardingView(previewState: .init(currentStep: .serverConfiguration))
        .frame(width: 1440, height: 900)
        .allowsHitTesting(false)
}

#Preview("Confirmation, minimum window") {
    OnboardingView(previewState: .init(
        currentStep: .allSet,
        serverURL: "https://server.example.com",
        connectionStatus: .success
    ))
    .frame(width: 800, height: 600)
    .preferredColorScheme(.dark)
    .allowsHitTesting(false)
}

#Preview("Onboarding, minimum window") {
    OnboardingView {}
        .frame(width: 800, height: 600)
}

#Preview("Onboarding, large window") {
    OnboardingView {}
        .frame(width: 1100, height: 800)
}
#else
#Preview {
    OnboardingView {}
}
#endif
