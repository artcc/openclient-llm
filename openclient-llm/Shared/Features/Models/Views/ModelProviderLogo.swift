//
//  ModelProviderLogo.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct ModelProviderLogo: View {
    let model: LLMModel

    var body: some View {
        Group {
            if let imageName = model.logoImageName {
                Image(imageName)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color.primary)
            } else {
                Image(systemName: model.provider.genericLogoSystemName)
                    .resizable()
                    .scaledToFit()
                    .padding(6)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 32, height: 32)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}

#Preview("Provider logos") {
    let providers = [
        "OpenAI", "Anthropic", "Google", "DeepSeek", "Kimi", "Qwen", "Ollama",
        "vLLM", "Mistral", "Groq", "xAI", "LM Studio", "Perplexity"
    ]
    VStack(spacing: 0) {
        ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(32)), count: 7), spacing: 12) {
                ForEach(providers, id: \.self) { provider in
                    ModelProviderLogo(model: LLMModel(id: provider, providerName: provider))
                }
            }
            .padding()
            .background(.background)
            .environment(\.colorScheme, scheme)
        }
    }
}
