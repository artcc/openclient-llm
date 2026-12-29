//
//  PromptTemplatesViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 04/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class PromptTemplatesViewModelTests: XCTestCase {
    // MARK: - Properties

    var sut: PromptTemplatesViewModel!
    var mockLoadTemplates: MockLoadPromptTemplatesUseCase!
    var mockSaveTemplate: MockSavePromptTemplateUseCase!
    var mockDeleteTemplate: MockDeletePromptTemplateUseCase!
    var notificationCenter: NotificationCenter!

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        mockLoadTemplates = MockLoadPromptTemplatesUseCase()
        mockSaveTemplate = MockSavePromptTemplateUseCase()
        mockDeleteTemplate = MockDeletePromptTemplateUseCase()
        notificationCenter = NotificationCenter()
        sut = PromptTemplatesViewModel(
            loadTemplatesUseCase: mockLoadTemplates,
            saveTemplateUseCase: mockSaveTemplate,
            deleteTemplateUseCase: mockDeleteTemplate,
            notificationCenter: notificationCenter
        )
    }

    override func tearDown() async throws {
        sut = nil
        mockLoadTemplates = nil
        mockSaveTemplate = nil
        mockDeleteTemplate = nil
        notificationCenter = nil

        try await super.tearDown()
    }

    // MARK: - Tests — Init

    func test_init_defaultState_isLoading() {
        XCTAssertEqual(sut.state, .loading)
    }

    // MARK: - Tests — viewAppeared

    func test_send_viewAppeared_loadsBuiltInsAndCustomSeparately() async {
        // Given
        let builtIn = PromptTemplate(id: UUID(), title: "Coding", content: "You are...", isBuiltIn: true)
        let custom = PromptTemplate(id: UUID(), title: "My Template", content: "Custom prompt", isBuiltIn: false)
        mockLoadTemplates.result = .success([builtIn, custom])

        // When
        sut.send(.viewAppeared)
        await waitUntil { self.mockLoadTemplates.executeCallCount == 1 }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertEqual(loadedState.builtInTemplates, [builtIn])
        XCTAssertEqual(loadedState.customTemplates, [custom])
        XCTAssertNil(loadedState.errorMessage)
    }

    func test_send_viewAppeared_whenLoadFails_setsErrorMessage() async {
        // Given
        let loadError = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Load failed"])
        mockLoadTemplates.result = .failure(loadError)

        // When
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.errorMessage != nil
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertTrue(loadedState.builtInTemplates.isEmpty)
        XCTAssertTrue(loadedState.customTemplates.isEmpty)
        XCTAssertEqual(loadedState.errorMessage, "Load failed")
    }

    func test_send_viewAppeared_incrementsLoadCallCount() async {
        // Given
        mockLoadTemplates.result = .success([])

        // When
        sut.send(.viewAppeared)
        await waitUntil { self.mockLoadTemplates.executeCallCount == 1 }

        // Then
        XCTAssertEqual(mockLoadTemplates.executeCallCount, 1)
    }

    func test_notification_promptTemplatesChanged_reloadsTemplates() async {
        // Given
        mockLoadTemplates.result = .success([])

        // When
        notificationCenter.post(name: .promptTemplatesDidChangeExternally, object: nil)
        await waitUntil { self.mockLoadTemplates.executeCallCount == 1 }

        // Then
        XCTAssertEqual(mockLoadTemplates.executeCallCount, 1)
    }

    func test_deinit_activeCloudObservation_releasesViewModel() async {
        // Given
        mockLoadTemplates.result = .success([])
        weak let weakSUT = sut
        notificationCenter.post(name: .promptTemplatesDidChangeExternally, object: nil)
        await waitUntil {
            self.mockLoadTemplates.executeCallCount == 1
                && self.sut.state == .loaded(.init(builtInTemplates: [], customTemplates: []))
        }

        // When
        sut = nil

        // Then
        XCTAssertNil(weakSUT)
    }

    // MARK: - Tests — saveTapped (create)

    func test_send_saveTapped_newTemplate_savesAndReloads() async throws {
        // Given
        mockLoadTemplates.result = .success([])
        sut.send(.openEditor(nil))
        let editor = try XCTUnwrap(sut.editor)
        editor.title = "New"
        editor.content = "Content"

        // When
        sut.send(.saveTapped)
        await waitUntil { self.mockLoadTemplates.executeCallCount == 1 }

        // Then
        XCTAssertNil(sut.editor)
        XCTAssertEqual(mockSaveTemplate.savedTemplates.count, 1)
        XCTAssertEqual(mockSaveTemplate.savedTemplates.first?.title, "New")
        XCTAssertFalse(mockSaveTemplate.savedTemplates.first?.isBuiltIn ?? true)
    }

    func test_send_saveTapped_whileSaving_ignoresDuplicateSaveAndCancellation() async throws {
        // Given
        mockLoadTemplates.result = .success([])
        sut.send(.openEditor(nil))
        let editor = try XCTUnwrap(sut.editor)
        editor.title = "Title"
        editor.content = "Body"

        // When
        sut.send(.saveTapped)
        sut.send(.saveTapped)
        sut.send(.cancelEditing)

        // Then
        XCTAssertTrue(sut.editor === editor)
        XCTAssertTrue(editor.isSaving)
        XCTAssertFalse(editor.canSave)
        await waitUntil { self.mockLoadTemplates.executeCallCount == 1 }
        XCTAssertEqual(mockSaveTemplate.savedTemplates.count, 1)
    }

    func test_send_saveTapped_cloudWriteFails_keepsLocalTemplateVisibleAfterClosingEditor() async throws {
        // Given
        sut.send(.openEditor(nil))
        let editor = try XCTUnwrap(sut.editor)
        editor.title = "Local"
        editor.content = "Draft"
        let saved = PromptTemplate(id: editor.templateID, title: editor.title, content: editor.content)
        mockSaveTemplate.error = PromptTemplateSyncFailure(
            saved: saved, underlyingError: CloudSyncError.containerUnavailable
        )

        // When
        sut.send(.saveTapped)
        await waitUntil { !editor.isSaving }

        // Then
        XCTAssertNotNil(editor.errorMessage)
        XCTAssertNotEqual(editor.errorMessage, String(localized: "The draft could not be saved."))
        sut.send(.cancelEditing)
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Missing local template") }
        XCTAssertEqual(loaded.customTemplates, [saved])
    }

    func test_send_saveTapped_failureThenRetry_keepsDraftAndReusesTemplateID() async throws {
        // Given
        let save = FailFirstSaveUseCase()
        sut = PromptTemplatesViewModel(
            loadTemplatesUseCase: mockLoadTemplates,
            saveTemplateUseCase: save,
            deleteTemplateUseCase: mockDeleteTemplate,
            notificationCenter: notificationCenter
        )
        sut.send(.openEditor(nil))
        let editor = try XCTUnwrap(sut.editor)
        editor.title = "New"
        editor.content = "Draft"

        // When
        sut.send(.saveTapped)
        await waitUntil { !editor.isSaving }

        // Then
        XCTAssertTrue(sut.editor === editor)
        XCTAssertEqual(editor.title, "New")
        XCTAssertEqual(editor.content, "Draft")
        XCTAssertEqual(editor.errorMessage, String(localized: "The draft could not be saved."))
        XCTAssertTrue(editor.canSave)
        XCTAssertEqual(mockLoadTemplates.executeCallCount, 0)
        let first = try XCTUnwrap(save.attempts.first)

        editor.content = "Revised"
        sut.send(.saveTapped)
        XCTAssertNil(editor.errorMessage)
        await waitUntil { self.sut.editor == nil }
        XCTAssertEqual(save.attempts.count, 2)
        XCTAssertEqual(save.attempts.last?.id, first.id)
        XCTAssertEqual(save.attempts.last?.createdAt, first.createdAt)
        XCTAssertEqual(save.attempts.last?.content, "Revised")
    }

    // MARK: - Tests — saveTapped (edit)

    func test_send_saveTapped_editingTemplate_preservesIdAndCreatedAt() async throws {
        // Given
        let existing = PromptTemplate(id: UUID(), title: "Old", content: "Old content", isBuiltIn: false)
        mockLoadTemplates.result = .success([])
        sut.send(.openEditor(existing))
        let editor = try XCTUnwrap(sut.editor)
        editor.title = "Updated"
        editor.content = "Updated content"

        // When
        sut.send(.saveTapped)
        await waitUntil { self.mockSaveTemplate.savedTemplates.count == 1 }

        // Then
        XCTAssertEqual(mockSaveTemplate.savedTemplates.first?.id, existing.id)
        XCTAssertEqual(mockSaveTemplate.savedTemplates.first?.createdAt, existing.createdAt)
        XCTAssertGreaterThan(mockSaveTemplate.savedTemplates.first?.updatedAt ?? .distantPast, existing.updatedAt)
        XCTAssertEqual(mockSaveTemplate.savedTemplates.first?.title, "Updated")
    }

    // MARK: - Tests — deleteTapped

    func test_send_deleteTapped_customTemplate_deletesAndReloads() async {
        // Given
        let template = PromptTemplate(id: UUID(), title: "Custom", content: "Body", isBuiltIn: false)
        mockLoadTemplates.result = .success([])

        // When
        sut.send(.deleteTapped(template))
        await waitUntil {
            self.mockDeleteTemplate.deletedIds == [template.id]
                && self.mockLoadTemplates.executeCallCount == 1
        }

        // Then
        XCTAssertEqual(mockDeleteTemplate.deletedIds, [template.id])
        XCTAssertEqual(mockLoadTemplates.executeCallCount, 1)
    }

    func test_send_deleteTapped_reloadFails_keepsOnlySurvivingTemplates() async {
        // Given
        let removed = PromptTemplate(title: "Removed", content: "Old")
        let survivor = PromptTemplate(title: "Survivor", content: "Current")
        mockLoadTemplates.result = .success([removed, survivor])
        sut.send(.viewAppeared)
        await waitUntil {
            guard case .loaded(let loaded) = self.sut.state else { return false }
            return loaded.customTemplates.count == 2
        }

        // When
        mockLoadTemplates.result = .failure(CloudSyncError.containerUnavailable)
        sut.send(.deleteTapped(removed))
        await waitUntil {
            guard case .loaded(let loaded) = self.sut.state else { return false }
            return loaded.errorMessage != nil
        }

        // Then
        guard case .loaded(let loaded) = sut.state else { return XCTFail("Missing library") }
        XCTAssertEqual(loaded.customTemplates, [survivor])
    }

    func test_send_deleteTapped_builtInTemplate_doesNotDelete() {
        // Given
        let builtIn = PromptTemplate(id: UUID(), title: "Built-in", content: "Body", isBuiltIn: true)
        mockLoadTemplates.result = .success([])

        // When
        sut.send(.deleteTapped(builtIn))

        // Then
        XCTAssertTrue(mockDeleteTemplate.deletedIds.isEmpty)
    }

    func test_send_deleteTapped_whenDeleteFails_setsErrorMessage() async {
        // Given
        let template = PromptTemplate(id: UUID(), title: "Custom", content: "Body", isBuiltIn: false)
        mockLoadTemplates.result = .success([])
        sut.send(.viewAppeared)
        let deleteError = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Delete failed"])
        mockDeleteTemplate.error = deleteError

        // When
        sut.send(.deleteTapped(template))
        await waitUntil {
            guard case .loaded(let state) = self.sut.state else { return false }
            return state.errorMessage == "Delete failed"
        }

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            return XCTFail("Expected loaded state")
        }
        XCTAssertEqual(loadedState.errorMessage, "Delete failed")
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<100 {
            if condition() { return }
            await Task.yield()
        }
        XCTFail("Condition was not satisfied")
    }
}

@MainActor
private final class FailFirstSaveUseCase: SavePromptTemplateUseCaseProtocol {
    private(set) var attempts: [PromptTemplate] = []

    func execute(_ template: PromptTemplate) async throws {
        attempts.append(template)
        if attempts.count == 1 { throw CloudSyncError.cloudContentChanged }
    }
}
