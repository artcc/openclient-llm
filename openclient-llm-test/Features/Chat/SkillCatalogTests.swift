//
//  SkillCatalogTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class SkillCatalogTests: XCTestCase {
    let skill = SkillInfo(id: "private-id", name: "example", version: "1", visibility: "private")
    private let document = "---\nname: example\ndescription: Read examples\n---\nPrivate instructions"
    private let keychain = MockKeychainManager()
    let stream = MockStreamMessageUseCase()
    private let agent = MockAgentStreamUseCase()
    let save = MockSaveConversationUseCase()
    let compact = MockCompactConversationUseCase()
    var settings: SettingsManager!
    var catalog: SkillCatalog!
    private var hub: Hub!

    override func setUp() async throws {
        try await super.setUp()
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        keychain.serverBaseURL = "https://gateway.invalid/prefix"
        keychain.mcpAuthorizationScope = "test-scope"
        settings = SettingsManager(defaults: defaults, keychainManager: keychain)
        hub = Hub(skill: skill, document: document)
        catalog = SkillCatalog(useCase: ManageSkillsUseCase(settings: settings, repository: hub))
        await refresh()
        stream.chunks = [.token("Answer")]
        agent.events = [.token("Answer"), .completed]
    }

    func test_refresh_failureThenRecovery_retainsOnlyPreviouslyGrantedRevisions() async {
        XCTAssertTrue(catalog.enabled.isEmpty)
        catalog.setEnabled(true, for: catalog.items)
        XCTAssertEqual(catalog.enabled, [skill])
        await hub.update(entries: nil)
        await refresh()
        XCTAssertTrue(catalog.items.isEmpty)
        XCTAssertFalse(settings.skillPreferences.isEmpty)
        await hub.update(entries: [skill])
        await refresh()
        XCTAssertEqual(catalog.enabled, [skill])
        await hub.update(entries: [SkillInfo(id: skill.id, name: skill.name, version: "2")])
        await refresh()
        XCTAssertTrue(catalog.enabled.isEmpty)
        XCTAssertTrue(settings.skillPreferences.isEmpty)
        let downloads = await hub.downloads
        XCTAssertEqual(downloads, 0)
    }

    func test_refresh_successfulRemovalAndReset_clearAccessAndPreferences() async throws {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat()
        chat.selectSkill(skill)
        await hub.update(entries: [])
        await refresh()
        XCTAssertNil(chat.selectedSkill)
        XCTAssertTrue(settings.skillPreferences.isEmpty)
        await hub.update(entries: [skill])
        await refresh()
        catalog.setEnabled(true, for: [skill])
        settings.deleteAll()
        XCTAssertTrue(catalog.items.isEmpty)
        XCTAssertTrue(settings.skillPreferences.isEmpty)
    }

    func test_activate_afterPreviewOrRelaunch_detectsUnversionedChanges() async throws {
        let preview = try await catalog.preview(skill)
        XCTAssertEqual(preview, document)
        catalog.setEnabled(true, for: [skill])
        let stored = String(describing: settings.skillPreferences)
        XCTAssertFalse(stored.contains(skill.name))
        XCTAssertFalse(stored.contains(skill.id))
        XCTAssertFalse(stored.contains("Private instructions"))
        await hub.replaceDocument(document + " changed")
        catalog = SkillCatalog(useCase: ManageSkillsUseCase(settings: settings, repository: hub))
        await refresh()
        let run = try XCTUnwrap(catalog.makeRun(chatID: UUID(), authorized: { true }))
        do {
            try await run.select(skill)
            XCTFail("Accepted changed content")
        } catch SkillHubError.invalidResponse {}
        XCTAssertFalse(catalog.isEnabled(skill))
        XCTAssertFalse(run.isCurrent())
    }

    func test_read_acrossRuns_ignoresPackagingButRejectsChangedResource() async throws {
        catalog.setEnabled(true, for: [skill])
        for index in 0...2 {
            await hub.configureResource(index == 2 ? "Changed" : "Original", reversed: index > 0)
            let run = try XCTUnwrap(catalog.makeRun(chatID: UUID(), authorized: { true }))
            try await run.select(skill)
            do {
                let text = try await run.read(skill: skill.name, path: "note.md")
                XCTAssertEqual(text, "Original")
                XCTAssertLessThan(index, 2)
            } catch SkillHubError.invalidResponse {
                XCTAssertEqual(index, 2)
            }
        }
        XCTAssertFalse(catalog.isEnabled(skill))
    }

    func test_preview_accessDenied_revokesAnAlreadyActivePackage() async throws {
        catalog.setEnabled(true, for: [skill])
        let run = try XCTUnwrap(catalog.makeRun(chatID: UUID(), authorized: { true }))
        try await run.select(skill)
        await hub.update(entries: [])
        do {
            _ = try await catalog.preview(skill)
            XCTFail("Expected denial")
        } catch SkillHubError.accessDenied {}
        XCTAssertFalse(run.isCurrent())
        XCTAssertTrue(settings.skillPreferences.isEmpty)
    }

    func test_resources_consentRevokedAfterDetail_skipsArchive() async throws {
        var checks = 0
        do {
            _ = try await catalog.resources(skill) {
                checks += 1
                return checks == 1
            }
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        let downloads = await hub.downloads
        XCTAssertEqual(downloads, 0)
    }

    func test_send_replacedDuringDownload_revokesGrantAndPreservesDraft() async throws {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat()
        chat.selectSkill(skill)
        await hub.replaceDuringDownload()
        await send(chat)
        XCTAssertEqual(chat.composerText, "Review")
        XCTAssertNil(chat.selectedSkill)
        XCTAssertFalse(catalog.isEnabled(skill))
        XCTAssertTrue(stream.receivedMessages.isEmpty)
    }

    func test_setEnabled_unrelatedRevocation_doesNotCancelActiveSkill() async throws {
        let other = SkillInfo(id: "other", name: "other")
        await hub.update(entries: [skill, other])
        await refresh()
        catalog.setEnabled(true, for: catalog.items)
        let run = try XCTUnwrap(catalog.makeRun(chatID: UUID(), authorized: { true }))
        try await run.select(skill)
        catalog.setEnabled(false, for: [other])
        XCTAssertTrue(run.isCurrent())
        XCTAssertFalse(run.allows(other.name))
        catalog.setEnabled(true, for: [other])
        XCTAssertFalse(run.allows(other.name))
        catalog.setEnabled(false, for: [skill])
        XCTAssertFalse(run.isCurrent())
    }

    func test_send_withoutFunctionCalling_deliversOnceAndKeepsHistoryLiteral() async throws {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat()
        chat.editComposerText("/exa  Review this")
        chat.selectSkill(skill, replacingPrefix: "/exa")
        XCTAssertEqual(chat.composerText, "  Review this")
        await send(chat)
        XCTAssertNil(chat.selectedSkill)
        let request = try XCTUnwrap(stream.receivedMessages.first)
        XCTAssertTrue(request.last?.content.contains("Private instructions") == true)
        XCTAssertEqual(request.last?.role, .user)
        XCTAssertFalse(request.contains { $0.role == .system && $0.content.contains("Private instructions") })
        let saved = try XCTUnwrap(save.savedConversations.last)
        XCTAssertEqual(saved.messages.first?.content, "Review this")
        let serialized = try XCTUnwrap(String(data: JSONEncoder().encode(saved), encoding: .utf8))
        XCTAssertFalse(serialized.contains("Private instructions"))
        chat.send(.regenerateLastResponse)
        await chat.streamTask?.value
        XCTAssertEqual(stream.receivedMessages.last?.last?.content, "Review this")
        chat.send(.inputChanged("/example"))
        await send(chat)
        XCTAssertEqual(stream.receivedMessages.last?.last?.content, "/example")
        XCTAssertEqual(agent.executeCallCount, 0)
        let downloads = await hub.downloads
        XCTAssertEqual(downloads, 1)
    }

    func test_send_privateAgent_exposesManualResourcesOnlyForSelectedTurn() async throws {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat(model: LLMModel(id: "model", capabilities: [.functionCalling]), isPrivate: true)
        chat.selectSkill(skill)
        await send(chat)
        XCTAssertTrue(agent.receivedToolNames.contains("read_skill_resource"))
        XCTAssertTrue(agent.receivedToolNames.contains("search_skills"))
        XCTAssertFalse(agent.receivedToolNames.contains("save_memory"))
        XCTAssertTrue(agent.receivedMessages.first?.last?.content.contains("note.md") == true)
        chat.send(.inputChanged("Again"))
        await send(chat)
        XCTAssertFalse(agent.receivedToolNames.contains("read_skill_resource"))
        XCTAssertFalse(agent.receivedMessages.last?.contains { $0.content.contains("Private instructions") } == true)
        XCTAssertTrue(save.savedConversations.isEmpty)
    }

    func test_send_contextTooSmall_keepsSelectionDraftAndAttachments() async throws {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat(model: LLMModel(id: "tiny", maxInputTokens: 50))
        guard case .loaded(var current) = chat.state else { return XCTFail("Missing chat") }
        current.pendingAttachments = [.init(
            type: .image, fileName: "photo.jpg", mimeType: "image/jpeg", fileRelativePath: "photo.jpg"
        )]
        chat.state = .loaded(current)
        chat.selectSkill(skill)
        await send(chat)
        guard case .loaded(let after) = chat.state else { return XCTFail("Missing chat") }
        XCTAssertEqual(after.pendingAttachments, current.pendingAttachments)
        XCTAssertEqual(after.inputText, current.inputText)
        XCTAssertEqual(after.messages, current.messages)
        XCTAssertNotNil(after.errorMessage)
        XCTAssertEqual(chat.selectedSkill, skill)
        XCTAssertTrue(stream.receivedMessages.isEmpty)
    }

    func test_send_compaction_reservesSpaceWithoutSharingInstructions() async throws {
        let chat = try makeOverflowingChat()
        await send(chat)
        XCTAssertEqual(compact.callCount, 1)
        XCTAssertEqual(save.savedConversations.first?.contextSummary, "Earlier")
        XCTAssertEqual(save.savedConversations.first?.messages.count, 1)
        XCTAssertFalse(compact.receivedMessages.flatMap { $0 }.contains { $0.content.contains("Private instructions") })
        XCTAssertFalse(compact.receivedConfigurations.contains { $0.systemPrompt.contains("Private instructions") })
        XCTAssertTrue(stream.receivedMessages.first?.last?.content.contains("Private instructions") == true)
    }

    func test_send_disableInOtherWindowOrCancel_doesNotConsumeDraft() async throws {
        catalog.setEnabled(true, for: [skill])
        let first = try makeChat()
        let second = try makeChat()
        first.selectSkill(skill)
        second.selectSkill(skill)
        first.send(.sendTapped)
        let preparation = first.skillPreparation
        second.skills.setEnabled(false, for: [skill])
        XCTAssertNil(first.selectedSkill)
        XCTAssertNil(second.selectedSkill)
        await preparation?.value
        XCTAssertNil(first.selectedSkill)
        XCTAssertNil(second.selectedSkill)
        XCTAssertEqual(first.composerText, "Review")
        XCTAssertTrue(stream.receivedMessages.isEmpty)
        XCTAssertFalse(first.isPreparingSkill)
    }

    func test_selectSkill_deviceWithoutConsentOrImageModel_neverUsesCachedSkills() throws {
        catalog.setEnabled(true, for: [skill])
        for model in [LLMModel.appleDeviceModel(contextSize: 4_096), LLMModel(id: "image", mode: .imageGeneration)] {
            let chat = try makeChat(model: model)
            chat.refreshSkills()
            chat.selectSkill(skill)
            XCTAssertFalse(chat.canUseSkills)
            XCTAssertNil(chat.selectedSkill)
            XCTAssertFalse(chat.isPreparingSkill)
            XCTAssertNil(catalog.discovery)
            guard case .loaded(let state) = chat.state else { return XCTFail("Missing chat") }
            XCTAssertFalse(chat.agentToolDefinitions(for: state).contains { $0.function.name == "search_skills" })
        }
    }
}

