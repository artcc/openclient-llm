//
//  DeviceModelTokenizer.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 14/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import Hub
import Tokenizers

nonisolated enum DeviceModelTokenizer {
    static func supports(in directory: URL) async throws -> Bool {
        // Use the same local-only configuration and strict initializer as AutoTokenizer.from(modelFolder:).
        let files = LanguageModelConfigurationFromHub(modelFolder: directory)
        do {
            guard let config = try await files.tokenizerConfig else { return false }
            let data = try await files.tokenizerData
            try Task.checkCancellation()
            guard hasTemplate(config), safeModel(data.model, config: config),
                  safe(data.preTokenizer, stage: .preTokenizer),
                  safe(data.normalizer, stage: .normalizer),
                  safe(data.postProcessor, stage: .postProcessor),
                  safe(data.decoder, stage: .decoder) else { return false }
            _ = try PreTrainedTokenizer(tokenizerConfig: config, tokenizerData: data)
            return true
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return false
        }
    }

    static func hasTemplate(_ config: Config) -> Bool {
        if let text = config.chatTemplate.string() {
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard let templates = config.chatTemplate.array() else { return false }
        // swift-transformers creates a dictionary with uniqueKeysWithValues at prompt time.
        var names = Set<String>()
        for item in templates {
            guard let name = item["name"].string(), names.insert(name).inserted,
                  let template = item["template"].string(),
                  !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        }
        return names.contains("default")
    }

    // These are trapping preconditions in swift-transformers 1.4, not throwing format checks.
    private static func safeModel(_ model: Config, config: Config) -> Bool {
        let name = config.tokenizerClass.string()?.replacingOccurrences(of: "Fast", with: "")
        switch name {
        case "BertTokenizer", "DistilbertTokenizer", "DistilBertTokenizer":
            return model.vocab.dictionary()?.isEmpty == false
        case "T5Tokenizer", "XLMRobertaTokenizer", "Xlm-RobertaTokenizer":
            guard let vocab = model.vocab.array(), let unknown = model["unkId"].integer(),
                  vocab.indices.contains(unknown) else { return false }
            var tokens = Set<Data>()
            for entry in vocab {
                guard let token = entry[0].string(), tokens.insert(Data(token.utf8)).inserted else { return false }
            }
            return true
        default:
            guard let merges = model.merges.array(), model.vocab.dictionary()?.isEmpty == false else { return false }
            return merges.allSatisfy { merge in
                if let pair = merge.string() { return pair.contains(" ") }
                guard let pair = merge.array(), pair.count == 2 else { return false }
                return pair.allSatisfy { $0.string() != nil }
            }
        }
    }

    private enum Stage {
        case preTokenizer, normalizer, postProcessor, decoder
    }

    // The four SDK factories use fatalError for unknown components and missing sequence members.
    private static func safe(_ config: Config, stage: Stage, depth: Int = 0) -> Bool {
        if config.isNull() { return true }
        guard depth < 32, let type = config.type.string() else { return false }
        if type == "Sequence" {
            let children: [Config]? = switch stage {
            case .preTokenizer: config.pretokenizers.array()
            case .normalizer: config.normalizers.array()
            case .postProcessor: config.processors.array()
            case .decoder: config.decoders.array()
            }
            return children?.allSatisfy { safe($0, stage: stage, depth: depth + 1) } == true
        }
        return safeComponent(type, config: config, stage: stage)
    }

    private static func safeComponent(_ type: String, config: Config, stage: Stage) -> Bool {
        switch (stage, type) {
        case (.preTokenizer, _):
            return ["ByteLevel", "Punctuation", "Digits", "Split", "Whitespace", "WhitespaceSplit",
                    "Metaspace", "BertPreTokenizer"].contains(type)
        case (.normalizer, _):
            return ["Prepend", "Replace", "Lowercase", "NFD", "NFC", "NFKD", "NFKC", "Bert", "BertNormalizer",
                    "Precompiled", "StripAccents", "Strip"].contains(type)
        case (.postProcessor, "TemplateProcessing"):
            return config.single.array() != nil && config.pair.array() != nil
        case (.postProcessor, "BertProcessing"), (.postProcessor, "RobertaProcessing"):
            return [config.sep, config.cls].allSatisfy { token in
                token.array()?.count == 2 && token[0].string() != nil && (token[1].integer() ?? -1) >= 0
            }
        case (.postProcessor, "ByteLevel"): return true
        case (.decoder, "WordPiece"): return config.prefix.string() != nil
        case (.decoder, "Strip"):
            return config.content.string() != nil && (config.start.integer() ?? -1) >= 0
                && (config.stop.integer() ?? -1) >= 0
        case (.decoder, _): return ["ByteLevel", "Replace", "ByteFallback", "Fuse", "Metaspace"].contains(type)
        default: return false
        }
    }
}
