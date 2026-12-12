//
//  AppLogoImage.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 26/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct AppLogoImage: View {
    var body: some View {
        Image(.launchWink)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

#Preview {
    AppLogoImage()
        .frame(width: 144, height: 144)
}
