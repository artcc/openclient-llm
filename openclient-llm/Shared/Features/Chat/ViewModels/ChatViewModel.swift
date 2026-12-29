//
//  ChatViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class ChatViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case viewDisappeared
        case conversationLoaded(Conversation)
        case inputChanged(String)
        case sendTapped
        case stopStreamingTapped
        case suggestionTapped(String)
        case modelSelected(LLMModel)
        case serverToolsChanged(DeviceToolConsent?)
        case systemPromptChanged(String)
        case attachmentAdded(data: Data, fileName: String, type: ChatMessage.AttachmentType)
        case attachmentRemoved(UUID)
        case imagesSelected([ImageInput])
        case itemsDropped([AttachmentInput])
        case imageReattached(messageId: UUID, attachmentId: UUID)
        case modelParametersChanged(ModelParameters)
        case contextWindowChanged(Int?)
        case modelConfigurationChanged(ChatModelConfiguration)
        case speakMessageTapped(ChatMessage)
        case stopSpeakingTapped(UUID)
        case startRecordingTapped
        case stopRecordingTapped
        case cancelRecordingTapped
        case exportConversation
        case exportDataConsumed
        case regenerateLastResponse
        case retryInterruptedResponse(UUID)
        case editMessage(id: UUID, newContent: String)
        case forkFromMessage(UUID)
        case branchedConversationConsumed
        case webSearchToggled
        case mcpButtonTapped, mcpToolsRefreshed
        case mcpToolToggled(toolId: String, enabled: Bool)
        case mcpToolsToggled(toolIds: [String], enabled: Bool)
        case mcpToolPermissionChanged(toolId: String, permission: MCPToolPermission)
        case mcpToolsPermissionChanged(toolIds: [String], permission: MCPToolPermission)
        case mcpAuthorizationDecision(batchId: UUID, requestId: UUID, decision: MCPToolAuthorizationDecision)
        case mcpAuthorizationSubmitted(batchId: UUID)
        case mcpAuthorizationDismissed(batchId: UUID)
        case toggleFavourite(UUID)
    }

    var state: State

    var onConversationUpdated: (() -> Void)?
    var onForkCreated: ((Conversation) -> Void)?
    let isPrivateChat: Bool
    private let logUseCase: LogUseCaseProtocol
    let manageAppReviewUseCase: ManageAppReviewUseCaseProtocol?
    let consumeChatInputUseCase: ConsumeChatInputUseCaseProtocol?
    @ObservationIgnored var reviewAttempt: (id: UUID, initialAttachmentCount: Int)?
    let draftStore: ChatDraftStore
    var editingText: String?
    @ObservationIgnored var pendingDrafts: [UUID: PendingDraft] = [:]
    @ObservationIgnored var draftSaveTask: Task<Void, Never>?

    let fetchModelsUseCase: FetchModelsUseCaseProtocol
    let deviceModels: any DeviceChatModels
    @ObservationIgnored var deviceObservationTask: Task<Void, Never>?
    @ObservationIgnored var deviceResetObserver: NSObjectProtocol?
    let prepareImageAttachmentUseCase: PrepareImageAttachmentUseCaseProtocol
    let attachmentRepository: AttachmentRepositoryProtocol
    let streamMessageUseCase: StreamMessageUseCaseProtocol?
    let generateImageUseCase: GenerateImageUseCaseProtocol?
    let imageToolChatRepository: ChatRepositoryProtocol?
    let imageToolGenerationUseCase: GenerateImageUseCaseProtocol?
    let agentStreamUseCase: AgentStreamUseCaseProtocol?
    let webSearchUseCase: WebSearchUseCaseProtocol?
    let saveConversationUseCase: SaveConversationUseCaseProtocol
    let synthesizeSpeechUseCase: SynthesizeSpeechUseCaseProtocol?
    let transcribeAudioUseCase: TranscribeAudioUseCaseProtocol?
    let exportConversationUseCase: ExportConversationUseCaseProtocol
    let branchConversationUseCase: BranchConversationUseCaseProtocol
    let getChatPreferencesUseCase: GetChatPreferencesUseCaseProtocol
    let saveSelectedModelUseCase: SaveSelectedModelUseCaseProtocol
    let setWebSearchEnabledUseCase: SetWebSearchEnabledUseCaseProtocol
    let fetchMCPToolsUseCase: FetchMCPToolsUseCaseProtocol
    let settingsManager: SettingsManagerProtocol
    let mcpAuthorizationCoordinator: MCPToolAuthorizationCoordinator
    let resolveAudioModelIdsUseCase: ResolveAudioModelIdsUseCaseProtocol
    let getUserProfileContextUseCase: GetUserProfileContextUseCaseProtocol?
    let getMemoryContextUseCase: GetMemoryContextUseCaseProtocol?
    let manageMemoryUseCase: ManageMemoryUseCaseProtocol?
    let getConversationStartersUseCase: GetConversationStartersUseCaseProtocol
    let playAudioUseCase: any PlayAudioUseCaseProtocol
    let recordAudioUseCase: any RecordAudioUseCaseProtocol
    let triggerHapticFeedbackUseCase: TriggerHapticFeedbackUseCaseProtocol
    let streamingBackgroundUseCase: StreamingBackgroundUseCaseProtocol
    let notifyStreamingCompletedUseCase: NotifyStreamingCompletedUseCaseProtocol
    let compactConversationUseCase: CompactConversationUseCaseProtocol?
    var streamTask: Task<Void, Never>?
    @ObservationIgnored var streamingUpdateBuffer = StreamingUpdateBuffer()
    @ObservationIgnored var backgroundPersistenceObserver: NSObjectProtocol?
    var pendingPreflightCompaction: PendingPreflightCompaction?
    var persistenceTask: Task<PersistenceResult, Never>?
    var persistenceBase: Conversation?
    var queuedPersistenceConversation: Conversation?
    var persistenceGeneration = 0
    var persistenceResetGeneration = 0
    var loadTask: Task<Void, Never>?
    @ObservationIgnored var deviceTurn: DeviceTurn?
    var activeAssistantMessageId: UUID?
    var activeModelConfiguration: ChatModelConfiguration?
    var modelConfigurationObservationTask: Task<Void, Never>?
    var backgroundPersistenceCheckpointTask: Task<Void, Never>?
    var backgroundPersistenceFingerprint: Int?
    var errorDismissTask: Task<Void, Never>?
    var durationTrackingTask: Task<Void, Never>?
    var recordingStartTask: Task<Void, Never>?
    var transcriptionTask: Task<Void, Never>?
    @ObservationIgnored var speechTask: Task<Void, Never>?
    @ObservationIgnored var speechOperation: SpeechOperation?
    var audioGeneration = 0
    var mcpSettingsObservationTask: Task<Void, Never>?
    var builtInToolSettingsObservationTask: Task<Void, Never>?
    var mcpDiscoveryTask: Task<Void, Never>?
    var mcpDiscoveryGeneration = 0
    var observedMCPAuthorizationScope: String?
    var pendingConversation: Conversation?
    @ObservationIgnored var initialFolderID: UUID?
    var isPreparingAppHandoff = false
    var attachmentPreparationCount = 0
    var attachmentPreparationGeneration = 0
    var attachmentPreparationTask: Task<Void, Never>?
    let skills: SkillCatalog
    let skillRequester = UUID()
    var selectedSkill: SkillInfo?
    var skillPreparation: Task<Void, Never>?
    @ObservationIgnored var skillObserver: NSObjectProtocol?
    @ObservationIgnored var activeSkillRun: SkillRun?

    // MARK: - Init

    static func standalone(conversation: Conversation? = nil, skills: SkillCatalog) -> ChatViewModel {
        ChatViewModel(conversation: conversation, manageAppReviewUseCase: ManageAppReviewUseCase(), skills: skills)
    }

    init(
        conversation: Conversation? = nil,
        initialFolderID: UUID? = nil,
        isPrivateChat: Bool = false,
        logUseCase: LogUseCaseProtocol = LogUseCase(),
        manageAppReviewUseCase: ManageAppReviewUseCaseProtocol? = nil,
        consumeChatInputUseCase: ConsumeChatInputUseCaseProtocol? = nil,
        skills: SkillCatalog = SkillCatalog(),
        draftStore: ChatDraftStore = .shared,
        state: State = .loading,
        fetchModelsUseCase: FetchModelsUseCaseProtocol = FetchModelsUseCase(),
        deviceModels: any DeviceChatModels = DeviceModelManager.shared,
        prepareImageAttachmentUseCase: PrepareImageAttachmentUseCaseProtocol = PrepareImageAttachmentUseCase(),
        attachmentRepository: AttachmentRepositoryProtocol = AttachmentRepository(),
        streamMessageUseCase: StreamMessageUseCaseProtocol? = nil,
        generateImageUseCase: GenerateImageUseCaseProtocol? = nil,
        agentStreamUseCase: AgentStreamUseCaseProtocol? = nil,
        webSearchUseCase: WebSearchUseCaseProtocol? = nil,
        saveConversationUseCase: SaveConversationUseCaseProtocol = SaveConversationUseCase(),
        synthesizeSpeechUseCase: SynthesizeSpeechUseCaseProtocol? = nil,
        transcribeAudioUseCase: TranscribeAudioUseCaseProtocol? = nil,
        exportConversationUseCase: ExportConversationUseCaseProtocol = ExportConversationUseCase(),
        branchConversationUseCase: BranchConversationUseCaseProtocol = BranchConversationUseCase(),
        getChatPreferencesUseCase: GetChatPreferencesUseCaseProtocol = GetChatPreferencesUseCase(),
        saveSelectedModelUseCase: SaveSelectedModelUseCaseProtocol = SaveSelectedModelUseCase(),
        setWebSearchEnabledUseCase: SetWebSearchEnabledUseCaseProtocol = SetWebSearchEnabledUseCase(),
        fetchMCPToolsUseCase: FetchMCPToolsUseCaseProtocol = FetchMCPToolsUseCase(),
        settingsManager: SettingsManagerProtocol = SettingsManager(),
        mcpAuthorizationCoordinator: MCPToolAuthorizationCoordinator? = nil,
        resolveAudioModelIdsUseCase: ResolveAudioModelIdsUseCaseProtocol = ResolveAudioModelIdsUseCase(),
        getUserProfileContextUseCase: GetUserProfileContextUseCaseProtocol? = nil,
        getMemoryContextUseCase: GetMemoryContextUseCaseProtocol? = nil,
        manageMemoryUseCase: ManageMemoryUseCaseProtocol? = nil,
        getConversationStartersUseCase: GetConversationStartersUseCaseProtocol = GetConversationStartersUseCase(),
        playAudioUseCase: any PlayAudioUseCaseProtocol = PlayAudioUseCase(),
        recordAudioUseCase: any RecordAudioUseCaseProtocol = RecordAudioUseCase(),
        triggerHapticFeedbackUseCase: TriggerHapticFeedbackUseCaseProtocol = TriggerHapticFeedbackUseCase(),
        streamingBackgroundUseCase: StreamingBackgroundUseCaseProtocol = StreamingBackgroundUseCase(),
        notifyStreamingCompletedUseCase: NotifyStreamingCompletedUseCaseProtocol = NotifyStreamingCompletedUseCase(),
        compactConversationUseCase: CompactConversationUseCaseProtocol? = nil,
        imageToolChatRepository: ChatRepositoryProtocol? = nil,
        imageToolGenerationUseCase: GenerateImageUseCaseProtocol? = nil
    ) {
        self.state = state
        self.pendingConversation = conversation
        self.initialFolderID = isPrivateChat ? nil : initialFolderID
        self.persistenceBase = conversation
        if case .loaded(let loaded) = state, let existing = loaded.conversation {
            self.persistenceBase = existing
        }
        self.isPrivateChat = isPrivateChat
        self.logUseCase = logUseCase
        self.manageAppReviewUseCase = isPrivateChat ? nil : manageAppReviewUseCase
        self.consumeChatInputUseCase = isPrivateChat ? nil : consumeChatInputUseCase
        self.skills = skills
        self.draftStore = draftStore
        self.fetchModelsUseCase = fetchModelsUseCase
        self.deviceModels = deviceModels
        self.prepareImageAttachmentUseCase = prepareImageAttachmentUseCase
        self.attachmentRepository = attachmentRepository
        self.streamMessageUseCase = streamMessageUseCase
        self.generateImageUseCase = generateImageUseCase
        self.imageToolChatRepository = imageToolChatRepository
        self.imageToolGenerationUseCase = imageToolGenerationUseCase
        self.agentStreamUseCase = agentStreamUseCase
        self.webSearchUseCase = webSearchUseCase
        self.saveConversationUseCase = saveConversationUseCase
        self.synthesizeSpeechUseCase = synthesizeSpeechUseCase
        self.transcribeAudioUseCase = transcribeAudioUseCase
        self.exportConversationUseCase = exportConversationUseCase
        self.branchConversationUseCase = branchConversationUseCase
        self.getChatPreferencesUseCase = getChatPreferencesUseCase
        self.saveSelectedModelUseCase = saveSelectedModelUseCase
        self.setWebSearchEnabledUseCase = setWebSearchEnabledUseCase
        self.fetchMCPToolsUseCase = fetchMCPToolsUseCase
        self.settingsManager = settingsManager
        self.mcpAuthorizationCoordinator = mcpAuthorizationCoordinator
            ?? MCPToolAuthorizationCoordinator(settingsManager: settingsManager)
        self.resolveAudioModelIdsUseCase = resolveAudioModelIdsUseCase
        self.getUserProfileContextUseCase = getUserProfileContextUseCase ?? (
            isPrivateChat ? nil : GetUserProfileContextUseCase()
        )
        self.getMemoryContextUseCase = isPrivateChat ? nil : (getMemoryContextUseCase ?? GetMemoryContextUseCase())
        self.manageMemoryUseCase = isPrivateChat ? nil : (manageMemoryUseCase ?? ManageMemoryUseCase())
        self.getConversationStartersUseCase = getConversationStartersUseCase
        self.playAudioUseCase = playAudioUseCase
        self.recordAudioUseCase = recordAudioUseCase
        self.triggerHapticFeedbackUseCase = triggerHapticFeedbackUseCase
        self.streamingBackgroundUseCase = streamingBackgroundUseCase
        self.notifyStreamingCompletedUseCase = notifyStreamingCompletedUseCase
        self.compactConversationUseCase = compactConversationUseCase
        startObservingChanges()
    }

    private func startObservingChanges() {
        observeSkills()
        observeAppDataReset()
        observeMCPToolSettingsChanges()
        observeBuiltInToolSettingsChanges()
        observeModelConfigurationChanges()
        observeDeviceModels()
    }

    isolated deinit {
        if let skillObserver { NotificationCenter.default.removeObserver(skillObserver) }
        skillPreparation?.cancel()
        skills.withdraw(skillRequester)
        speechTask?.cancel()
        if speechTask != nil { playAudioUseCase.stop() }
        draftSaveTask?.cancel()
        recordingStartTask?.cancel()
        transcriptionTask?.cancel()
        durationTrackingTask?.cancel()
        recordAudioUseCase.cancelRecording()
        attachmentPreparationTask?.cancel()
        streamingUpdateBuffer.flushTask?.cancel()
        backgroundPersistenceCheckpointTask?.cancel()
        if let backgroundPersistenceObserver {
            NotificationCenter.default.removeObserver(backgroundPersistenceObserver)
        }
        mcpSettingsObservationTask?.cancel()
        builtInToolSettingsObservationTask?.cancel()
        modelConfigurationObservationTask?.cancel()
        deviceObservationTask?.cancel()
        if let deviceResetObserver {
            NotificationCenter.default.removeObserver(deviceResetObserver)
        }
        loadTask?.cancel()
        mcpDiscoveryTask?.cancel()
    }
}

