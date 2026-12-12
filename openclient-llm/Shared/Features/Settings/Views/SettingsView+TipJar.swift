//
//  SettingsView+TipJar.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct SupporterCard: View {
    let plan: SupporterStatus.Plan
    let isDestination: Bool

    private var tint: Color {
        plan == .annual ? .orange : .appAccent
    }

    private var badgeTitle: String {
        switch plan {
        case .monthly: String(localized: "Monthly")
        case .annual: String(localized: "Annual")
        case .unspecified: String(localized: "Active")
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.title2)
                .foregroundStyle(tint.gradient)
                .overlay(alignment: .topTrailing) {
                    if plan == .annual {
                        Image(systemName: "sparkles")
                            .font(.caption.bold())
                            .foregroundStyle(.yellow)
                            .offset(x: 5, y: -6)
                    }
                }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        title
                        Spacer(minLength: 8)
                        badge
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        title
                        badge
                    }
                }
                if isDestination {
                    Text("You help keep OpenClient free and open source.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)

            if isDestination {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(12)
        .background(
            LinearGradient(
                colors: [tint.opacity(0.16), (plan == .annual ? Color.yellow : tint).opacity(0.04)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: .rect(cornerRadius: 16)
        )
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(isDestination
            ? String(localized: "Thank you for your support!")
            : String(localized: "Active subscription"))
            .font(.headline)
    }

    private var badge: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.circle.fill")
                .accessibilityHidden(true)
            Text(badgeTitle)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(tint.opacity(0.18), in: .capsule)
    }
}

#Preview("Supporters") {
    VStack {
        SupporterCard(plan: .monthly, isDestination: true)
        SupporterCard(plan: .annual, isDestination: true)
        SupporterCard(plan: .annual, isDestination: false)
    }
    .padding()
}

#Preview("Compact, dark") {
    SupporterCard(plan: .annual, isDestination: true)
        .frame(width: 280)
        .environment(\.dynamicTypeSize, .accessibility2)
        .preferredColorScheme(.dark)
}
