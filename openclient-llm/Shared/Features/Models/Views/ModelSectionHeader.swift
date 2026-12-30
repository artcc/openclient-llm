//
//  ModelSectionHeader.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct ModelSectionHeader: View {
    let title: String
    let systemImage: String
    let count: Int

    var body: some View {
#if os(iOS)
        Text(title)
#else
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
            Text(title)
            Spacer()
            Text(count, format: .number)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
#endif
    }
}
