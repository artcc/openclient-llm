//
//  HomeView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct HomeView: View {
    // MARK: - Properties

    let remoteBanner: RemoteBanner?
    let onRemoteBannerDismiss: () -> Void
    @Binding var remoteWhatsNew: RemoteWhatsNew?
    @Binding private var pendingSpotlightConversationID: UUID?
    let onExternalEntry: () -> Void
    let onNewsAppeared: () -> Void
    @Environment(\.openURL) var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var announcementWebPage: AnnouncementWebPage?

    @State private var viewModel = HomeViewModel()
    @State var selectedConversation: Conversation?
    @State private var newChatPlacement: (conversationID: UUID, folderID: UUID)?
    @State var isPrivateChatActive: Bool = false
    @State private var requestedSettingsPresentation: SettingsPresentation?

#if os(macOS)
    @State private var macHistory = ConversationListViewModel()
    @State private var sidebarDestination: MacChatSidebar.Destination = .history(.all)
    @State private var macSearchRequested = false
    private var folderScope: ConversationFolderScope {
        if case .history(let scope) = sidebarDestination { return scope }
        return .all
    }
#endif

#if os(iOS)
    private var centersNewsInWindow: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State var mobileHistory = ConversationListViewModel()
    @State var showsFolderDrawer = false
    private var folderScope: ConversationFolderScope { mobileHistory.requestedScope }
    @State var selectedTab: AppTab = .chats
    @State var iPadSearchText = ""
    @State var isSidebarSearchVisible = false
    @State var isSidebarSearchActive = false
    @State var isSidebarSearchFocusRequested = false
    @State var isSidebarSearchFocused = false
#endif

    // MARK: - Init

    init(
        remoteBanner: RemoteBanner? = nil,
        onRemoteBannerDismiss: @escaping () -> Void = {},
        remoteWhatsNew: Binding<RemoteWhatsNew?> = .constant(nil),
        pendingSpotlightConversationID: Binding<UUID?> = .constant(nil),
        onExternalEntry: @escaping () -> Void = {},
        onNewsAppeared: @escaping () -> Void = {}
    ) {
        self.remoteBanner = remoteBanner
        self.onRemoteBannerDismiss = onRemoteBannerDismiss
        _remoteWhatsNew = remoteWhatsNew
        _pendingSpotlightConversationID = pendingSpotlightConversationID
        self.onExternalEntry = onExternalEntry
        self.onNewsAppeared = onNewsAppeared
    }

    // MARK: - View

    var body: some View {
        Group {
#if os(macOS)
            macOSLayout
                .overlay(alignment: .center) { newsOverlay }
#else
            iOSLayout
                .safeAreaInset(edge: .top, spacing: 0) {
                    remoteBannerInset
                }
                .modifier(MobileFolderDrawerPresentation(
                    history: mobileHistory,
                    isPresented: $showsFolderDrawer,
                    onSelect: selectMobileFolder
                ))
                .overlay(alignment: .center) {
                    if centersNewsInWindow { newsOverlay }
                }
#endif
        }
        .onChange(of: pendingSpotlightConversationID, initial: true) {
            guard let id = pendingSpotlightConversationID else { return }
            onExternalEntry()
            pendingSpotlightConversationID = nil
            viewModel.send(.spotlightConversationRequested(id))
        }
        .task {
            viewModel.send(.viewAppeared)
        }
        .onChange(of: viewModel.isPrivateChatRequested, initial: true) {
            guard viewModel.isPrivateChatRequested else { return }
#if os(iOS)
            showsFolderDrawer = false
            dismissSidebarSearch()
            openConversation(nil)
            selectedTab = .chats
#elseif os(macOS)
            openConversation(nil)
            showMacHistoryForExternalEntry()
#endif
            isPrivateChatActive = true
            viewModel.send(.privateChatRequestConsumed)
        }
        .onChange(of: viewModel.pendingConversation, initial: true) {
            guard let conversation = viewModel.pendingConversation else { return }
#if os(iOS)
            showsFolderDrawer = false
            dismissSidebarSearch()
            isPrivateChatActive = false
            selectedTab = .chats
#elseif os(macOS)
            isPrivateChatActive = false
            showMacHistoryForExternalEntry()
#endif
            openConversation(conversation)
            viewModel.send(.pendingConversationConsumed)
        }
        .onChange(of: viewModel.pendingShortcutAction, initial: true) {
            guard let action = viewModel.pendingShortcutAction else { return }
            handleShortcutAction(action)
            viewModel.send(.shortcutActionConsumed)
        }
#if os(iOS)
        .onChange(of: viewModel.hasPendingShare, initial: true) {
            guard viewModel.hasPendingShare else { return }
            onExternalEntry()
            viewModel.send(.shareItemReceived)
        }
#endif
        .onChange(of: viewModel.pendingURLSchemeAction, initial: true) {
            guard viewModel.pendingURLSchemeAction != nil else { return }
            onExternalEntry()
            viewModel.send(.urlSchemeActionReceived)
        }
        .animation(.smooth, value: remoteBanner?.id)
        .modifier(reviewPresentation)
        .modifier(WhatsNewBackdrop())
        .sheet(item: $announcementWebPage) { page in
            WebContentView(title: page.title, url: page.url)
        }
    }
}