// MARK: - Input functions

extension ChatViewModel {
    func log(_ entry: LogEntry) {
        logUseCase.execute(entry)
    }

    func send(_ event: Event) {
        guard !isPreparingAppHandoff else { return }
        if case .viewDisappeared = event {
            resetSkillSelection()
            stopSpeaking()
            cancelRecording()
            cancelAttachmentPreparation()
            stopStreaming()
            flushDraft()
            setServerTools(nil)
            cancelMCPDiscovery()
            loadTask?.cancel()
            loadTask = nil
            return
        }
        sendActiveEvent(event)
    }

    func sendActiveEvent(_ event: Event) {
        switch event {
        case .viewDisappeared:
            return
        case .viewAppeared:
            loadInitialData(restoringCurrentConversation: true)
        case .conversationLoaded(let conversation):
            loadConversation(conversation)
        case .inputChanged(let text):
            updateInput(text)
        case .sendTapped:
            sendMessage()
        case .stopStreamingTapped:
            stopStreaming()
        case .imagesSelected(let images):
            prepareImages(images)
        case .itemsDropped(let inputs):
            prepareAttachments(inputs)
        case .imageReattached(let messageId, let attachmentId):
            reattachImage(messageId: messageId, attachmentId: attachmentId)
        default:
            sendRoutedEvent(event)
        }
    }

