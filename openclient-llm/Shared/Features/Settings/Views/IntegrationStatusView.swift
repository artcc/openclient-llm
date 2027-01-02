//
//  IntegrationStatusView.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 02/01/2027.
//  Copyright © 2027 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct IntegrationStatusView: View {
    let status: IntegrationStatus

    var body: some View {
        Group {
            switch status {
            case .loading(let message):
                Label {
                    Text(verbatim: message)
                } icon: {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                }
            case .information(let message):
                Label(message, systemImage: "info.circle")
            case .available(let message):
                Label(message, systemImage: "checkmark.circle")
            case .error(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    func integrationActionLabel() -> some View {
#if os(iOS)
        frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
#else
        contentShape(.rect)
#endif
    }
}

#Preview {
    Form {
        Section("Integrations") {
            IntegrationStatusView(status: .loading(String(localized: "Loading skills...")))
            IntegrationStatusView(status: .information(String(localized: "No search tools loaded.")))
            IntegrationStatusView(status: .available(String(localized: "\(1) of 1 skill enabled.")))
            IntegrationStatusView(status: .discovery(.connection, for: .mcp))
        }
    }
}
