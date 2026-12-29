//
//  ConversationListViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import Foundation

@Observable
@MainActor
final class ConversationListViewModel {
    // MARK: - Properties

    enum State: Equatable {
        case loading
        case loaded(LoadedState)
    }

    struct LoadedState: Equatable {
        var conversations: [Conversation] = []
        var selectedConversation: Conversation?
        var availableModels: [LLMModel] = []
        var errorMessage: String?
        var searchQuery: String = ""
        var filteredConversations: [Conversation] = []
        var activeTagFilter: String?
        var folderScope: ConversationFolderScope = .all
        var folders: [ConversationFolder] = []
        var folderIDs: [UUID: UUID] = [:]
        var hasLoadedFolders = false
        var searchesAllFolders = false
        var backupData: Data?
        var importResult: ImportConversationsResult?
    }

    private(set) var state: State
    private(set) var isRefreshingManually = false
    let manageFoldersUseCase: ManageConversationFoldersUseCaseProtocol
    let conversationEventsUseCase: ConversationEventsUseCaseProtocol
    var requestedScope: ConversationFolderScope = .all
    var folderLoadID = UUID()
    var folderIssue: FolderIssue?
    var isSavingFolderChange = false
    var moveSelection: Set<UUID>?
    var onNewConversation: ((Conversation) -> Void)?

    private let loadConversationsUseCase: LoadConversationsUseCaseProtocol
    private let deleteConversationUseCase: DeleteConversationUseCaseProtocol
    private let pinConversationUseCase: PinConversationUseCaseProtocol
    private let updateConversationTagsUseCase: UpdateConversationTagsUseCaseProtocol
    private let renameConversationUseCase: RenameConversationUseCaseProtocol
    private let fetchModelsUseCase: FetchModelsUseCaseProtocol
    private let syncConversationsUseCase: SyncConversationsUseCaseProtocol
    private let exportConversationUseCase: ExportConversationUseCaseProtocol
    private let exportBackupUseCase: ExportBackupUseCaseProtocol
    private let importConversationsUseCase: ImportConversationsUseCaseProtocol
    let getChatPreferencesUseCase: GetChatPreferencesUseCaseProtocol
    let cloudSettings: ObserveCloudSyncIntentUseCaseProtocol
    private let manageMemoryTipUseCase: ManageMemoryTipUseCaseProtocol
    let cloudRetryDelays: [Duration]
    var errorDismissTask: Task<Void, Never>?
    var hasStartedInitialLoad = false

    var cloudRetryTask: Task<Void, Never>?
    @ObservationIgnored private var resetObservation: AnyCancellable?
    @ObservationIgnored private var intentObservation: AnyCancellable?
    @ObservationIgnored private var historyObservation: Task<Void, Never>?
    @ObservationIgnored private var historyGeneration = 0
    @ObservationIgnored var syncGeneration = 0
    @ObservationIgnored private(set) var pendingOperations: [UUID: Task<Void, Never>] = [:]
    var onConversationSelected: ((Conversation?) -> Void)?
    var onPrivateChatSelected: (() -> Void)?

    // MARK: - Init