    func sendRoutedEvent(_ event: Event) {
        switch event {
        case .suggestionTapped(let prompt):
            handleSuggestionTapped(prompt)
        case .modelSelected, .systemPromptChanged, .attachmentAdded, .attachmentRemoved, .modelParametersChanged,
             .contextWindowChanged, .modelConfigurationChanged, .speakMessageTapped, .stopSpeakingTapped:
            handleConfigurationEvent(event)
        case .startRecordingTapped, .stopRecordingTapped, .cancelRecordingTapped:
            handleRecordingEvent(event)
        case .exportConversation, .exportDataConsumed, .regenerateLastResponse, .retryInterruptedResponse,
             .editMessage, .forkFromMessage, .branchedConversationConsumed, .toggleFavourite:
            handlePhase6Event(event)
        case .webSearchToggled:
            toggleWebSearch()
        case .serverToolsChanged(let consent):
            setServerTools(consent)
        case .mcpButtonTapped, .mcpToolsRefreshed, .mcpToolToggled, .mcpToolsToggled,
             .mcpToolPermissionChanged, .mcpToolsPermissionChanged,
             .mcpAuthorizationDecision, .mcpAuthorizationSubmitted, .mcpAuthorizationDismissed:
            handleMCPEvent(event)
        case .viewDisappeared, .viewAppeared, .conversationLoaded, .inputChanged, .sendTapped, .stopStreamingTapped,
             .imagesSelected, .itemsDropped, .imageReattached:
            return
        }
    }

