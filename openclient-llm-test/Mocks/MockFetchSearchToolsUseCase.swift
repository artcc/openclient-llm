//
//  MockFetchSearchToolsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
@testable import openclient_llm

@MainActor
final class MockFetchSearchToolsUseCase: FetchSearchToolsUseCaseProtocol {
    // MARK: - Properties

    var result: Result<[SearchToolItem], Error> = .success([])
    var executeCallCount: Int = 0
    var beforeReturning: (() async -> Void)?

    // MARK: - FetchSearchToolsUseCaseProtocol

    func execute() async throws -> [SearchToolItem] {
        executeCallCount += 1
        let response = result
        await beforeReturning?()
        return try response.get()
    }
}
