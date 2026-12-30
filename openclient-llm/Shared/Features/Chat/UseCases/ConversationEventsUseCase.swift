//
//  ConversationEventsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol ConversationEventsUseCaseProtocol {
    func updates() -> any AsyncSequence<Void, Never>
    func publishUpdate()
}

struct ConversationEventsUseCase: ConversationEventsUseCaseProtocol {
    private let center: NotificationCenter

    init(center: NotificationCenter = .default) {
        self.center = center
    }

    func updates() -> any AsyncSequence<Void, Never> {
        center.notifications(named: .conversationDidUpdate).map { _ in () }
    }

    func publishUpdate() {
        center.post(name: .conversationDidUpdate, object: nil)
    }
}