    func resetAfterAppDataReset() {
        resetSkillSelection()
        draftSaveTask?.cancel()
        pendingDrafts.removeAll()
        editingText = nil
        cancelActiveStreaming(shouldPersist: false)
        persistenceResetGeneration += 1
        persistenceTask?.cancel()
        persistenceTask = nil
        queuedPersistenceConversation = nil
        persistenceBase = nil
        initialFolderID = nil
        pendingConversation = nil
        loadInitialData()
    }
}

// MARK: - Private

private extension ChatViewModel {
    func loadInitialData(restoringCurrentConversation: Bool = false) {
        if restoringCurrentConversation && resumeDeviceDraft() { return }
        stopSpeaking()
        flushDraft()
        if restoringCurrentConversation, case .loaded(let loadedState) = state {
            pendingConversation = loadedState.conversation
        }
        cancelRecording()
        cancelAttachmentPreparation()
        cancelActiveStreaming()
        cancelMCPDiscovery()
        loadTask?.cancel()
        state = .loading
        loadTask = Task { await fetchAndBuildInitialState() }
    }

    func fetchAndBuildInitialState() async {
        guard !Task.isCancelled else { return }
        Task { [deviceModels] in await deviceModels.refresh() }
        publishLocalCatalogIfReady()
        await Task.yield()
        guard !Task.isCancelled else { return }
        await fetchAndBuildServerCatalog()
    }

}

