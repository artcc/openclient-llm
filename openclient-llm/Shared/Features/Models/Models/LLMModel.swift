//
//  LLMModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 30/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import SwiftUI

struct LLMModel: Identifiable, Equatable, Sendable {
    // MARK: - Properties

    private(set) var id: String
    private var deviceName: String?
    let ownedBy: String
    var detectedCapabilities: [Capability]
    var capabilityOverride: [Capability]?
    var provider: Provider
    var mode: Mode
    var providerName: String
    var maxInputTokens: Int?
    var maxOutputTokens: Int?
    var inputCostPerToken: Double?
    var outputCostPerToken: Double?

    // MARK: - Init

    init(
        id: String,
        ownedBy: String = "",
        capabilities: [Capability] = [],
        provider: Provider = .cloud,
        mode: Mode = .chat,
        providerName: String = "",
        maxInputTokens: Int? = nil,
        maxOutputTokens: Int? = nil,
        inputCostPerToken: Double? = nil,
        outputCostPerToken: Double? = nil
    ) {
        self.id = id
        self.ownedBy = ownedBy
        self.detectedCapabilities = capabilities
        self.provider = provider
        self.mode = mode
        self.providerName = providerName
        self.maxInputTokens = maxInputTokens
        self.maxOutputTokens = maxOutputTokens
        self.inputCostPerToken = inputCostPerToken
        self.outputCostPerToken = outputCostPerToken
    }

    nonisolated var capabilities: [Capability] {
        capabilityOverride ?? detectedCapabilities
    }

    var logoImageName: String? {
        switch providerName {
        case "OpenAI": "openai"
        case "Anthropic": "anthropic"
        case "Ollama": "ollama"
        case "Google": "gemini"
        case "DeepSeek": "deepseek"
        case "Kimi", "Moonshot AI": "kimi"
        case "Qwen": "qwen"
        case "vLLM": "vllm"
        case "Mistral": "mistral"
        case "Groq": "groq"
        case "xAI": "xai"
        case "LM Studio": "lmstudio"
        case "Perplexity": "perplexity"
        default: nil
        }
    }
}

// MARK: - Catalog identity

extension LLMModel {
    private nonisolated static let devicePrefix = "openclient:device:"
    nonisolated static let appleDeviceID = devicePrefix + "apple"

    nonisolated static func deviceID(repoID: String) -> String {
        devicePrefix + "mlx:\(repoID)"
    }

    nonisolated static func isDeviceID(_ id: String) -> Bool {
        id.hasPrefix(devicePrefix)
    }

    // Escape the entire family, including server IDs that already look like escaped IDs.
    private nonisolated static func needsServerEscape(_ id: String) -> Bool {
        id.drop(while: { $0 == "~" }).hasPrefix(devicePrefix)
    }

    nonisolated static func serverCatalogID(for wireID: String) -> String {
        needsServerEscape(wireID) ? "~" + wireID : wireID
    }

    nonisolated func asServerCatalogModel() -> Self {
        guard !isOnDevice else { return self }
        var model = self
        model.id = Self.serverCatalogID(for: id)
        return model
    }

    nonisolated static func serverWireID(for catalogID: String) -> String {
        guard catalogID.hasPrefix("~"), needsServerEscape(catalogID) else { return catalogID }
        return String(catalogID.dropFirst())
    }

    // A reserved ID alone (for example, in an imported conversation) never grants an execution route.
    nonisolated var isOnDevice: Bool { deviceName != nil }
    nonisolated var displayName: String { deviceName ?? Self.serverWireID(for: id) }
}

// MARK: - On-device inference

extension LLMModel {
    static func appleDeviceModel(contextSize: Int) -> LLMModel {
        var model = LLMModel(
            id: appleDeviceID, ownedBy: "Apple", capabilities: [.text, .functionCalling],
            provider: .onDevice, providerName: "Apple", maxInputTokens: contextSize
        )
        model.deviceName = String(localized: "Apple Intelligence")
        return model
    }

    static func mlxDeviceModel(
        offer: DeviceModelOffer, contextSize: Int?, maxOutputTokens: Int? = nil, supportsTools: Bool = false
    ) -> LLMModel {
        let declared = Set((offer.capabilities ?? []).compactMap(Capability.init(rawValue:)))
        var capabilities: [Capability] = [.text]
        if declared.contains(.thinking) { capabilities.append(.thinking) }
        if supportsTools && declared.contains(.functionCalling) { capabilities.append(.functionCalling) }
        var model = LLMModel(
            id: deviceID(repoID: offer.repoID), ownedBy: offer.repoID,
            capabilities: capabilities,
            provider: .onDevice, providerName: "MLX", maxInputTokens: contextSize,
            maxOutputTokens: maxOutputTokens
        )
        model.deviceName = offer.name
        return model
    }
}

// MARK: - Image and vision support

extension LLMModel {
    nonisolated var supportsNativeVision: Bool {
        capabilities.contains(.vision)
    }

    nonisolated var supportsNativeImageGeneration: Bool {
        mode == .imageGeneration || capabilities.contains(.imageGeneration)
    }

    nonisolated var isVisionSpecialist: Bool {
        supportsNativeVision && (mode == .chat || mode == .completion || mode == .unknown)
    }