// MARK: - Private

private extension HomeView {
#if os(iOS)
    var iOSLayout: some View {
        iOSTabs
            .tabViewStyle(.sidebarAdaptable)
            .tabViewSidebarHeader {
                if UIDevice.current.userInterfaceIdiom == .pad { iPadSidebarHeader }
            }
            .tabViewSidebarFooter {
                if UIDevice.current.userInterfaceIdiom == .pad { iPadFolderSidebar }
            }
            .task { mobileHistory.send(.viewAppeared) }
            .onDisappear {
                mobileHistory.onConversationSelected = nil
                mobileHistory.onNewConversation = nil
                mobileHistory.onPrivateChatSelected = nil
            }
            .onChange(of: selectedTab) { _, tab in
                if tab != .chats {
                    showsFolderDrawer = false
                    dismissSidebarSearch()
                }
            }
            .onChange(of: selectedTab == .chats && !isSidebarSearchActive) { _, visible in
                if !visible { viewModel.send(.chatVisitEnded) }
            }
            .onChange(of: selectedConversation) { _, conversation in
                if conversation != nil {
                    showsFolderDrawer = false
                    dismissSidebarSearch()
                }
            }
            .onChange(of: isPrivateChatActive) { _, active in
                if active {
                    showsFolderDrawer = false
                    dismissSidebarSearch()
                }
            }
    }

    var iOSTabs: some View {
        TabView(selection: tabSelection) {
            Tab(value: AppTab.chats) {
                chatsTab
                    .modifier(TabBarPlacementObserver(onChange: updateSidebarPlacement))
            } label: {
                Label {
                    Text(String(localized: "Chats"))
                } icon: {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .symbolEffect(.bounce, value: selectedTab)
                }
            }
            Tab(value: AppTab.models) {
                ModelsView()
                    .modifier(TabBarPlacementObserver(onChange: updateSidebarPlacement))
            } label: {
                Label {
                    Text(String(localized: "Models"))
                } icon: {
                    Image(systemName: "brain.head.profile")
                        .symbolEffect(.bounce, value: selectedTab)
                }
            }
            Tab(value: AppTab.settings) {
                SettingsView(requestedPresentation: $requestedSettingsPresentation)
                    .modifier(TabBarPlacementObserver(onChange: updateSidebarPlacement))
            } label: {
                Label {
                    Text(String(localized: "Settings"))
                } icon: {
                    Image(systemName: "gearshape")
                        .symbolEffect(.rotate, value: selectedTab)
                }
            }
            Tab(value: AppTab.search, role: .search) {
                searchTab
                    .modifier(TabBarPlacementObserver(onChange: updateSidebarPlacement))
            } label: {
                Label(String(localized: "Search"), systemImage: "magnifyingglass")
            }
            .hidden(isSidebarSearchVisible)
        }
    }

