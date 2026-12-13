//
//  ToolbarRefreshButton.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct ToolbarRefreshButton: View {
    let isRefreshing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.clockwise")
                .opacity(isRefreshing ? 0 : 1)
                .overlay {
                    if isRefreshing {
                        ProgressView()
                            .progressViewStyle(.circular)
#if os(macOS)
                            .controlSize(.small)
#endif
                    }
                }
        }
        .disabled(isRefreshing)
        .accessibilityLabel(isRefreshing ? Text("Loading...") : Text("Refresh"))
    }
}

#Preview {
    NavigationStack {
        Color.clear.toolbar {
            ToolbarItem { ToolbarRefreshButton(isRefreshing: false) {} }
            ToolbarItem { ToolbarRefreshButton(isRefreshing: true) {} }
        }
    }
}
