//
//  TabBarPlacementObserver.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 15/09/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

#if os(iOS)
struct TabBarPlacementObserver: ViewModifier {
    @Environment(\.tabBarPlacement) private var placement
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let onChange: (TabBarPlacement) -> Void

    func body(content: Content) -> some View {
        let wideTabs = UIDevice.current.userInterfaceIdiom == .pad && placement == .topBar
            && horizontalSizeClass == .regular
        content
            .environment(\.tabListLayout, TabListLayout(margin: wideTabs ? 32 : nil))
            .onChange(of: placement, initial: true) { _, placement in
                guard let placement else { return }
                onChange(placement)
            }
    }
}
#endif