    @ViewBuilder
    var chatsTab: some View {
        if isSidebarSearchActive {
            SearchConversationsView(
                searchText: $iPadSearchText,
                showsSearchField: false,
                sidebarFolderHistory: mobileHistory,
                onConversationSelected: openSearchResult
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(
                TapGesture().onEnded {
                    isSidebarSearchFocusRequested = false
                    isSidebarSearchFocused = false
                }
            )
        } else {
            iPhoneChatsLayout
        }
    }

    var iPhoneChatsLayout: some View {
        NavigationStack {
            ConversationListView(
                viewModel: mobileHistory,
                folderScope: Binding(get: { folderScope }, set: { mobileHistory.setFolderScope($0) }),
                activeConversationId: selectedConversation?.id,
                onShowFolders: canOpenFolderDrawer ? { showsFolderDrawer = true } : nil,
                onHistoryInteraction: { viewModel.send(.cancelPendingReview) },
                onNewConversation: openNewConversation,
                onConversationSelected: openConversation,
                onPrivateChatSelected: { isPrivateChatActive = true }
            )
            .navigationDestination(item: $selectedConversation, destination: chatDestination)
            .navigationDestination(isPresented: $isPrivateChatActive) {
                ChatView(isPrivateChat: true)
            }
        }
        .overlay(alignment: horizontalSizeClass == .regular ? .bottomTrailing : .bottom) {
            if !centersNewsInWindow { newsOverlay }
        }
    }

#endif

    func handleShortcutAction(_ action: ShortcutAction) {
        onExternalEntry()
        switch action {
        case .newChat:
            viewModel.send(.newChatShortcutTriggered)
        case .newPrivateChat:
            viewModel.send(.newPrivateChatShortcutTriggered)
        case .search:
#if os(iOS)
            showsFolderDrawer = false
            if isSidebarSearchVisible {
                activateSidebarSearch()
            } else {
                selectedTab = .search
            }
#else
            selectedConversation = nil
            isPrivateChatActive = false
            showMacHistoryForExternalEntry()
            macSearchRequested = true
#endif
        }
    }

#if os(macOS)
    var macOSLayout: some View {
        NavigationSplitView {
            MacChatSidebar(
                selection: Binding(get: { sidebarDestination }, set: selectMacDestination),
                history: macHistory,
                showsFolderIssues: selectedConversation != nil || isPrivateChatActive || !isShowingMacHistory
            )
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            remoteBannerInset
        }
        .task {
            macHistory.send(.viewAppeared)
        }
        .onChange(of: macHistory.requestedScope) { _, scope in
            if isShowingMacHistory, folderScope != scope {
                sidebarDestination = .history(scope)
            }
        }
    }

    var isShowingMacHistory: Bool {
        if case .history = sidebarDestination { return true }
        return false
    }

    func selectMacDestination(_ destination: MacChatSidebar.Destination) {
        openConversation(nil)
        isPrivateChatActive = false
        sidebarDestination = destination
        if case .history(let scope) = destination {
            macHistory.setFolderScope(scope)
        } else {
            macHistory.moveSelection = nil
        }
    }

    func showMacHistoryForExternalEntry() {
        if !isShowingMacHistory {
            sidebarDestination = .history(.all)
            macHistory.setFolderScope(.all)
        }
    }

    @ViewBuilder
    var detailContent: some View {
        switch sidebarDestination {
        case .history:
            NavigationStack {
                ConversationListView(
                    viewModel: macHistory,
                    folderScope: Binding(get: { folderScope }, set: { selectMacDestination(.history($0)) }),
                    activeConversationId: selectedConversation?.id,
                    macSearchRequest: $macSearchRequested,
                    onHistoryInteraction: { viewModel.send(.cancelPendingReview) },
                    onNewConversation: openNewConversation,
                    onConversationSelected: openConversation,
                    onPrivateChatSelected: {
                        openConversation(nil)
                        isPrivateChatActive = true
                    }
                )
                .navigationDestination(item: $selectedConversation, destination: chatDestination)
                .navigationDestination(isPresented: $isPrivateChatActive) {
                    ChatView(isPrivateChat: true)
                }
            }
            .focusedSceneValue(\.conversationListViewModel, macHistory)
        case .models:
            ModelsView()
        case .settings:
            SettingsView(requestedPresentation: $requestedSettingsPresentation)
        }
    }
#endif

    func openNewConversation(_ conversation: Conversation) {
#if os(macOS)
        isPrivateChatActive = false
#endif
        if case .folder(let id) = folderScope {
            newChatPlacement = (conversation.id, id)
        } else {
            newChatPlacement = nil
        }
        selectedConversation = conversation
    }

    func chatDestination(_ conversation: Conversation) -> some View {
        let folderID = newChatPlacement?.conversationID == conversation.id ? newChatPlacement?.folderID : nil
        return ChatView(
            conversation: conversation,
            shareItem: viewModel.pendingShareItem,
            urlSchemeText: viewModel.pendingURLSchemeText,
            viewModel: viewModel.makeChatViewModel(for: conversation, initialFolderID: folderID, skills: .shared),
            onForkCreated: { fork in
                guard selectedConversation?.id == conversation.id, !isPrivateChatActive else { return }
#if os(iOS)
                guard selectedTab == .chats, !isSidebarSearchActive else { return }
#endif
                openConversation(fork)
            },
            onShareItemProcessed: { viewModel.send(.shareItemConsumed) },
            onURLSchemeTextProcessed: { viewModel.send(.urlSchemeTextConsumed) }
        )
        .id(conversation.id)
    }

    var newsOverlay: some View {
        ZStack {
            if let news = visibleNews {
                WhatsNewView(
                    news: news,
                    onContinue: { dismissNews(news, performAction: false) },
                    onAction: { dismissNews(news, performAction: true) }
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .transition(reduceMotion ? .opacity : .offset(y: 10).combined(with: .opacity))
                .onAppear(perform: onNewsAppeared)
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.24), value: visibleNews?.id)
    }

    var reviewPresentation: HomeReviewPresentation {
        HomeReviewPresentation(
            viewModel: viewModel,
            conversationID: selectedConversation?.id,
            showingHistory: isHistoryVisible && announcementWebPage == nil,
            folderScope: folderScope
        )
    }
}

extension HomeView {
    var visibleNews: RemoteWhatsNew? {
        guard isHistoryVisible, !LaunchAnnouncementSession.shared.hasExternalEntry else { return nil }
        return remoteWhatsNew
    }

    private var isHistoryVisible: Bool {
        guard selectedConversation == nil, !isPrivateChatActive, !hasPendingExternalEntry else { return false }
#if os(iOS)
        return selectedTab == .chats && !isSidebarSearchActive && !showsFolderDrawer
#else
        guard isShowingMacHistory, !macSearchRequested else { return false }
        if case .loaded(let loaded) = macHistory.state, !loaded.searchQuery.isEmpty { return false }
        return true
#endif
    }

    private var hasPendingExternalEntry: Bool {
        pendingSpotlightConversationID != nil || viewModel.pendingURLSchemeAction != nil
            || viewModel.pendingShortcutAction != nil || viewModel.hasPendingShare
    }

    func routeToSettings(_ presentation: SettingsPresentation) {
#if os(iOS)
        selectedTab = .settings
#else
        selectMacDestination(.settings)
#endif
        requestedSettingsPresentation = presentation
    }

    func openConversation(_ conversation: Conversation?) {
        newChatPlacement = nil
        selectedConversation = conversation
    }
}

// MARK: - Hashable

extension Conversation: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

#Preview {
    HomeView()
}
