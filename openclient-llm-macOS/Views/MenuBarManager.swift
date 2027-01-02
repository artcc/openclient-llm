//
//  MenuBarManager.swift
//  openclient-llm-macOS
//
//  Created by Arturo Carretero Calvo on 10/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import AppKit
import Combine
import SwiftUI

// MARK: - Manager

@MainActor
final class MenuBarManager: NSObject {
    // MARK: - Properties

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var serverConfigurationObserver: AnyCancellable?
    private var deviceModelObserver: AnyCancellable?
    private var isAuthorizationPending = false
    private let catalog: ManageModelCatalogUseCaseProtocol
    private let manageDeviceModelsUseCase: ManageDeviceModelsUseCaseProtocol
    private var openMainWindow: (@MainActor () -> Void)?

    // MARK: - Init

    init(
        catalog: ManageModelCatalogUseCaseProtocol = ManageModelCatalogUseCase(),
        manageDeviceModelsUseCase: ManageDeviceModelsUseCaseProtocol = ManageDeviceModelsUseCase()
    ) {
        self.catalog = catalog
        self.manageDeviceModelsUseCase = manageDeviceModelsUseCase
        super.init()
    }

    // MARK: - Public

    func setEnabled(_ enabled: Bool) {
        guard enabled else {
            serverConfigurationObserver = nil
            deviceModelObserver = nil
            // New chats and pending attachments only exist in the popover's view model.
            tearDownStatusItem(keepChat: true)
            return
        }
        guard serverConfigurationObserver == nil else { return }
        serverConfigurationObserver = catalog.serverChanges.sink { [weak self] in
            self?.updateAvailability()
        }
        deviceModelObserver = manageDeviceModelsUseCase.availabilityChanges.sink { [weak self] in
            guard let self else { return }
            self.updateAvailability(keepChat: !self.manageDeviceModelsUseCase.isResetting)
        }
        updateAvailability(keepChat: !manageDeviceModelsUseCase.isResetting)
    }

    func setOpenMainWindowAction(_ action: @escaping @MainActor () -> Void) {
        openMainWindow = action
    }

    func updateAppearance() {
        popover?.appearance = NSApp.appearance
    }

    // MARK: - Private

    private func updateAvailability(keepChat: Bool = false) {
        if !manageDeviceModelsUseCase.readyModels.isEmpty || catalog.isConfigured {
            setUpStatusItem()
        } else {
            tearDownStatusItem(keepChat: keepChat)
        }
    }

    private func setUpStatusItem() {
        guard statusItem == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(resource: .menuBarLogo)
            button.setAccessibilityLabel(String(localized: "OpenClient"))
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        statusItem = item
        guard popover == nil else { return }
        let pop = NSPopover()
        pop.appearance = NSApp.appearance
        pop.contentSize = MenuBarChatView.contentSize
        pop.behavior = .transient
        pop.contentViewController = NSHostingController(
            rootView: MenuBarChatView(
                onOpenInApp: { [weak self] conversation in
                    self?.openInApp(conversation: conversation)
                },
                onAuthorizationStateChanged: { [weak self, weak pop] isPending in
                    self?.isAuthorizationPending = isPending
                    pop?.behavior = isPending ? .applicationDefined : .transient
                }
            )
        )

        popover = pop
    }

    private func tearDownStatusItem(keepChat: Bool) {
        popover?.close()
        if !keepChat { popover = nil }
        isAuthorizationPending = false
        guard let statusItem else { return }
        NSStatusBar.system.removeStatusItem(statusItem)
        self.statusItem = nil
    }

    private func openInApp(conversation: Conversation?) {
        URLSchemeManager.shared.pendingResolvedConversation = conversation
        URLSchemeManager.shared.pendingAction = conversation.map { .conversation(id: $0.id) } ?? .newChat
        popover?.performClose(nil)

        NSApplication.shared.activate()
        if let mainWindow = NSApplication.shared.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }) {
            if mainWindow.isMiniaturized {
                mainWindow.deminiaturize(nil)
            }
            mainWindow.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow?()
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let popover, let button = statusItem?.button else { return }
        if popover.isShown {
            guard !isAuthorizationPending else {
                NSSound.beep()
                return
            }
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}
