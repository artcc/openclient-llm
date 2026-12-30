//
//  NotificationPermissionUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// MARK: - NotificationPermissionUseCaseProtocol

protocol NotificationPermissionUseCaseProtocol: Sendable {
    func execute() async
}

// MARK: - NotificationPermissionUseCase

@MainActor
struct NotificationPermissionUseCase: NotificationPermissionUseCaseProtocol {
    // MARK: - Properties

    private let localNotificationManager: LocalNotificationManagerProtocol

    // MARK: - Init

    init(localNotificationManager: LocalNotificationManagerProtocol = LocalNotificationManager()) {
        self.localNotificationManager = localNotificationManager
    }

    // MARK: - Execute

    func execute() async {
        await localNotificationManager.requestAuthorization()
    }
}
