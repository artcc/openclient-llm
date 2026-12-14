//
//  MLXGenerationDefaults.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import MLXLMCommon

nonisolated struct MLXGenerationDefaults: Sendable {
    private struct Settings: Decodable {
        let maxNewTokens: Int?
        let maxLength: Int?
        let maxOutputTokens: Int?
        let doSample: Bool?
    }

    private struct Text: Decodable {
        let vocabSize: Int?
        let maxOutputTokens: Int?
    }

    private struct Configuration: Decodable {
        let textConfig: Text?
        let maxOutputTokens: Int?
    }

    private var fallback: GenerationConfigFile?
    private var settings: Settings?
    private var vocabulary: Int?
    private(set) var outputLimit: Int?

    init() {}

    init(configuration: Data, generation: Data?) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let root = try decoder.decode(Configuration.self, from: configuration)
        let text = try root.textConfig ?? decoder.decode(Text.self, from: configuration)
        vocabulary = text.vocabSize
        // MLX reads sampling settings from generation_config.json, but not the generation length defaults.
        // Older checkpoints can supply generation parameters directly in config.json.
        settings = try decoder.decode(Settings.self, from: generation ?? configuration)
        outputLimit = [text.maxOutputTokens, root.maxOutputTokens, settings?.maxOutputTokens].compactMap { $0 }.min()
        if generation == nil {
            fallback = try JSONDecoder().decode(GenerationConfigFile.self, from: configuration)
        }
    }

    func outputTokens(inputTokens: Int) -> Int? {
        if let tokens = settings?.maxNewTokens, tokens > 0 { return tokens }
        guard let length = settings?.maxLength, length > 0 else { return nil }
        return length - inputTokens
    }

    func samplingParameters(_ sampling: GenerationConfigFile?) -> GenerateParameters {
        let engine = GenerateParameters()
        var result = (sampling ?? fallback)?.applyingSamplingDefaults(to: engine) ?? engine
        if !result.temperature.isFinite || result.temperature < 0 { result.temperature = engine.temperature }
        if !(0...1).contains(result.topP) { result.topP = engine.topP }
        if !(0...1).contains(result.minP) { result.minP = engine.minP }
        if result.topK < 0 || result.topK > (vocabulary ?? 0) { result.topK = engine.topK }
        if let penalty = result.repetitionPenalty, !penalty.isFinite || penalty <= 0 {
            result.repetitionPenalty = engine.repetitionPenalty
        }
        if settings?.doSample == false { result.temperature = 0 }
        return result
    }
}
