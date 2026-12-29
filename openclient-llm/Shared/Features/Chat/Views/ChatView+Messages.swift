//
//  ChatView+Messages.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/07/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

extension ChatView {
    // MARK: - Messages List

    func messagesList(_ state: ChatMessageListState) -> some View {
        let tipMessageId = state.messages.last {
            $0.role == .assistant && !$0.content.isEmpty
        }?.id
        let lastMessageId = state.messages.last?.id
        let canReattachImages = !state.isStreaming && state.canAttachImages
        let bubbleColor = viewModel.messageBubbleColor

        // LazyVStack can fail to converge when upward scrolling overlaps live message layout updates.
        return VStack(spacing: 16) {
            ForEach(state.messages) { message in
                let isLast = message.id == lastMessageId
                let isStreamingMsg = state.isStreaming && isLast && message.role == .assistant
                let tracksLayout = isLast || message.role == .user
                if shouldRenderMessage(message, isStreaming: isStreamingMsg) {
                    MessageBubbleView(
                        message: message,
                        messageBubbleColor: bubbleColor,
                        isPrivateChat: viewModel.isPrivateChat,
                        blocksRemoteImages: state.deviceChatID != nil,
                        isStreaming: isStreamingMsg,
                        speechPlayback: state.speechPlayback.messageID == message.id ? state.speechPlayback : .idle,
                        hasTTS: state.hasTTS && state.generatingMessageID != message.id,
                        showTokenUsage: state.showTokenUsage,
                        isLastMessage: isLast,
                        isInterruptedRetryEnabled: state.canRetryInterruptedResponse,
                        isRunningTool: isLast && state.isRunningTool,
                        showsMessageActionsTip: message.id == tipMessageId && !state.isStreaming,
                        onSpeakTapped: { requestSpeech(message, in: state) },
                        onStopSpeakingTapped: { viewModel.send(.stopSpeakingTapped(message.id)) },
                        onEditTapped: message.role == .user && state.selectedModel != nil ? { edit(message) } : nil,
                        onRegenerateTapped: (message.role == .assistant && isLast && state.selectedModel != nil) ? {
                            regenerateResponse(for: message)
                        } : nil,
                        onForkTapped: state.canFork && state.provisionalAgentReplyID != message.id ? {
                            viewModel.send(.forkFromMessage(message.id))
                        } : nil,
                        onFavouriteTapped: { viewModel.send(.toggleFavourite(message.id)) },
                        onImageReattached: canReattachImages ? {
                            viewModel.send(.imageReattached(messageId: message.id, attachmentId: $0))
                        } : nil,
                        onLayoutChanged: tracksLayout ? { renderedMessageRevision += 1 } : nil
                    )
                    .id(message.id)
                    .transition(.opacity)
                }
            }
        }
        .scrollTargetLayout()
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
        .frame(maxWidth: 800)
        .frame(maxWidth: .infinity)
    }

    private func edit(_ message: ChatMessage) {
        guard case .loaded(let current) = viewModel.state else { return }
        editingMessage = message
        if let edit = current.rejectedEdit, edit.messageID == message.id {
            editingMessageText = edit.text
        } else {
            editingMessageText = message.content
        }
    }

    private func requestSpeech(_ message: ChatMessage, in state: ChatMessageListState) {
        if let id = state.deviceChatID {
            guard case .loaded(let current) = viewModel.state, current.chatID == id,
                  let consent = viewModel.voiceOffer(for: .speak, in: current) else { return }
            serverAction = .speak(consent, message)
        } else {
            viewModel.send(.speakMessageTapped(message))
        }
    }

    func shouldRenderMessage(_ message: ChatMessage, isStreaming: Bool) -> Bool {
        let isEmptyAssistant = message.role == .assistant
            && message.content.isEmpty
            && (message.reasoningContent ?? "").isEmpty
            && message.attachments.isEmpty
        return !isEmptyAssistant || isStreaming || message.isInterruptedResponse
    }

    private func regenerateResponse(for message: ChatMessage) {
        if message.isInterruptedResponse {
            viewModel.send(.retryInterruptedResponse(message.id))
        } else {
            viewModel.send(.regenerateLastResponse)
        }
    }

    func handleSend() {
        viewModel.send(.sendTapped)
        showActions = false
    }

    // MARK: - Scroll Navigation

    func scrollAnchorButton(isTop: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isTop ? "chevron.up" : "chevron.down")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.primary)
                .frame(width: 44, height: 44)
                .glassEffect(.regular, in: .circle)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isTop
            ? String(localized: "Scroll to top")
            : String(localized: "Scroll to bottom"))
        .padding(.trailing, 16)
        .padding(isTop ? .top : .bottom, 16)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }

}
