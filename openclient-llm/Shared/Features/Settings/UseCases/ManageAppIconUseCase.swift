//
//  ManageAppIconUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

struct AppIconSettings {
    let selectedIcon: AppIcon
    let canChangeIcon: Bool
    let visibleCategories: [AppIcon.Category]
}

@MainActor
protocol ManageAppIconUseCaseProtocol {
    func load(showIconPacks: [String]?) -> AppIconSettings
    func select(_ icon: AppIcon) async throws
}

@MainActor
struct ManageAppIconUseCase: ManageAppIconUseCaseProtocol {
    private let manager: AppIconManagerProtocol

    init(manager: AppIconManagerProtocol = AppIconManager()) {
        self.manager = manager
    }

    func load(showIconPacks: [String]?) -> AppIconSettings {
        AppIconSettings(
            selectedIcon: manager.selectedIcon,
            canChangeIcon: manager.supportsAlternateIcons,
            visibleCategories: AppIcon.Category.visibleCategories(showIconPacks: showIconPacks)
        )
    }

    func select(_ icon: AppIcon) async throws {
        do {
            try await manager.setIcon(icon)
        } catch {
            LogManager.error("Unable to change app icon: \(error.localizedDescription)")
            throw error
        }
    }
}