extension ChatViewModel {
    func publishLocalCatalogIfReady() {
        guard case .loading = state, loadTask != nil else { return }
        let saved = pendingConversation?.modelId ?? ""
        let preferred = saved.isEmpty ? getChatPreferencesUseCase.getSelectedModelId() ?? "" : saved
        let local = deviceModels.readyModels
        let awaitingSelection = saved.isEmpty && settingsManager.requiresModelSelection
        if !local.isEmpty || LLMModel.isDeviceID(preferred) || awaitingSelection {
            publishInitialState(models: local, localOnly: true)
        }
    }

    func fetchAndBuildServerCatalog() async {
        guard fetchModelsUseCase.isConfigured else {
            if case .loading = state { publishInitialState(models: deviceModels.readyModels, localOnly: true) }
            loadTask = nil
            return
        }
        let catalogScope = settingsManager.getMCPAuthorizationScope()
        observedMCPAuthorizationScope = catalogScope
        var resolvedModels: [LLMModel] = []
        var modelError: String?

        do {
            resolvedModels = try await fetchModelsUseCase.execute()
        } catch {
            modelError = error.localizedDescription
        }

        guard !Task.isCancelled else { return }
        guard catalogScope == settingsManager.getMCPAuthorizationScope() else {
            loadTask = Task { await fetchAndBuildServerCatalog() }
            return
        }
        finishServerCatalog(resolvedModels, scope: catalogScope, error: modelError)
    }

