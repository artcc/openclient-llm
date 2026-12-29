//
//  UserMessageBubbleStyle.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

extension EnvironmentValues {
    @Entry var userMessageForeground: Color?
}

struct UserMessageBubbleStyle: ViewModifier {
    @Environment(\.self) private var environment
    let color: MessageBubbleColor

    func body(content: Content) -> some View {
        let colors = color.resolved(in: environment)
        let shape = RoundedRectangle(cornerRadius: 18)
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .foregroundStyle(colors.foreground, colors.foreground)
            .tint(colors.foreground)
            .environment(\.userMessageForeground, colors.foreground)
            .environment(\.colorScheme, colors.foreground == .black ? .light : .dark)
            .background {
                // Keep the glass rim while isolating the text from changes in the backdrop.
                shape.inset(by: 2)
                    .fill(colors.background)
                    .glassEffect(.regular.tint(colors.background), in: shape)
            }
    }
}
