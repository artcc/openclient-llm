//
//  ManageSupporterUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageSupporterUseCaseProtocol {
    var isTipJarAvailable: Bool { get }
    func fetch(forceRefresh: Bool) async throws -> SupporterStatus
    func observe(_ receive: (SupporterStatus) -> Void) async
}

@MainActor
struct ManageSupporterUseCase: ManageSupporterUseCaseProtocol {
    var isTipJarAvailable: Bool { RevenueCatManager.isConfigured }

    func fetch(forceRefresh: Bool) async throws -> SupporterStatus {
        try await RevenueCatManager.fetchSupporterStatus(forceRefresh: forceRefresh)
    }

    func observe(_ receive: (SupporterStatus) -> Void) async {
        await RevenueCatManager.observeSupporterStatus(receive)
    }
}
