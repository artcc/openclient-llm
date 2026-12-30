//
//  ConversationListViewModel+Events.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

extension ConversationListViewModel {
    enum Event {
        case viewAppeared
        case conversationCountChanged(Int)
        case newConversationTapped
        case newPrivateConversationTapped
        case refreshTapped
        case conversation(ConversationEvent)
        case filter(FilterEvent)
        case backup(BackupEvent)

        static func conversationTapped(_ conversation: Conversation) -> Self { .conversation(.tapped(conversation)) }
        static func deleteConversation(_ id: UUID) -> Self { .conversation(.deleted(id)) }
        static func pinToggled(_ id: UUID) -> Self { .conversation(.pinToggled(id)) }
        static func tagsUpdated(_ id: UUID, _ tags: [ConversationTag]) -> Self { .conversation(.tagsUpdated(id, tags)) }
        static func titleEdited(_ id: UUID, _ title: String) -> Self { .conversation(.titleEdited(id, title)) }
        static func searchChanged(_ query: String) -> Self { .filter(.searchChanged(query)) }
        static func tagFilterChanged(_ tag: String?) -> Self { .filter(.tagChanged(tag)) }
        static var exportBackupTapped: Self { .backup(.exportTapped) }
        static var backupDataConsumed: Self { .backup(.dataConsumed) }
        static func importBackupData(_ data: Data) -> Self { .backup(.imported(data)) }
        static var importResultConsumed: Self { .backup(.resultConsumed) }
        static var errorMessageConsumed: Self { .backup(.errorConsumed) }
        static var backupImportReadFailed: Self { .backup(.readFailed) }
        static var backupExportWriteFailed: Self { .backup(.exportWriteFailed) }
    }

    enum ConversationEvent {
        case tapped(Conversation)
        case deleted(UUID)
        case pinToggled(UUID)
        case tagsUpdated(UUID, [ConversationTag])
        case titleEdited(UUID, String)
    }

    enum BackupEvent {
        case exportTapped
        case dataConsumed
        case imported(Data)
        case resultConsumed
        case errorConsumed
        case readFailed
        case exportWriteFailed
    }
}
