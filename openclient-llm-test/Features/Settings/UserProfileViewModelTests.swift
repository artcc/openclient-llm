//
//  UserProfileViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 01/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Observation
import XCTest
@testable import openclient_llm

@MainActor
final class UserProfileViewModelTests: XCTestCase {
    // MARK: - Properties

    private var sut: UserProfileViewModel!
    private var mockUserProfileManager: MockUserProfileManager!
    private let notificationCenter = NotificationCenter()

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        mockUserProfileManager = MockUserProfileManager()
        sut = UserProfileViewModel(manageUserProfileUseCase: ManageUserProfileUseCase(
            manager: mockUserProfileManager, notificationCenter: notificationCenter
        ))
    }

    override func tearDown() async throws {
        sut = nil
        mockUserProfileManager = nil
        try await super.tearDown()
    }

    // MARK: - Tests — Init

    func test_init_defaultState_isLoading() {
        XCTAssertEqual(sut.state, .loading)
    }

    // MARK: - Tests — viewAppeared

    func test_send_viewAppeared_loadsProfile() {
        // Given
        mockUserProfileManager.profile = UserProfile(
            name: "Arturo",
            profileDescription: "Developer",
            extraInfo: "Loves Swift"
        )

        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.name, "Arturo")
        XCTAssertEqual(loadedState.profileDescription, "Developer")
        XCTAssertEqual(loadedState.extraInfo, "Loves Swift")
    }

    func test_send_viewAppeared_setsOriginalValues() {
        // Given
        mockUserProfileManager.profile = UserProfile(
            name: "Arturo",
            profileDescription: "Developer",
            extraInfo: "Loves Swift"
        )

        // When
        sut.send(.viewAppeared)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.originalName, "Arturo")
        XCTAssertEqual(loadedState.originalDescription, "Developer")
        XCTAssertEqual(loadedState.originalExtraInfo, "Loves Swift")
    }

    func test_send_viewAppeared_immediateExternalChange_reloadsProfileWithoutWriting() async {
        mockUserProfileManager.profile = UserProfile(name: "Before")
        sut.send(.viewAppeared)
        let previous = sut.state
        let changed = expectation(description: "Profile reloaded")
        withObservationTracking { _ = sut.state } onChange: { changed.fulfill() }

        mockUserProfileManager.profile = UserProfile(name: "After", profileDescription: "Updated")
        notificationCenter.post(name: UserProfileManager.profileDidChangeExternallyNotification, object: nil)
        await fulfillment(of: [changed], timeout: 2)

        guard case .loaded(let updated) = sut.state else { return XCTFail("Expected loaded profile") }
        XCTAssertEqual(updated.name, "After")
        XCTAssertEqual(updated.originalDescription, "Updated")
        XCTAssertFalse(previous.hasChanges(name: "Before", description: "", extraInfo: ""))
        XCTAssertTrue(previous.hasChanges(name: "Before", description: "", extraInfo: "Draft"))
        XCTAssertFalse(sut.state.hasChanges(name: "After", description: "Updated", extraInfo: ""))
        XCTAssertNil(mockUserProfileManager.savedProfile)
    }

    func test_send_viewAppearedAgain_externalDeletion_clearsProfileAndReleasesEditor() async {
        mockUserProfileManager.profile = UserProfile(name: "Before", profileDescription: "Bio", extraInfo: "Info")
        sut.send(.viewAppeared)
        sut.send(.viewAppeared)
        let changed = expectation(description: "Profile cleared")
        withObservationTracking { _ = sut.state } onChange: { changed.fulfill() }

        mockUserProfileManager.profile = UserProfile(modifiedAt: .distantPast)
        notificationCenter.post(name: UserProfileManager.profileDidChangeExternallyNotification, object: nil)
        await fulfillment(of: [changed], timeout: 2)

        XCTAssertEqual(sut.state, .loaded(.init()))
        XCTAssertNil(mockUserProfileManager.savedProfile)
        weak let editor = sut
        sut = nil
        XCTAssertNil(editor)
    }

    // MARK: - Tests — save

    func test_send_save_newerCloudRevision_preservesCloudProfileAndReportsFailure() async throws {
        // Given
        let harness = try TwoDeviceCloudHarness()
        let first = ManageUserProfileUseCase(manager: harness.deviceA.profile, notificationCenter: notificationCenter)
        let second = ManageUserProfileUseCase(manager: harness.deviceB.profile, notificationCenter: notificationCenter)
        sut = UserProfileViewModel(manageUserProfileUseCase: second)
        sut.send(.viewAppeared)
        let remote = UserProfile(name: "Newer", modifiedAt: Date().addingTimeInterval(3_600))
        try await first.save(remote)

        // When
        sut.send(.save(name: "Draft", description: "", extraInfo: ""))
        await waitForSave()

        // Then
        XCTAssertEqual(sut.saveState, .failed(CloudSyncError.staleProfileRevision.localizedDescription))
        XCTAssertEqual(second.load(), remote)
        let cloud = try await harness.deviceA.profile.getCloudProfileState()
        XCTAssertEqual(cloud, .profile(remote))
        XCTAssertTrue(sut.canSave(name: "Draft", description: "", extraInfo: ""))
    }

    func test_send_save_failedThenLocalUpdate_allowsRetryWithoutDuplicateSubmission() async {
        // Given
        mockUserProfileManager.profile = UserProfile(name: "Before")
        mockUserProfileManager.cloudError = CloudSyncError.cloudContentChanged
        sut.send(.viewAppeared)
        let original = sut.state
        let save = UserProfileViewModel.Event.save(name: "Draft", description: "", extraInfo: "")

        // When
        sut.send(save)
        XCTAssertEqual(sut.saveState, .saving)
        await waitForSave()

        // Then
        XCTAssertEqual(sut.saveState, .failed(CloudSyncError.cloudContentChanged.localizedDescription))
        XCTAssertEqual(sut.state, original)
        XCTAssertTrue(sut.state.hasChanges(name: "Draft", description: "", extraInfo: ""))
        XCTAssertNil(mockUserProfileManager.savedProfile)

        let changed = expectation(description: "Local write observed after cloud failure")
        withObservationTracking { _ = sut.state } onChange: { changed.fulfill() }
        mockUserProfileManager.profile = UserProfile(name: "Draft")
        notificationCenter.post(name: UserProfileManager.profileDidChangeExternallyNotification, object: nil)
        await fulfillment(of: [changed], timeout: 2)
        XCTAssertTrue(sut.canSave(name: "Draft", description: "", extraInfo: ""))

        mockUserProfileManager.cloudError = nil
        sut.send(save)
        sut.send(.save(name: "Duplicate", description: "", extraInfo: ""))
        await waitForSave()
        XCTAssertEqual(sut.saveState, .saved)
        XCTAssertEqual(mockUserProfileManager.savedProfile?.name, "Draft")
    }

    func test_send_save_cancelled_returnsToEditingWithoutReportingSuccessOrError() async {
        mockUserProfileManager.cloudError = CancellationError()
        sut.send(.viewAppeared)
        let original = sut.state

        sut.send(.save(name: "Draft", description: "", extraInfo: ""))
        await waitForSave()

        XCTAssertEqual(sut.saveState, .idle)
        XCTAssertEqual(sut.state, original)
        XCTAssertNil(mockUserProfileManager.savedProfile)
    }

    func test_send_save_persistsProfile() async {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.save(name: "Bob", description: "Engineer", extraInfo: "Swift enthusiast"))
        await waitForSave()

        // Then
        XCTAssertEqual(mockUserProfileManager.savedProfile?.name, "Bob")
        XCTAssertEqual(mockUserProfileManager.savedProfile?.profileDescription, "Engineer")
        XCTAssertEqual(mockUserProfileManager.savedProfile?.extraInfo, "Swift enthusiast")
    }

    func test_send_save_updatesLoadedState() async {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.save(name: "Alice", description: "Designer", extraInfo: "Loves colors"))
        await waitForSave()

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.name, "Alice")
        XCTAssertEqual(loadedState.profileDescription, "Designer")
        XCTAssertEqual(loadedState.extraInfo, "Loves colors")
    }

    func test_send_save_updatesOriginalValues() async {
        // Given
        sut.send(.viewAppeared)

        // When
        sut.send(.save(name: "Alice", description: "Designer", extraInfo: "Loves colors"))
        await waitForSave()

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.originalName, "Alice")
        XCTAssertEqual(loadedState.originalDescription, "Designer")
        XCTAssertEqual(loadedState.originalExtraInfo, "Loves colors")
    }

    private func waitForSave() async {
        guard sut.saveState == .saving else { return }
        let completed = expectation(description: "Profile save completed")
        withObservationTracking { _ = sut.saveState } onChange: { completed.fulfill() }
        await fulfillment(of: [completed], timeout: 10)
    }
}
