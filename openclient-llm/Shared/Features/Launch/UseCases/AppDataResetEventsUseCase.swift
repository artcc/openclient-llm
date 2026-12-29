//
//  AppDataResetEventsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol AppDataResetEventsUseCaseProtocol {
    func publish()
    func resets() -> any AsyncSequence<Void, Never>
}

struct AppDataResetEventsUseCase: AppDataResetEventsUseCaseProtocol {
    private let center: NotificationCenter

    init(center: NotificationCenter = .default) {
        self.center = center
    }

    func publish() { center.post(name: .appDataDidReset, object: nil) }

    func resets() -> any AsyncSequence<Void, Never> {
        center.notifications(named: .appDataDidReset).map { _ in () }
    }
}
