//
//  ManageUserProfileUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol ManageUserProfileUseCaseProtocol {
    func load() -> UserProfile
    func save(_ profile: UserProfile) async throws
    func externalChanges() -> any AsyncSequence<Void, Never>
    func resolveCloudSyncConflict(keepLocal: Bool) async throws
}

@MainActor
struct ManageUserProfileUseCase: ManageUserProfileUseCaseProtocol {
    private let manager: UserProfileManagerProtocol
    private let notificationCenter: NotificationCenter

    init(
        manager: UserProfileManagerProtocol = UserProfileManager(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.manager = manager
        self.notificationCenter = notificationCenter
    }

    func load() -> UserProfile {
        manager.getProfile()
    }

    func save(_ profile: UserProfile) async throws {
        try await manager.saveProfile(profile)
    }

    func externalChanges() -> any AsyncSequence<Void, Never> {
        notificationCenter.notifications(named: UserProfileManager.profileDidChangeExternallyNotification)
            .map { _ in () }
    }

    func resolveCloudSyncConflict(keepLocal: Bool) async throws {
        try await manager.resolveCloudSyncConflict(keepLocal: keepLocal)
    }
}
