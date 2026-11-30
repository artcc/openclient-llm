//
//  CloudDataManagementView+Functions.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/11/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

extension CloudDataManagementView {
    func categoryTitle(_ category: CloudDataManagementViewModel.Category) -> String {
        switch category {
        case .conversations: String(localized: "Conversations")
        case .personalContext: String(localized: "Personal Context")
        case .memory: String(localized: "Memory")
        case .customTemplates: String(localized: "Custom Templates")
        }
    }

    func categoryImage(_ category: CloudDataManagementViewModel.Category) -> String {
        switch category {
        case .conversations: "bubble.left.and.bubble.right"
        case .personalContext: "person.text.rectangle"
        case .memory: "brain"
        case .customTemplates: "text.document"
        }
    }

    func inventoryFailureText(_ failure: CloudDataManagementViewModel.InventoryFailure) -> String {
        switch failure {
        case .pending: String(localized: "Waiting for iCloud download")
        case .unavailable: String(localized: "Currently unavailable")
        case .error: String(localized: "Could not be safely inspected")
        }
    }

    func inventoryFailureImage(_ failure: CloudDataManagementViewModel.InventoryFailure) -> String {
        switch failure {
        case .pending: "icloud.and.arrow.down"
        case .unavailable: "icloud.slash"
        case .error: "exclamationmark.triangle"
        }
    }

    func attachmentDescription(_ count: Int) -> String {
        count == 1 ? String(localized: "1 attachment") : String(localized: "\(count) attachments")
    }

    func itemAccessibilityValue(_ item: CloudDataManagementViewModel.Item) -> String {
        switch item.kind {
        case .conversation(let count):
            return attachmentDescription(count)
        case .profile:
            return String(localized: "Personal Context")
        case .memory:
            return String(localized: "Memory")
        case .promptTemplate:
            return String(localized: "Custom Template")
        }
    }
}
