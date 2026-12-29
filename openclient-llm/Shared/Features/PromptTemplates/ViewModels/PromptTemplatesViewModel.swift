//
//  PromptTemplatesViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 04/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class PromptTemplatesViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case openEditor(PromptTemplate?)
        case cancelEditing
        case saveTapped
        case deleteTapped(PromptTemplate)
    }

    enum State: Equatable {
        case loading
        case loaded(LoadedState)
    }

    struct LoadedState: Equatable {
        var builtInTemplates: [PromptTemplate]
        var customTemplates: [PromptTemplate]
        var errorMessage: String?
    }

    @Observable
    final class Editor: Identifiable {
        let isNew: Bool
        let templateID: UUID
        var title: String
        var content: String
        fileprivate var createdAt: Date?
        fileprivate(set) var isSaving = false
        fileprivate(set) var errorMessage: String?

        var canSave: Bool {
            !isSaving && !title.trimmingCharacters(in: .whitespaces).isEmpty
                && !content.trimmingCharacters(in: .whitespaces).isEmpty
        }

        init(original: PromptTemplate?) {
            isNew = original == nil
            templateID = original?.id ?? UUID()
            title = original?.title ?? ""
            content = original?.content ?? ""
            createdAt = original?.createdAt
        }
    }

    private(set) var state: State
    private(set) var editor: Editor?

    private let loadTemplatesUseCase: LoadPromptTemplatesUseCaseProtocol
    private let saveTemplateUseCase: SavePromptTemplateUseCaseProtocol
    private let deleteTemplateUseCase: DeletePromptTemplateUseCaseProtocol
    private let notificationCenter: NotificationCenter
    private var cloudSyncTask: Task<Void, Never>?
    private var loadGeneration = 0

    // MARK: - Init

    init(
        state: State = .loading,
        loadTemplatesUseCase: LoadPromptTemplatesUseCaseProtocol = LoadPromptTemplatesUseCase(),
        saveTemplateUseCase: SavePromptTemplateUseCaseProtocol = SavePromptTemplateUseCase(),
        deleteTemplateUseCase: DeletePromptTemplateUseCaseProtocol = DeletePromptTemplateUseCase(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.state = state
        self.loadTemplatesUseCase = loadTemplatesUseCase
        self.saveTemplateUseCase = saveTemplateUseCase
        self.deleteTemplateUseCase = deleteTemplateUseCase
        self.notificationCenter = notificationCenter
        startObservingCloudChanges()
    }

    isolated deinit {
        cloudSyncTask?.cancel()
    }

    // MARK: - Input functions

    func send(_ event: Event) {
        switch event {
        case .viewAppeared:
            loadTemplates()
        case .openEditor(let original):
            guard editor == nil, original?.isBuiltIn != true else { return }
            editor = Editor(original: original)
        case .cancelEditing:
            guard editor?.isSaving != true else { return }
            editor = nil
        case .saveTapped:
            saveTemplate()
        case .deleteTapped(let template):
            deleteTemplate(template)
        }
    }
}

// MARK: - Private

private extension PromptTemplatesViewModel {
    func loadTemplates(afterLocalChange: Bool = false) {
        loadGeneration += 1
        let generation = loadGeneration
        Task {
            do {
                let all = try await loadTemplatesUseCase.execute()
                guard generation == loadGeneration else { return }
                let builtIns = all.filter(\.isBuiltIn).sorted { $0.title < $1.title }
                let custom = all.filter { !$0.isBuiltIn }.sorted { $0.title < $1.title }
                state = .loaded(.init(builtInTemplates: builtIns, customTemplates: custom))
            } catch {
                guard generation == loadGeneration else { return }
                var existing = LoadedState(builtInTemplates: [], customTemplates: [])
                if afterLocalChange, case .loaded(let loaded) = state { existing = loaded }
                existing.errorMessage = error.localizedDescription
                state = .loaded(existing)
            }
        }
    }

    func startObservingCloudChanges() {
        let notifications = notificationCenter.notifications(named: .promptTemplatesDidChangeExternally)
        cloudSyncTask = Task { [weak self] in
            for await _ in notifications {
                guard let self, !Task.isCancelled else { return }
                self.loadTemplates()
            }
        }
    }

    func saveTemplate() {
        guard let editor, editor.canSave else { return }
        let now = Date()
        let template = PromptTemplate(
            id: editor.templateID,
            title: editor.title,
            content: editor.content,
            createdAt: editor.createdAt ?? now,
            updatedAt: now
        )
        editor.createdAt = template.createdAt
        editor.isSaving = true
        editor.errorMessage = nil
        Task {
            defer { editor.isSaving = false }
            do {
                try await saveTemplateUseCase.execute(template)
                self.editor = nil
                showLocalTemplate(template)
                loadTemplates(afterLocalChange: true)
            } catch let failure as PromptTemplateSyncFailure {
                showLocalTemplate(failure.saved)
                editor.errorMessage = String(
                    format: String(localized: "Synchronization failed for: %@. Local data was retained."),
                    String(localized: "Prompt Library")
                )
            } catch {
                editor.errorMessage = String(localized: "The draft could not be saved.")
            }
        }
    }

    func showLocalTemplate(_ saved: PromptTemplate) {
        loadGeneration += 1
        var current = LoadedState(builtInTemplates: [], customTemplates: [])
        if case .loaded(let loaded) = state { current = loaded }
        current.customTemplates.removeAll { $0.id == saved.id }
        current.customTemplates.append(saved)
        current.customTemplates.sort { $0.title < $1.title }
        state = .loaded(current)
    }

    func deleteTemplate(_ template: PromptTemplate) {
        guard !template.isBuiltIn else { return }
        Task {
            do {
                try await deleteTemplateUseCase.execute(template.id)
                if case .loaded(var current) = state {
                    current.customTemplates.removeAll { $0.id == template.id }
                    state = .loaded(current)
                }
                loadTemplates(afterLocalChange: true)
            } catch {
                if case .loaded(var loadedState) = state {
                    loadedState.errorMessage = error.localizedDescription
                    state = .loaded(loadedState)
                }
            }
        }
    }
}