extension SkillCatalogTests {
    func test_resources_replacementDuringDiscoveryFailure_doesNotRestoreRevokedPreference() async throws {
        catalog.setEnabled(true, for: [skill])
        let gate = TestAsyncGate()
        let started = expectation(description: "Detail requested")
        await hub.replaceDetail(after: gate, started: started)
        let request = Task { try await catalog.resources(skill) }
        await fulfillment(of: [started], timeout: 2)

        await hub.update(entries: nil)
        await refresh()
        XCTAssertFalse(settings.skillPreferences.isEmpty)
        await gate.open()
        let result = await request.result
        XCTAssertThrowsError(try result.get()) { XCTAssertEqual($0 as? SkillHubError, .unavailable) }
        await hub.update(entries: [skill])
        await refresh()

        XCTAssertEqual(catalog.items, [skill])
        XCTAssertFalse(catalog.isEnabled(skill))
        XCTAssertTrue(settings.skillPreferences.isEmpty)
    }

    func test_resources_replacementReportedAfterRefresh_revokesOriginalGrantOnly() async throws {
        for reenabled in [false, true] {
            await refresh()
            catalog.setEnabled(true, for: [skill])
            let gate = TestAsyncGate()
            let started = expectation(description: "Detail requested")
            await hub.replaceDetail(after: gate, started: started)
            let request = Task { try await catalog.resources(skill) }
            await fulfillment(of: [started], timeout: 2)
            await refresh()
            if reenabled {
                catalog.setEnabled(false, for: [skill])
                catalog.setEnabled(true, for: [skill])
            }
            await gate.open()
            let result = await request.result
            XCTAssertThrowsError(try result.get()) { XCTAssertEqual($0 as? SkillHubError, .unavailable) }
            XCTAssertEqual(catalog.isEnabled(skill), reenabled)
        }
    }

