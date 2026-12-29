//
//  ManageCloudSyncRuntimeUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageCloudSyncRuntimeUseCaseProtocol {
    var status: CloudSyncStatus { get }
    var requiresAccountReview: Bool { get }
    func reconcileStatus(isEnabled: Bool)
    func activate(approvingCurrentAccount: Bool, onProfileConflict: @escaping () -> Void)
    func start()
    func stop()
    func beginProfileResolution()
    func reportProfileConflict()
    func reportProfileFailure(_ error: Error)
}

struct ManageCloudSyncRuntimeUseCase: ManageCloudSyncRuntimeUseCaseProtocol {
    private let coordinator: CloudSyncRuntimeCoordinating
    private let store: CloudSyncRuntimeStoreProtocol
    private let account: CloudAccountAssociationProtocol

    init(
        coordinator: CloudSyncRuntimeCoordinating = ConversationCloudObserver.shared,
        store: CloudSyncRuntimeStoreProtocol = CloudSyncRuntimeStore.shared,
        account: CloudAccountAssociationProtocol = CloudAccountAssociation.shared
    ) {
        self.coordinator = coordinator
        self.store = store
        self.account = account
    }

    var status: CloudSyncStatus { store.status }
    var requiresAccountReview: Bool { account.state() != .matched }

    func reconcileStatus(isEnabled: Bool) {
        guard isEnabled else {
            store.publish(.disabled)
            return
        }
        switch account.state() {
        case .unassociated, .changed:
            store.publish(.failed(.init(
                reason: .accountChanged,
                affectedCategories: Set(CloudSyncStatus.DataCategory.allCases)
            )))
        case .unavailable, .matched:
            if status == .disabled { store.publish(.checkingAvailability) }
        }
    }

    func activate(approvingCurrentAccount: Bool, onProfileConflict: @escaping () -> Void) {
        if approvingCurrentAccount {
            coordinator.approveCurrentAccount(profileConflictHandler: onProfileConflict)
        } else {
            coordinator.start(profileConflictHandler: onProfileConflict)
        }
    }

    func start() { coordinator.start() }

    func stop() {
        store.publish(.disabled)
        coordinator.stop()
    }

    func beginProfileResolution() { store.publish(.synchronizing) }

    func reportProfileConflict() {
        store.publish(.failed(.init(reason: .profileConflict, affectedCategories: [.profile])))
    }

    func reportProfileFailure(_ error: Error) {
        store.publish(.failed(.init(
            reason: error is CloudSyncManifest.ValidationError ? .unsupportedSchema : .fileAccess,
            affectedCategories: [.profile]
        )))
    }
}
