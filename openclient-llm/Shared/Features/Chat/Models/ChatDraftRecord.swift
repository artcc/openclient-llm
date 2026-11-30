//
//  ChatDraftRecord.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated struct ChatDraftRecord: Codable, Equatable, Sendable {
    let conversationId: UUID
    let text: String
    let updatedAt: Date
}