    func test_preview_lateDenialAfterRefresh_invalidatesUnchangedGrant() async throws {
        catalog.setEnabled(true, for: [skill])
        let gate = TestAsyncGate()
        let started = expectation(description: "Preview requested")
        await hub.denyPreview(after: gate, started: started)
        let request = Task { try await catalog.preview(skill) }
        await fulfillment(of: [started], timeout: 2)
        await refresh()
        XCTAssertTrue(catalog.isEnabled(skill))
        await gate.open()
        let result = await request.result
        XCTAssertThrowsError(try result.get()) { XCTAssertEqual($0 as? SkillHubError, .accessDenied) }
        XCTAssertFalse(catalog.isEnabled(skill))
    }

    func test_loadIfNeeded_settingsJoinsChatRefresh_keepsDiscoveryAliveAfterClose() async {
        let requester = UUID()
        catalog.refresh(requester: requester)
        catalog.loadIfNeeded()
        catalog.withdraw(requester)
        XCTAssertTrue(catalog.isLoading)
        await catalog.discovery?.value
        XCTAssertFalse(catalog.isLoading)
        XCTAssertTrue(catalog.items.contains(skill))
    }

    func test_refresh_changedAuthorizationScope_rejectsPreviousSelection() async throws {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat()
        chat.selectSkill(skill)
        keychain.mcpAuthorizationScope = "replacement"
        await refresh()
        XCTAssertNil(chat.selectedSkill)
        XCTAssertTrue(catalog.enabled.isEmpty)
        XCTAssertEqual(catalog.scope, "replacement")
    }

