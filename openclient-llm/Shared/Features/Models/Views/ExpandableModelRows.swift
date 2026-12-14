//
//  ExpandableModelRows.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct ExpandableModelRows<Model: Identifiable, Row: View>: View {
    let models: [Model]
    @ViewBuilder let row: (Model) -> Row

    @State private var isExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let collapsedLimit = 5

    var body: some View {
        ForEach(models.prefix(isExpanded ? models.count : collapsedLimit), content: row)
        if models.count > collapsedLimit {
            Button {
                withAnimation(reduceMotion ? nil : .smooth) {
                    isExpanded.toggle()
                }
            } label: {
                Label(
                    isExpanded ? String(localized: "Show Less") : String(localized: "Show All (\(models.count))"),
                    systemImage: isExpanded ? "chevron.up" : "chevron.down"
                )
            }
#if os(macOS)
            .buttonStyle(.bordered)
            .controlSize(.small)
#endif
        }
    }
}

#Preview("Model sections") {
    let models = (1...7).map { LLMModel(id: "model-\($0)") }
    List {
        Section("Local") {
            ExpandableModelRows(models: Array(models.prefix(5))) { Text(verbatim: $0.displayName) }
        }
        Section("Cloud") {
            ExpandableModelRows(models: models) { Text(verbatim: $0.displayName) }
        }
    }
}