    init(
        state: State = .loading,
        loadConversationsUseCase: LoadConversationsUseCaseProtocol = LoadConversationsUseCase(),
        deleteConversationUseCase: DeleteConversationUseCaseProtocol = DeleteConversationUseCase(),
        pinConversationUseCase: PinConversationUseCaseProtocol = PinConversationUseCase(),
        updateConversationTagsUseCase: UpdateConversationTagsUseCaseProtocol = UpdateConversationTagsUseCase(),
        renameConversationUseCase: RenameConversationUseCaseProtocol = RenameConversationUseCase(),
        fetchModelsUseCase: FetchModelsUseCaseProtocol = FetchModelsUseCase(),
        syncConversationsUseCase: SyncConversationsUseCaseProtocol = SyncConversationsUseCase(),
        exportConversationUseCase: ExportConversationUseCaseProtocol = ExportConversationUseCase(),
        exportBackupUseCase: ExportBackupUseCaseProtocol = ExportBackupUseCase(),
        importConversationsUseCase: ImportConversationsUseCaseProtocol = ImportConversationsUseCase(),
        getChatPreferencesUseCase: GetChatPreferencesUseCaseProtocol = GetChatPreferencesUseCase(),
        cloudSettings: ObserveCloudSyncIntentUseCaseProtocol = ManageCloudSyncSettingsUseCase(),
        resetEvents: ObserveAppDataResetUseCaseProtocol = AppDataResetEventsUseCase(),
        manageMemoryTipUseCase: ManageMemoryTipUseCaseProtocol = ManageMemoryTipUseCase(),
        manageFoldersUseCase: ManageConversationFoldersUseCaseProtocol = ManageConversationFoldersUseCase(),
        conversationEventsUseCase: ConversationEventsUseCaseProtocol = ConversationEventsUseCase(),
        cloudRetryDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4), .seconds(8)]
    ) {
        self.state = state
        self.loadConversationsUseCase = loadConversationsUseCase
        self.deleteConversationUseCase = deleteConversationUseCase
        self.pinConversationUseCase = pinConversationUseCase
        self.updateConversationTagsUseCase = updateConversationTagsUseCase
        self.renameConversationUseCase = renameConversationUseCase
        self.fetchModelsUseCase = fetchModelsUseCase
        self.syncConversationsUseCase = syncConversationsUseCase
        self.exportConversationUseCase = exportConversationUseCase
        self.exportBackupUseCase = exportBackupUseCase
        self.importConversationsUseCase = importConversationsUseCase
        self.getChatPreferencesUseCase = getChatPreferencesUseCase
        self.cloudSettings = cloudSettings
        self.manageMemoryTipUseCase = manageMemoryTipUseCase
        self.manageFoldersUseCase = manageFoldersUseCase
        self.conversationEventsUseCase = conversationEventsUseCase
        self.cloudRetryDelays = cloudRetryDelays
        resetObservation = resetEvents.resetSources.sink { [weak self] _ in self?.resetHistory() }
        intentObservation = cloudSettings.observeIntentChanges { [weak self] in self?.invalidateRetries() }
        historyObservation = observeConversationUpdated()
    }

    isolated deinit {
        historyObservation?.cancel()
        cloudRetryTask?.cancel()
        errorDismissTask?.cancel()
    }

    private func resetHistory() {
        historyGeneration += 1
        invalidateRetries()
        for task in pendingOperations.values { task.cancel() }
        pendingOperations.removeAll()
        errorDismissTask?.cancel()
        errorDismissTask = nil
        isRefreshingManually = false
        folderLoadID = UUID()
        requestedScope = .all
        moveSelection = nil
        folderIssue = nil
        isSavingFolderChange = false
        guard hasStartedInitialLoad || state != .loading else { return }
        hasStartedInitialLoad = false
        loadData(afterReset: true)
    }

    @discardableResult
    func runUntilReset(
        onFinish: (@MainActor () -> Void)? = nil,
        _ operation: @escaping @MainActor () async -> Void
    ) -> Task<Void, Never> {
        let id = UUID()
        let task = Task {
            defer {
                if pendingOperations.removeValue(forKey: id) != nil { onFinish?() }
            }
            guard !Task.isCancelled else { return }
            await operation()
        }
        pendingOperations[id] = task
        return task
    }

    // MARK: - Input functions

    func updateLoadedState(_ loaded: LoadedState) {
        state = .loaded(loaded)
    }

    func send(_ event: Event) {
        switch event {
        case .viewAppeared:
            loadData()
        case .conversationCountChanged(let count):
            manageMemoryTipUseCase.recordConversationCount(count)
        case .newConversationTapped:
            createNewConversation()
        case .newPrivateConversationTapped:
            onPrivateChatSelected?()
        case .refreshTapped:
            guard !isRefreshingManually else { return }
            isRefreshingManually = true
            runUntilReset(onFinish: { self.isRefreshingManually = false }, { [self] in
                await refreshAsync()
            })
        case .conversation(let event):
            handleConversationEvent(event)
        case .filter(let event):
            handleFilterEvent(event)
        case .backup(let event):
            handleBackupEvent(event)
        }
    }

    func exportConversation(_ chat: Conversation) throws -> Data {
        guard case .loaded(let loaded) = state, loaded.conversations.contains(chat) else {
            throw CloudSyncError.staleConversationRevision
        }
        return try exportConversationUseCase.execute(chat)
    }

    func loadData(afterReset: Bool = false) {
        guard !hasStartedInitialLoad else { return }
        hasStartedInitialLoad = true
        state = .loading

        runUntilReset { [self] in
            do {
                let conversations = try await loadConversationsUseCase.executeLocally()
                guard !Task.isCancelled else { return }
                var loaded = LoadedState(conversations: conversations, folderScope: requestedScope)
                applySearchFilter(&loaded)
                state = .loaded(loaded)
                await reloadFolders()

                // Let SwiftUI render local data before starting iCloud work.
                if !afterReset || cloudSettings.isEnabled {
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    await synchronizeAndReloadConversations()
                }
            } catch {
                guard !Task.isCancelled else { return }
                state = .loaded(LoadedState(errorMessage: error.localizedDescription, folderScope: requestedScope))
                scheduleErrorDismiss()
                // Folder metadata has its own store and retry state, even when the history cannot be read.
                await reloadFolders()
                return
            }

            guard !Task.isCancelled else { return }
            var models: [LLMModel] = []
            do {
                models = fetchModelsUseCase.isConfigured ? try await fetchModelsUseCase.execute() : []
            } catch {
                // Continue with empty models — user can still view conversations
            }

            guard !Task.isCancelled, case .loaded(var loadedState) = state else { return }
            loadedState.availableModels = models
            state = .loaded(loadedState)
        }
    }

    func reloadConversations() async {
        if let error = await reloadHistory() { showError(error) }
    }

    private func reloadHistory() async -> Error? {
        guard !Task.isCancelled, case .loaded = state else { return nil }
        historyGeneration += 1
        let generation = historyGeneration
        do {
            let conversations = try await loadConversationsUseCase.executeLocally()
            guard !Task.isCancelled, generation == historyGeneration,
                  case .loaded(var current) = state else { return nil }
            current.conversations = conversations
            current.reconcileSelection()
            applySearchFilter(&current)
            state = .loaded(current)
        } catch {
            guard !Task.isCancelled, generation == historyGeneration else { return nil }
            await reloadFolders()
            return generation == historyGeneration ? error : nil
        }
        await reloadFolders()
        return nil
    }

    func synchronizeAndReloadConversations(retryAttempt: Int = 0) async {
        let generation = syncGeneration
        let result = await syncConversationsUseCase.execute()
        guard !Task.isCancelled, generation == syncGeneration else { return }
        await reloadConversations()
        guard !Task.isCancelled, generation == syncGeneration else { return }
        scheduleCloudRetry(for: result, attempt: retryAttempt)
    }
}