    func test_refresh_serverConfiguredAfterFailure_clearsSetupErrorWithoutReopeningCatalog() {
        settings.setServerBaseURL("")
        catalog.refresh()
        XCTAssertNotNil(catalog.errorMessage)

        settings.setServerBaseURL("https://gateway.invalid/prefix")

        XCTAssertNil(catalog.errorMessage)
        XCTAssertNil(catalog.discovery)
    }

    func test_send_suggestionDuringPreparation_preservesOriginalMessage() async throws {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat()
        chat.selectSkill(skill)
        chat.send(.sendTapped)
        XCTAssertTrue(chat.isPreparingSkill)

        chat.send(.suggestionTapped("Replace my draft"))
        XCTAssertEqual(chat.composerText, "Review")
        await chat.skillPreparation?.value
        await chat.streamTask?.value

        XCTAssertEqual(stream.receivedMessages.count, 1)
        XCTAssertEqual(save.savedConversations.last?.messages.first?.content, "Review")
    }

    func test_reconcilePersistedModel_deviceSwitch_discardsPendingSkill() throws {
        let chat = try makeChat()
        catalog.setEnabled(true, for: [skill])
        chat.selectSkill(skill)
        guard case .loaded(var current) = chat.state else { return XCTFail("Missing chat") }
        current.conversation = Conversation(modelId: LLMModel.appleDeviceID)
        chat.reconcilePersistedModel(in: &current)
        XCTAssertNil(chat.selectedSkill)
    }

