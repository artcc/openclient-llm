//
//  AppDataResetEventsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import Foundation

@MainActor
protocol ObserveAppDataResetUseCaseProtocol {
    // Delivered synchronously on the main actor, before another window can act on its old state.
    var resetSources: AnyPublisher<UUID?, Never> { get }
}

@MainActor
protocol PublishAppDataResetUseCaseProtocol: ObserveAppDataResetUseCaseProtocol {
    func publish(from source: UUID?)
}

struct AppDataResetEventsUseCase: PublishAppDataResetUseCaseProtocol {
    private let center: NotificationCenter

    init(center: NotificationCenter = .default) {
        self.center = center
    }

    var resetSources: AnyPublisher<UUID?, Never> {
        center.publisher(for: .appDataDidReset).map { $0.object as? UUID }.eraseToAnyPublisher()
    }

    func publish(from source: UUID? = nil) { center.post(name: .appDataDidReset, object: source) }

}
