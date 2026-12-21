//
//  ChatInputBarView+ToolStatus.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

extension ChatInputBarView {
    var activeToolStatus: String? {
        let activeToolNames = state.activeToolNamesById.values
        guard !activeToolNames.isEmpty else { return nil }
        if activeToolNames.count > 1 {
            return String(localized: "Running \(activeToolNames.count) tool calls...")
        }
        if state.isSearchingWeb {
            return String(localized: "Searching the web...")
        }
        guard let toolName = activeToolNames.first else { return nil }
        switch toolName {
        case "search_skills":
            return String(localized: "Searching enabled skills...")
        case "activate_skill":
            return String(localized: "Loading skill instructions...")
        case "read_skill_resource":
            return String(localized: "Reading a skill resource...")
        case "list_image_attachments":
            return String(localized: "Finding image attachments...")
        case "analyze_images":
            if let model = state.imageToolModelNames[toolName] {
                return String(localized: "Analyzing images with \(model)...")
            }
            return String(localized: "Analyzing images...")
        case "generate_image":
            if let model = state.imageToolModelNames[toolName] {
                return String(localized: "Generating an image with \(model)...")
            }
            return String(localized: "Generating an image...")
        case "edit_image":
            if let model = state.imageToolModelNames[toolName] {
                return String(localized: "Editing an image with \(model)...")
            }
            return String(localized: "Editing an image...")
        case "get_current_datetime":
            return String(localized: "Getting the current date and time...")
        case "save_memory":
            return String(localized: "Saving a memory...")
        case "delete_memory":
            return String(localized: "Deleting a memory...")
        default:
            break
        }
        let displayName = state.mcpToolDisplayNames[toolName]
            ?? MCPDisplayText.sanitize(
                toolName,
                fallback: String(localized: "External tool"),
                maximumLength: 160
            )
        return String(localized: "Running \(displayName)...")
    }
}
