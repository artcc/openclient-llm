//
//  HomeViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 07/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class HomeViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case newChatShortcutTriggered
        case newPrivateChatShortcutTriggered
        case privateChatRequestConsumed
        case spotlightConversationRequested(UUID)
        case pendingConversationConsumed
        case shareItemReceived
        case urlSchemeActionReceived
    }

    enum ReviewEvent {
        case conversationSelectionChanged(previous: UUID?, current: UUID?, showingHistory: Bool)
        case chatVisitEnded
        case cancelPendingReview
    }

    private(set) var pendingConversation: Conversation?
    @ObservationIgnored private(set) var conversationLookup: Task<Void, Never>?
    private(set) var isPrivateChatRequested: Bool = false

    var pendingReviewRequestID: UUID? { manageAppReviewUseCase.pendingRequestID }
    var hasExternalEntry: Bool { manageLaunchAnnouncementsUseCase.hasExternalEntry }

    var pendingShortcutAction: ShortcutAction? {
        manageShortcutsUseCase.pendingAction
    }

    var hasPendingShare: Bool {
        receiveShareUseCase.hasPendingShare
    }

    var pendingURLSchemeAction: URLSchemeAction? {
        resolveURLSchemeUseCase.pendingAction
    }

    private let getSelectedModelUseCase: GetSelectedModelUseCaseProtocol
    private let loadConversationsUseCase: LoadConversationsUseCaseProtocol
    private let manageAppReviewUseCase: ManageAppReviewUseCaseProtocol
    private let manageLaunchAnnouncementsUseCase: ManageLaunchAnnouncementsUseCaseProtocol
    private let manageShortcutsUseCase: ManageShortcutsUseCaseProtocol
    private let receiveShareUseCase: ReceiveShareUseCaseProtocol
    private let resolveURLSchemeUseCase: ResolveURLSchemeUseCaseProtocol
    private let checkNotificationPermissionUseCase: NotificationStatusCheckProtocol
    private let notificationPermissionUseCase: NotificationPermissionUseCaseProtocol

    // MARK: - Init

    init(
        getSelectedModelUseCase: GetSelectedModelUseCaseProtocol = GetSelectedModelUseCase(),
        loadConversationsUseCase: LoadConversationsUseCaseProtocol = LoadConversationsUseCase(),
        manageAppReviewUseCase: ManageAppReviewUseCaseProtocol = ManageAppReviewUseCase(),
        manageLaunchAnnouncementsUseCase: ManageLaunchAnnouncementsUseCaseProtocol = ManageLaunchAnnouncementsUseCase(),
        manageShortcutsUseCase: ManageShortcutsUseCaseProtocol = ManageShortcutsUseCase(),
        receiveShareUseCase: ReceiveShareUseCaseProtocol = ReceiveShareUseCase(),
        resolveURLSchemeUseCase: ResolveURLSchemeUseCaseProtocol = ResolveURLSchemeUseCase(),
        checkNotificationPermissionUseCase: NotificationStatusCheckProtocol = CheckNotificationPermissionUseCase(),
        notificationPermissionUseCase: NotificationPermissionUseCaseProtocol = NotificationPermissionUseCase()
    ) {
        self.getSelectedModelUseCase = getSelectedModelUseCase
        self.loadConversationsUseCase = loadConversationsUseCase
        self.manageAppReviewUseCase = manageAppReviewUseCase
        self.manageLaunchAnnouncementsUseCase = manageLaunchAnnouncementsUseCase
        self.manageShortcutsUseCase = manageShortcutsUseCase
        self.receiveShareUseCase = receiveShareUseCase
        self.resolveURLSchemeUseCase = resolveURLSchemeUseCase
        self.checkNotificationPermissionUseCase = checkNotificationPermissionUseCase
        self.notificationPermissionUseCase = notificationPermissionUseCase
    }

    // MARK: - Input functions

    func send(_ event: Event) {
        switch event {
        case .viewAppeared:
            checkNotificationPermissionIfNeeded()
        case .newChatShortcutTriggered, .newPrivateChatShortcutTriggered:
            handleChatShortcut(event)
        case .privateChatRequestConsumed:
            isPrivateChatRequested = false
        case .spotlightConversationRequested(let id):
            lookupConversation(id: id)
        case .pendingConversationConsumed:
            pendingConversation = nil
        case .shareItemReceived:
            resolveShareItem()
        case .urlSchemeActionReceived:
            resolveURLSchemeAction()
        }
    }

    func consumeShortcut() -> ShortcutAction? {
        guard let action = manageShortcutsUseCase.consume() else { return nil }
        conversationLookup?.cancel()
        return action
    }

    func send(_ event: ReviewEvent) {
        switch event {
        case .conversationSelectionChanged(let previous, let current, let showingHistory):
            manageAppReviewUseCase.selectionChanged(from: previous, to: current, showingHistory: showingHistory)
        case .chatVisitEnded:
            manageAppReviewUseCase.invalidateLastResponse()
        case .cancelPendingReview:
            manageAppReviewUseCase.cancelPendingRequest()
        }
    }

    func requestReviewIfNeeded(_ id: UUID, request: () -> Void) async {
        await manageAppReviewUseCase.requestReviewIfNeeded(id, request: request)
    }

    func makeChatViewModel(
        for conversation: Conversation,
        initialFolderID: UUID?,
        skills: SkillCatalog
    ) -> ChatViewModel {
        let inputs: [ConsumeChatInputUseCaseProtocol] = [receiveShareUseCase, resolveURLSchemeUseCase]
        let input = inputs.first { $0.destinationID == conversation.id }
        return ChatViewModel(
            conversation: conversation,
            initialFolderID: input == nil ? initialFolderID : nil,
            manageAppReviewUseCase: manageAppReviewUseCase,
            consumeChatInputUseCase: input,
            skills: skills
        )
    }
}

// MARK: - Private

private extension HomeViewModel {
    func handleChatShortcut(_ event: Event) {
        if case .newChatShortcutTriggered = event {
            let modelId = getSelectedModelUseCase.execute()
            pendingConversation = Conversation(modelId: modelId)
        } else {
            isPrivateChatRequested = true
        }
    }

    func checkNotificationPermissionIfNeeded() {
        Task {
            let status = await checkNotificationPermissionUseCase.execute()
            guard status == .notDetermined else { return }
            await notificationPermissionUseCase.execute()
        }
    }

    func lookupConversation(id: UUID) {
        conversationLookup?.cancel()
        conversationLookup = Task { [weak self, loadConversationsUseCase] in
            guard !Task.isCancelled,
                  let conversation = try? await loadConversationsUseCase.conversation(id: id),
                  !Task.isCancelled else { return }
            self?.pendingConversation = conversation
        }
    }

    func resolveShareItem() {
        guard hasPendingShare else { return }
        conversationLookup?.cancel()
        let conversation = Conversation(modelId: getSelectedModelUseCase.execute())
        receiveShareUseCase.receive(for: conversation.id)
        pendingConversation = conversation
    }

    func resolveURLSchemeAction() {
        guard let destination = resolveURLSchemeUseCase.consumeAction() else { return }
        conversationLookup?.cancel()
        switch destination {
        case .newChat(let id):
            pendingConversation = Conversation(id: id, modelId: getSelectedModelUseCase.execute())
        case .search:
            manageShortcutsUseCase.requestSearch()
        case .conversation(let conversation):
            pendingConversation = conversation
        case .lookup(let id):
            lookupConversation(id: id)
        }
    }
}
