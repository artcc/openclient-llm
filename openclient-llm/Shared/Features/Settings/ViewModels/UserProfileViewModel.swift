//
//  UserProfileViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 01/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class UserProfileViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case save(name: String, description: String, extraInfo: String)
    }

    enum State: Equatable {
        case loading
        case loaded(LoadedState)

        func hasChanges(name: String, description: String, extraInfo: String) -> Bool {
            guard case .loaded(let original) = self else { return false }
            return name != original.originalName
                || description != original.originalDescription
                || extraInfo != original.originalExtraInfo
        }
    }

    struct LoadedState: Equatable {
        var name: String = ""
        var profileDescription: String = ""
        var extraInfo: String = ""
        var originalName: String = ""
        var originalDescription: String = ""
        var originalExtraInfo: String = ""
    }

    enum SaveState: Equatable {
        case idle
        case saving
        case saved
        case failed(String)
    }

    private(set) var state: State
    private(set) var saveState: SaveState = .idle

    private let manageUserProfileUseCase: ManageUserProfileUseCaseProtocol
    private var cloudSyncTask: Task<Void, Never>?

    // MARK: - Init

    init(
        state: State = .loading,
        manageUserProfileUseCase: ManageUserProfileUseCaseProtocol = ManageUserProfileUseCase()
    ) {
        self.state = state
        self.manageUserProfileUseCase = manageUserProfileUseCase
    }

    isolated deinit {
        cloudSyncTask?.cancel()
    }

    // MARK: - Input functions

    func send(_ event: Event) {
        switch event {
        case .viewAppeared:
            startObservingCloudChanges()
            loadProfile()
        case .save(let name, let description, let extraInfo):
            saveProfile(name: name, description: description, extraInfo: extraInfo)
        }
    }

    func canSave(name: String, description: String, extraInfo: String) -> Bool {
        guard case .loaded = state else { return false }
        switch saveState {
        case .idle:
            return state.hasChanges(name: name, description: description, extraInfo: extraInfo)
        case .failed:
            // A local write can succeed before the cloud write fails.
            return true
        case .saving, .saved:
            return false
        }
    }
}

// MARK: - Private

private extension UserProfileViewModel {
    func startObservingCloudChanges() {
        cloudSyncTask?.cancel()
        let changes = manageUserProfileUseCase.externalChanges()
        cloudSyncTask = Task { [weak self] in
            for await _ in changes {
                guard let self, !Task.isCancelled else { break }
                self.loadProfile()
            }
        }
    }

    func loadProfile() {
        showProfile(manageUserProfileUseCase.load())
    }

    func showProfile(_ profile: UserProfile) {
        state = .loaded(LoadedState(
            name: profile.name,
            profileDescription: profile.profileDescription,
            extraInfo: profile.extraInfo,
            originalName: profile.name,
            originalDescription: profile.profileDescription,
            originalExtraInfo: profile.extraInfo
        ))
    }

    func saveProfile(name: String, description: String, extraInfo: String) {
        guard canSave(name: name, description: description, extraInfo: extraInfo) else { return }
        let previous = state
        saveState = .saving
        let profile = UserProfile(
            name: name,
            profileDescription: description,
            extraInfo: extraInfo
        )
        Task {
            do {
                try await manageUserProfileUseCase.save(profile)
                if state == previous { showProfile(profile) }
                saveState = .saved
            } catch is CancellationError {
                saveState = .idle
            } catch {
                let message = (error as? CloudSyncError)?.errorDescription
                    ?? String(localized: "Something went wrong. Please try again.")
                saveState = .failed(message)
            }
        }
    }
}
