//
//  ManageShortcutsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageShortcutsUseCaseProtocol {
    var pendingAction: ShortcutAction? { get }
    func consume() -> ShortcutAction?
    func requestSearch()
}

@MainActor
struct ManageShortcutsUseCase: ManageShortcutsUseCaseProtocol {
    private let manager: ShortcutManagerProtocol

    init(manager: ShortcutManagerProtocol = ShortcutManager.shared) {
        self.manager = manager
    }

    var pendingAction: ShortcutAction? { manager.pendingAction }

    func consume() -> ShortcutAction? {
        guard let action = manager.pendingAction else { return nil }
        manager.pendingAction = nil
        return action
    }

    func requestSearch() {
        manager.pendingAction = .search
    }
}
