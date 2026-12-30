//
//  ManageAppearanceUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageAppearanceUseCaseProtocol {
    var theme: AppTheme { get }
    var bubbleColor: MessageBubbleColor { get }
    func selectTheme(_ theme: AppTheme)
    func selectBubbleColor(_ selection: MessageBubbleColor.Selection)
    func selectTextColor(_ color: MessageBubbleColor.TextColor)
    func updateCustomColor(_ color: MessageBubbleColor)
}

struct ManageAppearanceUseCase: ManageAppearanceUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    var theme: AppTheme { settings.appTheme }
    var bubbleColor: MessageBubbleColor { settings.messageBubbleColor }

    func selectTheme(_ theme: AppTheme) { settings.appTheme = theme }
    func selectBubbleColor(_ selection: MessageBubbleColor.Selection) {
        settings.messageBubbleColor.selection = selection
    }

    func selectTextColor(_ color: MessageBubbleColor.TextColor) { settings.messageBubbleColor.textColor = color }

    func updateCustomColor(_ color: MessageBubbleColor) {
        guard bubbleColor.selection == .custom else { return }
        settings.messageBubbleColor.updateCustomColor(color)
    }
}