// MARK: - Private

private extension ConversationListViewModel {
    func handleConversationEvent(_ event: ConversationEvent) {
        switch event {
        case .tapped(let conversation):
            selectConversation(conversation)
        case .deleted(let id):
            runUntilReset { [self] in await deleteConversation(id) }
        case .pinToggled(let id):
            runUntilReset { [self] in await togglePin(id) }
        case .tagsUpdated(let id, let tags):
            runUntilReset { [self] in await updateTags(id, tags: tags) }
        case .titleEdited(let id, let title):
            runUntilReset { [self] in await renameConversation(id, newTitle: title) }
        }
    }

    func handleFilterEvent(_ event: FilterEvent) {
        switch event {
        case .searchChanged(let query):
            updateSearch(query)
        case .tagChanged(let tag):
            updateTagFilter(tag)
        case .scopeChanged(let scope):
            setFolderScope(scope)
        case .searchAllFolders(let enabled):
            guard case .loaded(var loaded) = state else { return }
            loaded.searchesAllFolders = enabled
            applySearchFilter(&loaded)
            state = .loaded(loaded)
        }
    }

    func handleBackupEvent(_ event: BackupEvent) {
        switch event {
        case .exportTapped:
            runUntilReset { [self] in await exportBackup() }
        case .dataConsumed:
            clearBackupData()
        case .imported(let data):
            runUntilReset { [self] in await importBackup(data) }
        case .resultConsumed:
            clearImportResult()
        case .errorConsumed:
            clearErrorMessage()
        case .readFailed:
            showErrorMessage(String(localized: "Unable to read the backup file."))
        case .exportWriteFailed:
            showErrorMessage(String(localized: "Unable to save the backup file."))
        }
    }

    func createNewConversation() {
        guard case .loaded(let loadedState) = state else { return }

        // Chat resolves availability against its own catalog. History may predate the current default.
        let saved = getChatPreferencesUseCase.getSelectedModelId() ?? ""
        let useFallback = saved.isEmpty && !getChatPreferencesUseCase.requiresModelSelection
        let modelId = useFallback ? loadedState.availableModels.first?.id ?? "" : saved

        let conversation = Conversation(modelId: modelId)
        if let onNewConversation {
            onNewConversation(conversation)
        } else {
            onConversationSelected?(conversation)
        }
    }

