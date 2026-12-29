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
        case addItem(content: String)
        case editItem(id: UUID, content: String)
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
        var errorMessage: String?
        var isSynchronizing: Bool = false
    }

    private(set) var state: State

    private let manageMemoryUseCase: ManageMemoryUseCaseProtocol
    private var observationTask: Task<Void, Never>?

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
        case .addItem(let content):
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            let item = MemoryItem(content: trimmed, source: .user)
            performMutation { try await $0.add(item) }
        case .editItem(let id, let content):
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty,
                  case .loaded(let loadedState) = state,
                  var existing = loadedState.items.first(where: { $0.id == id }) else { return }
            existing.content = trimmed
            performMutation { try await $0.update(existing) }
        case .toggleItem(let id):
            guard case .loaded(let loadedState) = state,
                  var existing = loadedState.items.first(where: { $0.id == id }) else { return }
            existing.isEnabled.toggle()
            performMutation { try await $0.update(existing) }
        case .deleteItem(let id):
            performMutation { try await $0.delete(id: id) }
        case .retrySynchronization:
            synchronizeItems()
        }
    }
}

// MARK: - Private

private extension MemoryViewModel {
    func loadItems(errorMessage: String? = nil) {
        var loadedState = LoadedState(items: manageMemoryUseCase.load(), errorMessage: errorMessage)
        if case .loaded(let current) = state {
            loadedState.isSynchronizing = current.isSynchronizing
        }
        state = .loaded(loadedState)
    }

    func synchronizeItems() {
        guard case .loaded(var loadedState) = state, !loadedState.isSynchronizing else { return }
        loadedState.isSynchronizing = true
        state = .loaded(loadedState)
        Task { [weak self] in
            guard let self else { return }
            var message: String?
            do {
                try await manageMemoryUseCase.synchronize()
            } catch {
                if !(error is CancellationError) {
                    message = String(localized: "Memory could not be synchronized. Your local items are retained.")
                }
            }
            state = .loaded(LoadedState(items: manageMemoryUseCase.load(), errorMessage: message))
        }
    }

    func performMutation(_ mutation: @escaping @MainActor (ManageMemoryUseCaseProtocol) async throws -> Void) {
        Task { [weak self, manageMemoryUseCase] in
            do {
                try await mutation(manageMemoryUseCase)
            } catch {
                guard !Task.isCancelled else { return }
                let message = String(localized: "The memory change could not be saved. Please try again.")
                self?.loadItems(errorMessage: message)
                return
            }
            self?.loadItems()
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
