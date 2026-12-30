//
//  ToolsViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 11/09/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class ToolsViewModel {
    enum Event {
        case viewAppeared
        case viewDisappeared
        case toolToggled(BuiltInTool, enabled: Bool)
    }

    enum State: Equatable {
        case loading
        case loaded(LoadedState)
    }

    struct LoadedState: Equatable {
        var enabledTools: Set<BuiltInTool>
    }

    private(set) var state: State = .loading
    private let builtIns: ManageBuiltInToolsUseCaseProtocol
    private var observation: Task<Void, Never>?

    init(builtIns: ManageBuiltInToolsUseCaseProtocol = ManageBuiltInToolsUseCase()) {
        self.builtIns = builtIns
    }

    isolated deinit { observation?.cancel() }

    func send(_ event: Event) {
        switch event {
        case .viewAppeared:
            loadSettings()
            guard observation == nil else { return }
            let changes = builtIns.changes()
            observation = Task { [weak self] in
                for await _ in changes {
                    guard !Task.isCancelled, let self else { return }
                    loadSettings()
                }
            }
        case .viewDisappeared:
            observation?.cancel()
            observation = nil
        case .toolToggled(let tool, let enabled):
            builtIns.setEnabled(enabled, for: tool)
            loadSettings()
        }
    }

    private func loadSettings() {
        state = .loaded(LoadedState(enabledTools: Set(
            BuiltInTool.allCases.filter { builtIns.isEnabled($0) }
        )))
    }
}
