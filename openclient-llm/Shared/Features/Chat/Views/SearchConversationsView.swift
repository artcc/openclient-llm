//
//  SearchConversationsView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 03/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct SearchConversationsView: View {
    // MARK: - Properties

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.tabListLayout) private var listLayout

    @State private var viewModel = ConversationListViewModel()
    @State private var localSearchText = ""
    @State private var selectedConversation: Conversation?
    @State private var isSearchPresented = false
    @FocusState private var isSearchFocused: Bool

    private let externalSearchText: Binding<String>?
    private let showsSearchField: Bool
    private let isSearchActive: Bool
    private let sidebarFolderHistory: ConversationListViewModel?
    private let onConversationSelected: ((Conversation) -> Void)?

    // MARK: - Init

    init(
        searchText: Binding<String>? = nil,
        showsSearchField: Bool = true,
        isSearchActive: Bool = true,
        sidebarFolderHistory: ConversationListViewModel? = nil,
        onConversationSelected: ((Conversation) -> Void)? = nil
    ) {
        externalSearchText = searchText
        self.showsSearchField = showsSearchField
        self.isSearchActive = isSearchActive
        self.sidebarFolderHistory = sidebarFolderHistory
        self.onConversationSelected = onConversationSelected
    }

    // MARK: - View

    var body: some View {
        searchPresentation
            .onChange(of: searchText) { _, newValue in
                viewModel.send(.searchChanged(newValue))
            }
            .onChange(of: isLoaded) { _, loaded in
                if loaded {
                    viewModel.send(.searchChanged(searchText))
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    viewModel.refresh()
                }
            }
            .task {
                viewModel.send(.viewAppeared)
            }
    }
}

// MARK: - Private

private extension SearchConversationsView {
    var searchText: String { searchBinding.wrappedValue }

    var searchBinding: Binding<String> { externalSearchText ?? $localSearchText }

    var isLoaded: Bool {
        if case .loaded = viewModel.state { return true }
        return false
    }

    @ViewBuilder
    var searchPresentation: some View {
        if showsSearchField {
#if os(iOS)
            if externalSearchText != nil {
                searchNavigation
                    .searchFocused($isSearchFocused)
                    .searchable(
                        text: searchBinding,
                        isPresented: $isSearchPresented,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: String(localized: "Search") + "..."
                    )
                    .onChange(of: isSearchActive, initial: true) { _, active in
                        if active {
                            isSearchPresented = true
                        }
                        isSearchFocused = active
                    }
                    .onDisappear {
                        isSearchFocused = false
                    }
            } else {
                searchNavigation
                    .searchable(
                        text: searchBinding,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: String(localized: "Search conversations...")
                    )
            }
#else
            searchNavigation
                .searchable(text: searchBinding, prompt: String(localized: "Search conversations..."))
#endif
        } else {
            searchNavigation
        }
    }

    var searchNavigation: some View {
        NavigationStack {
            Group {
                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView {
                        Label("Search Conversations", systemImage: "magnifyingglass")
                    } description: {
                        Text("Search your conversations by title or message content")
                    }
                } else if case .loaded(let loadedState) = viewModel.state, loadedState.searchQuery == searchText {
                    searchContent(loadedState)
                } else {
                    ProgressView()
                        .accessibilityLabel(String(localized: "Loading conversations..."))
                        .tint(.secondary)
                }
            }
            .navigationTitle(String(localized: "Search"))
            .safeAreaInset(edge: .top, spacing: 0) {
                if sidebarFolderHistory == nil {
                    ConversationFolderIssueView(viewModel: viewModel)
                        .padding(.horizontal, listLayout.margin)
                }
            }
            .navigationDestination(item: $selectedConversation) { conversation in
                ChatView(conversation: conversation) {
                    viewModel.refresh()
                }
            }
        }
    }

    @ViewBuilder
    func searchContent(_ loadedState: ConversationListViewModel.LoadedState) -> some View {
        let conversations = loadedState.filteredConversations
        if conversations.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else if let sidebarFolderHistory, case .loaded(let sidebarState) = sidebarFolderHistory.state {
            resultsList(conversations, loadedState: sidebarState)
        } else {
            resultsList(conversations, loadedState: loadedState)
        }
    }

    func resultsList(_ conversations: [Conversation], loadedState: ConversationListViewModel.LoadedState) -> some View {
        List {
            ForEach(conversations) { conversation in
                Button {
                    if let onConversationSelected {
                        isSearchFocused = false
                        onConversationSelected(conversation)
                    } else {
                        selectedConversation = conversation
                    }
                } label: {
                    conversationRow(conversation, folderName: loadedState.folderName(for: conversation.id))
                }
                .buttonStyle(.plain)
                .accessibilityValue(conversation.isPinned ? String(localized: "Pinned") : "")
                .listRowBackground(Color.clear)
                .listRowInsets(listLayout.conversationRowInsets)
            }
        }
        .listStyle(.plain)
        .frame(maxWidth: listLayout.maximumWidth)
        .frame(maxWidth: .infinity)
    }

    func conversationRow(_ conversation: Conversation, folderName: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: conversation.isPinned ? "pin.fill" : "sparkles")
                .accessibilityHidden(true)
                .font(.system(size: 14))
                .foregroundStyle(conversation.isPinned ? .orange : Color.appAccent)
#if os(macOS)
                .frame(width: 28, height: 28)
#else
                .frame(width: 32, height: 32)
#endif
                .glassEffect(.regular, in: .circle)

            VStack(alignment: .leading, spacing: 4) {
                Text(conversationTitle(conversation))
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let lastMessage = conversation.messages.last(where: { $0.role != .system }) {
                    Text(lastMessage.content)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                FlowLayout(spacing: 4) {
                    Text(formattedDate(conversation.updatedAt))
                        .lineLimit(1)
                        .padding(.vertical, 2)
                    if let folderName {
                        ConversationFolderCaption(name: folderName)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 12)
#if os(macOS)
        .padding(.vertical, 6)
#else
        .padding(.vertical, 8)
#endif
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }

    func conversationTitle(_ conversation: Conversation) -> String {
        if !conversation.title.isEmpty {
            return conversation.title
        }
        if let firstUserMessage = conversation.messages.first(where: { $0.role == .user }) {
            let preview = firstUserMessage.content.prefix(50)
            return preview.count < firstUserMessage.content.count
                ? "\(preview)..."
                : String(preview)
        }
        return String(localized: "New Chat")
    }

    func formattedDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        } else if calendar.isDateInYesterday(date) {
            return String(localized: "Yesterday")
        } else if let daysAgo = calendar.dateComponents([.day], from: date, to: .now).day, daysAgo < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        } else {
            return date.formatted(date: .abbreviated, time: .omitted)
        }
    }
}

#Preview {
    SearchConversationsView()
}

#Preview("Sidebar search without a query") {
    SearchConversationsView(searchText: .constant(""), showsSearchField: false)
}

#Preview("Search result with large text") {
    SearchConversationsView()
        .conversationRow(Conversation(
            title: "Review the interface across iPhone, iPad, and Mac",
            modelId: "Preview",
            messages: [.init(role: .assistant, content: "Compare the layouts at different window sizes.")]
        ), folderName: "Design")
        .frame(width: 320)
        .padding()
        .environment(\.dynamicTypeSize, .accessibility1)
}