    // Dedicated models use the images endpoint; capable chat models keep the chat transport.
    nonisolated var isImageGenerationSpecialist: Bool {
        mode == .imageGeneration || (
            capabilities.contains(.imageGeneration) && (mode == .chat || mode == .completion || mode == .unknown)
        )
    }
}

// MARK: - Provider

extension LLMModel {
    enum Provider: Equatable, Sendable {
        case local
        case cloud
        case onDevice

        // MARK: - Properties

        var label: String {
            switch self {
            case .local: String(localized: "Local")
            case .cloud: String(localized: "Cloud")
            case .onDevice: String(localized: "On Device")
            }
        }

        var icon: String {
            switch self {
            case .local: "desktopcomputer"
            case .cloud: "cloud"
            case .onDevice: "internaldrive"
            }
        }

        var genericLogoSystemName: String {
            switch self {
            case .local: "cpu.fill"
            case .cloud: "sparkles"
            case .onDevice: "cpu"
            }
        }

        // MARK: - Static

        static func from(_ providerString: String?) -> Provider {
            let localProviders: Set<String> = [
                "ollama", "ollama_chat", "lm_studio", "llamacpp", "hosted_vllm", "vllm"
            ]
            guard let value = providerString?.lowercased() else { return .cloud }
            return localProviders.contains(value) ? .local : .cloud
        }

        static func displayName(from providerString: String?) -> String {
            guard let key = providerString?.lowercased() else { return "" }
            let mapping: [String: String] = [
                "openai": "OpenAI",
                "anthropic": "Anthropic",
                "ollama": "Ollama",
                "vertex_ai": "Google",
                "vertex_ai_beta": "Google",
                "gemini": "Google",
                "deepseek": "DeepSeek",
                "kimi": "Kimi",
                "moonshot": "Moonshot AI",
                "moonshotai": "Moonshot AI",
                "qwen": "Qwen",
                "cohere": "Cohere",
                "mistral": "Mistral",
                "groq": "Groq",
                "ollama_chat": "Ollama",
                "azure": "Azure",
                "azure_ai": "Azure",
                "bedrock": "AWS Bedrock",
                "lm_studio": "LM Studio",
                "llamacpp": "llama.cpp",
                "hosted_vllm": "vLLM",
                "vllm": "vLLM",
                "replicate": "Replicate",
                "huggingface": "Hugging Face",
                "together_ai": "Together AI",
                "fireworks_ai": "Fireworks AI",
                "perplexity": "Perplexity",
                "anyscale": "Anyscale",
                "xai": "xAI"
            ]
            return mapping[key] ?? providerString ?? ""
        }
    }
}

// MARK: - Apple native

extension LLMModel {
    static let appleSpeechRecognition = LLMModel(
        id: "apple-speech-recognition",
        provider: .local,
        mode: .audioTranscription,
        providerName: "Apple"
    )

    var isAppleNative: Bool {
        id == LLMModel.appleSpeechRecognition.id
    }
}

// MARK: - Mode

extension LLMModel {
    enum Mode: String, Equatable, Sendable {
        case chat
        case completion
        case embedding
        case imageGeneration = "image_generation"
        case audioTranscription = "audio_transcription"
        case audioSpeech = "audio_speech"
        case realtime
        case unknown

        // MARK: - Init

        init(rawString: String?) {
            guard let rawString else {
                self = .chat
                return
            }
            self = Mode(rawValue: rawString) ?? .unknown
        }
    }
}

// MARK: - Capability

extension LLMModel {
    enum Capability: String, Equatable, Sendable, CaseIterable {
        case text
        case vision
        case functionCalling
        case parallelFunctionCalling
        case jsonSchema
        case webSearch
        case thinking
        case audioInput
        case imageGeneration

        // MARK: - Properties

        var label: String {
            switch self {
            case .text:
                String(localized: "tag.text")
            case .vision:
                String(localized: "tag.vision")
            case .functionCalling:
                String(localized: "tag.tools")
            case .parallelFunctionCalling:
                String(localized: "tag.parallel.tools")
            case .jsonSchema:
                String(localized: "tag.JSON.mode")
            case .webSearch:
                String(localized: "tag.web.search")
            case .thinking:
                String(localized: "tag.thinking")
            case .audioInput:
                String(localized: "tag.audio")
            case .imageGeneration:
                String(localized: "tag.image.generation")
            }
        }

        var icon: String {
            switch self {
            case .text: "text.bubble"
            case .vision: "eye"
            case .functionCalling: "wrench.and.screwdriver"
            case .parallelFunctionCalling: "square.stack.3d.up"
            case .jsonSchema: "curlybraces"
            case .webSearch: "globe"
            case .thinking: "brain"
            case .audioInput: "waveform"
            case .imageGeneration: "photo.artframe"
            }
        }

        var color: Color {
            switch self {
            case .text: .secondary
            case .vision: .purple
            case .functionCalling: .orange
            case .parallelFunctionCalling: .cyan
            case .jsonSchema: .green
            case .webSearch: .blue
            case .thinking: .indigo
            case .audioInput: .pink
            case .imageGeneration: .mint
            }
        }
    }
}
