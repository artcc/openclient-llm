//
//  AppSheet.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct AppSheet<Content: View>: View {
    let title: Text
    var isRefreshing = false
    var onRefresh: (() -> Void)?
    var isDismissDisabled = false
    var isDoneDisabled = false
    var onDone: (() -> Void)?
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
#if os(macOS)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
#endif
                .navigationTitle(title)
#if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
#endif
                .toolbar {
                    if let onRefresh {
                        ToolbarItem(placement: .sheetAction) {
                            ToolbarRefreshButton(isRefreshing: isRefreshing, action: onRefresh)
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            onDone?()
                            dismiss()
                        }
                        .disabled(isDoneDisabled || isDismissDisabled)
                    }
                }
        }
        .interactiveDismissDisabled(isDismissDisabled)
#if os(macOS)
        .frame(width: 700, height: 500)
        .onExitCommand {
            if !isDismissDisabled { dismiss() }
        }
#endif
    }
}

extension ToolbarItemPlacement {
    static var sheetAction: ToolbarItemPlacement {
#if os(macOS)
        // A macOS sheet omits primaryAction when Done occupies the confirmation slot.
        .automatic
#else
        .topBarLeading
#endif
    }
}
