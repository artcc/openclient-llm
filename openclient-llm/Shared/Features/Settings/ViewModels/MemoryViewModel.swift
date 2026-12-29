//
//  MemoryViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 16/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class MemoryViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case openEditor(MemoryItem?)
        case cancelEditing
        case saveItem
        case toggleItem(id: UUID)
        case deleteItem(id: UUID)
        case retrySynchronization
    }

    enum State: Equatable {
        case loading
        case loaded(LoadedState)
    }

    struct LoadedState: Equatable {
        var items: [MemoryItem] = []
        var synchronizationError: String?
        var mutationError: String?
        var isSynchronizing: Bool = false

        mutating func reportSynchronizationFailure() {
            synchronizationError = String(localized: "Memory could not be synchronized. Your local items are retained.")
        }
    }

    @Observable
    final class Editor: Identifiable {
        let original: MemoryItem?
        let itemID: UUID
        var content: String
        fileprivate(set) var isSaving = false
        fileprivate(set) var errorMessage: String?
        private(set) var hasConflict = false

        var canSave: Bool {
            !isSaving && !hasConflict && !content.trimmingCharacters(in: .whitespaces).isEmpty
        }

        init(original: MemoryItem?) {
            self.original = original
            itemID = original?.id ?? UUID()
            content = original?.content ?? ""
        }

        fileprivate func checkForConflict(in items: [MemoryItem]) {
            // An add can commit locally before throwing. Once observed, its ID must never be added again.
            guard items.first(where: { $0.id == itemID }) != original else { return }
            markConflict()
        }

        fileprivate func markConflict() {
            hasConflict = true
            errorMessage = String(localized: "The draft could not be saved.")
        }
    }

    private(set) var state: State
    private(set) var editor: Editor?

    private let manageMemoryUseCase: ManageMemoryUseCaseProtocol
    private var observationTask: Task<Void, Never>?

    private static var mutationFailureMessage: String {
        String(localized: "The memory change could not be saved. Please try again.")
    }

    // MARK: - Init

    init(
        state: State = .loading,
        manageMemoryUseCase: ManageMemoryUseCaseProtocol = ManageMemoryUseCase()
    ) {
        self.state = state
        self.manageMemoryUseCase = manageMemoryUseCase
    }

    isolated deinit {
        observationTask?.cancel()
    }

    // MARK: - Input functions

    func send(_ event: Event) {
        switch event {
        case .viewAppeared:
            startObservingChanges()
            loadItems()
            synchronizeItems()
        case .openEditor(let original):
            guard editor == nil, case .loaded(let current) = state else { return }
            editor = Editor(original: original)
            editor?.checkForConflict(in: current.items)
        case .cancelEditing:
            guard editor?.isSaving != true else { return }
            editor = nil
        case .saveItem:
            saveItem()
        case .toggleItem(let id):
            toggleItem(id)
        case .deleteItem(let id):
            deleteItem(id)
        case .retrySynchronization:
            guard case .loaded(let current) = state, current.synchronizationError != nil else { return }
            synchronizeItems()
        }
    }
}

// MARK: - Private

private extension MemoryViewModel {
    func toggleItem(_ id: UUID) {
        guard case .loaded(let current) = state,
              let original = current.items.first(where: { $0.id == id }) else { return }
        var existing = original
        existing.isEnabled.toggle()
        performMutation { try await $0.update(existing, ifUnchangedFrom: original) } isApplied: { items in
            items.contains { $0.id == id && $0.isEnabled == existing.isEnabled }
        }
    }

    func deleteItem(_ id: UUID) {
        guard case .loaded(let current) = state, current.items.contains(where: { $0.id == id }) else { return }
        performMutation { try await $0.delete(id: id) } isApplied: { items in
            !items.contains { $0.id == id }
        }
    }

    func loadItems(_ update: (inout LoadedState) -> Void = { _ in }) {
        var loadedState = LoadedState()
        if case .loaded(let current) = state { loadedState = current }
        loadedState.items = manageMemoryUseCase.load()
        update(&loadedState)
        state = .loaded(loadedState)
        editor?.checkForConflict(in: loadedState.items)
    }

    func synchronizeItems() {
        guard case .loaded(var loadedState) = state, !loadedState.isSynchronizing else { return }
        loadedState.isSynchronizing = true
        loadedState.synchronizationError = nil
        state = .loaded(loadedState)
        Task { [weak self] in
            guard let self else { return }
            var failed = false
            do {
                try await manageMemoryUseCase.synchronize()
            } catch {
                failed = !(error is CancellationError)
            }
            loadItems {
                $0.isSynchronizing = false
                if failed { $0.reportSynchronizationFailure() }
            }
        }
    }

    func saveItem() {
        guard let editor, editor.canSave else { return }
        var item = editor.original ?? MemoryItem(id: editor.itemID, content: "")
        item.content = editor.content.trimmingCharacters(in: .whitespaces)
        editor.isSaving = true
        Task {
            defer { editor.isSaving = false }
            if editor.original == nil, editor.errorMessage != nil { loadItems() }
            guard !editor.hasConflict else { return }
            editor.errorMessage = nil
            var failed = false
            do {
                if let original = editor.original {
                    try await manageMemoryUseCase.update(item, ifUnchangedFrom: original)
                } else {
                    try await manageMemoryUseCase.add(item)
                }
            } catch MemoryUpdateError.conflict {
                editor.markConflict()
                loadItems()
                return
            } catch is CancellationError {
                loadItems()
                return
            } catch {
                failed = true
            }
            loadItems { current in
                let local = current.items.first { $0.id == item.id }
                if local?.content == item.content, !failed || local != editor.original {
                    self.editor = nil
                    if failed { current.reportSynchronizationFailure() }
                } else if failed {
                    editor.errorMessage = Self.mutationFailureMessage
                } else {
                    editor.markConflict()
                }
            }
        }
    }

    func performMutation(
        _ mutation: @escaping @MainActor (ManageMemoryUseCaseProtocol) async throws -> Void,
        isApplied: @escaping @MainActor ([MemoryItem]) -> Bool
    ) {
        Task { [weak self, manageMemoryUseCase] in
            do {
                try await mutation(manageMemoryUseCase)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                self?.loadItems { current in
                    if !(error is MemoryUpdateError), isApplied(current.items) {
                        current.mutationError = nil
                        current.reportSynchronizationFailure()
                    } else {
                        current.mutationError = Self.mutationFailureMessage
                    }
                }
                return
            }
            self?.loadItems { $0.mutationError = nil }
        }
    }

    func startObservingChanges() {
        guard observationTask == nil else { return }
        let changes = manageMemoryUseCase.externalChanges()
        observationTask = Task { [weak self] in
            for await _ in changes {
                guard let self, !Task.isCancelled else { break }
                self.loadItems()
            }
        }
    }
}