    func selectConversation(_ conversation: Conversation) {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.selectedConversation = conversation
        state = .loaded(loadedState)
        onConversationSelected?(conversation)
    }

    func deleteConversation(_ id: UUID) async {
        guard case .loaded(let initial) = state else { return }
        let wasSelected = initial.selectedConversation?.id == id
        do {
            try await deleteConversationUseCase.execute(id)
            guard !Task.isCancelled, case .loaded(var loadedState) = state else { return }
            // The deletion notification may have already cleared the selection during the await.
            let selectedID = loadedState.selectedConversation?.id
            loadedState.conversations.removeAll { $0.id == id }
            applyHistoryChange(&loadedState)
            if selectedID == id || (wasSelected && selectedID == nil) { onConversationSelected?(nil) }
        } catch {
            showError(error)
        }
    }

    func applyHistoryChange(_ loadedState: inout LoadedState) {
        historyGeneration += 1
        loadedState.reconcileSelection()
        applySearchFilter(&loadedState)
        state = .loaded(loadedState)
    }

    func togglePin(_ id: UUID) async {
        guard case .loaded(let initialState) = state,
              let conversation = initialState.conversations.first(where: { $0.id == id }) else { return }
        let newValue = !conversation.isPinned
        do {
            try await pinConversationUseCase.execute(id, isPinned: newValue)
            guard !Task.isCancelled, case .loaded(var loadedState) = state,
                  let index = loadedState.conversations.firstIndex(where: { $0.id == id }) else { return }
            loadedState.conversations[index].isPinned = newValue
            applyHistoryChange(&loadedState)
        } catch {
            showError(error)
        }
    }

    func updateTags(_ id: UUID, tags: [ConversationTag]) async {
        do {
            let savedTags = try await updateConversationTagsUseCase.execute(id, tags: tags)
            guard !Task.isCancelled, case .loaded(var loadedState) = state,
                  let index = loadedState.conversations.firstIndex(where: { $0.id == id }) else { return }
            loadedState.conversations[index].tags = savedTags
            applyHistoryChange(&loadedState)
        } catch {
            showError(error)
        }
    }

    func renameConversation(_ id: UUID, newTitle: String) async {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              case .loaded(let initialState) = state,
              initialState.conversations.contains(where: { $0.id == id }) else { return }
        do {
            try await renameConversationUseCase.execute(id, newTitle: trimmed)
            guard !Task.isCancelled, case .loaded(var loadedState) = state,
                  let index = loadedState.conversations.firstIndex(where: { $0.id == id }) else { return }
            loadedState.conversations[index].title = trimmed
            loadedState.conversations[index].updatedAt = Date()
            applyHistoryChange(&loadedState)
        } catch {
            showError(error)
        }
    }

    func exportBackup() async {
        do {
            let data = try await exportBackupUseCase.execute()
            guard !Task.isCancelled, case .loaded(var loadedState) = state else { return }
            loadedState.backupData = data
            loadedState.errorMessage = nil
            state = .loaded(loadedState)
        } catch {
            showError(error)
        }
    }

    func clearBackupData() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.backupData = nil
        state = .loaded(loadedState)
    }

    func importBackup(_ data: Data) async {
        do {
            let result = try await importConversationsUseCase.execute(data)
            try Task.checkCancellation()
            let refreshError = await reloadHistory()
            guard !Task.isCancelled, case .loaded(var loadedState) = state else { return }
            errorDismissTask?.cancel()
            loadedState.errorMessage = refreshError?.localizedDescription
            loadedState.importResult = result
            state = .loaded(loadedState)
            conversationEventsUseCase.publishUpdate()
        } catch {
            showError(error)
        }
    }

    func clearImportResult() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.importResult = nil
        state = .loaded(loadedState)
    }

    func clearErrorMessage() {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.errorMessage = nil
        state = .loaded(loadedState)
    }

    func showError(_ error: Error) {
        guard !Task.isCancelled, !(error is CancellationError) else { return }
        showErrorMessage(error.localizedDescription)
    }

    func showErrorMessage(_ message: String) {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.errorMessage = message
        state = .loaded(loadedState)
        guard loadedState.importResult == nil else { return }
        scheduleErrorDismiss()
    }

    func scheduleErrorDismiss() {
        errorDismissTask?.cancel()
        errorDismissTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, case .loaded(var currentState) = state else { return }
            currentState.errorMessage = nil
            state = .loaded(currentState)
        }
    }
}
