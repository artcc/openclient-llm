//
//  MockManageSupporterUseCase.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
struct MockManageSupporterUseCase: ManageSupporterUseCaseProtocol {
    var isTipJarAvailable = true
    var observedStatuses: [SupporterStatus] = []
    var fetchHandler: @MainActor (Bool) throws -> SupporterStatus = { _ in
        XCTFail("Unexpected supporter status request")
        throw URLError(.notConnectedToInternet)
    }

    func fetch(forceRefresh: Bool) async throws -> SupporterStatus {
        try fetchHandler(forceRefresh)
    }

    func observe(_ receive: (SupporterStatus) -> Void) async {
        for status in observedStatuses {
            receive(status)
        }
    }
}