    private func refresh() async {
        catalog.refresh()
        await catalog.discovery?.value
    }

    func makeOverflowingChat() throws -> ChatViewModel {
        catalog.setEnabled(true, for: [skill])
        let chat = try makeChat(model: LLMModel(id: "model", maxInputTokens: 500))
        guard case .loaded(var current) = chat.state else { throw SkillHubError.unavailable }
        let prior = ChatMessage(role: .user, content: String(repeating: "a", count: 1_200))
        current.messages = [prior]
        current.conversation = Conversation(modelId: "model", messages: [prior])
        chat.state = .loaded(current)
        compact.result = CompactedConversation(summary: "Earlier", cursorMessageId: prior.id)
        chat.selectSkill(skill)
        return chat
    }

    func send(_ chat: ChatViewModel) async {
        chat.send(.sendTapped)
        await chat.skillPreparation?.value
        await chat.streamTask?.value
    }

    func makeChat(model: LLMModel = LLMModel(id: "model"), isPrivate: Bool = false) throws -> ChatViewModel {
        ChatViewModel(
            isPrivateChat: isPrivate, skills: catalog, manageChatDraftsUseCase: try makeDraftsUseCase(),
            state: .loaded(.init(inputText: "Review", selectedModel: model, modelCatalogScope: catalog.scope)),
            streamMessageUseCase: stream, agentStreamUseCase: agent, saveConversationUseCase: save,
            fetchMCPToolsUseCase: MockFetchMCPToolsUseCase(),
            preferences: .make(settings: settings),
            getUserProfileContextUseCase: MockGetUserProfileContextUseCase(),
            getMemoryContextUseCase: MockGetMemoryContextUseCase(),
            streamingBackgroundUseCase: MockStreamingBackgroundUseCase(),
            notifyStreamingCompletedUseCase: MockNotifyStreamingCompletedUseCase(),
            compactConversationUseCase: compact
        )
    }
}

private actor Hub: SkillsRepositoryProtocol {
    private var entries: [SkillInfo]?
    private var document: String
    private var resource = "Original"
    private var reversed = false
    private var replaceOnDownload = false
    private var previewDenial: (TestAsyncGate, XCTestExpectation)?
    private var detailReplacement: (TestAsyncGate, XCTestExpectation)?
    private(set) var downloads = 0

    init(skill: SkillInfo, document: String) {
        entries = [skill, SkillInfo(id: "external", name: "external", isPortable: false)]
        self.document = document
    }

    func update(entries: [SkillInfo]?) { self.entries = entries }
    func replaceDocument(_ text: String) { document = text }
    func replaceDuringDownload() { replaceOnDownload = true }
    func replaceDetail(after gate: TestAsyncGate, started: XCTestExpectation) { detailReplacement = (gate, started) }
    func denyPreview(after gate: TestAsyncGate, started: XCTestExpectation) { previewDenial = (gate, started) }
    func configureResource(_ text: String, reversed: Bool) {
        resource = text
        self.reversed = reversed
    }

    func catalog() throws -> [SkillInfo] {
        guard let entries else { throw URLError(.timedOut) }
        return entries
    }

    func detail(name: String) async throws -> SkillInfo {
        if let (gate, started) = detailReplacement {
            detailReplacement = nil
            started.fulfill()
            await gate.wait()
            return SkillInfo(id: "replacement", name: name)
        }
        guard let entry = entries?.first(where: { $0.name == name }) else { throw SkillHubError.accessDenied }
        return entry
    }

    func preview(name: String) async throws -> String {
        if let (gate, started) = previewDenial {
            started.fulfill()
            await gate.wait()
            throw SkillHubError.accessDenied
        }
        _ = try await detail(name: name)
        return document
    }

    func archive(name: String) -> Data {
        downloads += 1
        if replaceOnDownload { entries = [SkillInfo(id: "new", name: name)] }
        let files = [SkillZIPFixture.File("SKILL.md", document), SkillZIPFixture.File("note.md", resource)]
        return SkillZIPFixture.makeZIP(reversed ? Array(files.reversed()) : files)
    }
}
