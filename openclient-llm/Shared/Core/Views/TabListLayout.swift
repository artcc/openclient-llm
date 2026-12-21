//
//  TabListLayout.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct TabListLayout: Equatable {
    let margin: CGFloat?

    var maximumWidth: CGFloat { margin == nil ? 900 : .infinity }

    var conversationRowInsets: EdgeInsets {
        // The row button already adds 12 points on each side.
        let inset = margin.map { $0 - 12 } ?? 2
        return EdgeInsets(top: 4, leading: inset, bottom: 4, trailing: inset)
    }
}

extension EnvironmentValues {
    @Entry var tabListLayout = TabListLayout(margin: nil)
}
