//
//  ChatInputBarView+Previews.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 08/09/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

private struct ChatInputBarPreview: View {
    var model = LLMModel(id: "Preview", capabilities: [.functionCalling])
    var isStartingRecording = false
    var isPreparingSkill = false
    var selectedSkill: SkillInfo?
    @State private var showActions = true
    @State var text = "Help me review this layout."

    private var enabledSkills: [SkillInfo]? {
        guard model.mode != .imageGeneration else { return nil }
        guard selectedSkill != nil || text.hasPrefix("/") else { return [] }
        return [SkillInfo(id: "1", name: "review"), SkillInfo(id: "2", name: "rewrite")]
    }

    var body: some View {
        ChatInputBarView(
            showImagePicker: .constant(false),
            showDocumentPicker: .constant(false),
            showCameraPicker: .constant(false),
            state: ChatInputBarState(loadedState: .init(
                selectedModel: model,
                isStartingRecording: isStartingRecording
            )),
            inputText: $text,
            onSend: { text = "" },
            onStopStreaming: {},
            onStartRecording: {},
            onStopRecording: {},
            onCancelRecording: {},
            onWebSearchToggled: {},
            onMCPButtonTapped: {},
            enabledSkills: enabledSkills,
            selectedSkill: selectedSkill,
            isPreparingSkill: isPreparingSkill,
            onSkillsButtonTapped: {},
            onSelectSkill: { _, _ in },
            showActions: $showActions,
            showImageFilePicker: .constant(false)
        )
        .padding(.vertical, 16)
    }
}

#Preview("Compact composer") {
    ChatInputBarPreview()
        .frame(width: 320)
}

#Preview("Microphone permission pending") {
    ChatInputBarPreview(isStartingRecording: true)
        .frame(width: 390)
}

#Preview("Wide composer") {
    ChatInputBarPreview(selectedSkill: SkillInfo(id: "1", name: "review"))
        .frame(width: 800)
}

#Preview("Skill suggestions") {
    ChatInputBarPreview(text: "/re")
        .frame(width: 320)
}

#Preview("Preparing skill") {
    ChatInputBarPreview(isPreparingSkill: true, selectedSkill: SkillInfo(id: "1", name: "review"))
        .frame(width: 390)
}

#Preview("Image model with vision") {
    ChatInputBarPreview(model: LLMModel(id: "Image Preview", capabilities: [.vision], mode: .imageGeneration))
        .frame(width: 390)
}

#Preview("Image model without vision") {
    ChatInputBarPreview(model: LLMModel(id: "Image Preview", mode: .imageGeneration))
        .frame(width: 390)
}

#Preview("Large text composer") {
    ChatInputBarPreview()
        .frame(width: 390)
        .environment(\.dynamicTypeSize, .accessibility3)
}

#Preview("Right-to-left composer") {
    ChatInputBarPreview()
        .frame(width: 390)
        .environment(\.layoutDirection, .rightToLeft)
}