    func finishServerCatalog(_ models: [LLMModel], scope: String, error: String?) {
        if case .loaded(var current) = state {
            mergeServerCatalog(models, scope: scope, error: error, into: &current)
            state = .loaded(current)
        } else {
            publishInitialState(models: models + deviceModels.readyModels, error: error)
        }
        loadTask = nil
        refreshMCPTools()
        refreshSkills()
    }

    func handleConfigurationEvent(_ event: Event) {
        switch event {
        case .modelSelected(let model): selectModel(model)
        case .systemPromptChanged(let prompt): updateSystemPrompt(prompt)
        case .attachmentAdded(let data, let fileName, let type):
            addAttachment(data: data, fileName: fileName, type: type)
        case .attachmentRemoved(let id): removeAttachment(id)
        case .modelParametersChanged(let parameters): updateModelParameters(parameters)
        case .contextWindowChanged(let tokens): updateContextWindow(tokens)
        case .modelConfigurationChanged(let configuration): updateModelConfiguration(configuration)
        case .speakMessageTapped(let message): speakMessage(message)
        case .stopSpeakingTapped(let id): stopSpeaking(messageID: id)
        default: break
        }
    }

    func updateSystemPrompt(_ prompt: String) {
        guard case .loaded(var loadedState) = state else { return }
        loadedState.systemPrompt = prompt
        if loadedState.conversation != nil {
            loadedState.conversation?.systemPrompt = prompt
        }
        refreshContextUsage(in: &loadedState)
        state = .loaded(loadedState)
        scheduleConversationPersistence()
    }

    func observeAppDataReset() {
        Task { [weak self] in
            let notifications = NotificationCenter.default
                .notifications(named: .appDataDidReset)
            for await _ in notifications {
                guard let self else { return }
                await MainActor.run {
                    self.resetAfterAppDataReset()
                }
            }
        }
    }

}
