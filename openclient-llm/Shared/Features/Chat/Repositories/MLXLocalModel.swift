//
//  MLXLocalModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import MLX
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

nonisolated struct MLXLocalModel: MLXChatModel {
    private let container: ModelContainer
    private let contextLimit: Int
    private let toolTemplate: MLXToolTemplate?

    nonisolated static func supportsTools(in directory: URL) -> Bool {
        MLXToolTemplate.resolve(in: directory) != nil
    }

    init(directory: URL) async throws {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let names = Set(files.map(\.lastPathComponent))
        guard names.isSuperset(of: ["config.json", "tokenizer.json", "tokenizer_config.json"]),
              files.contains(where: { $0.pathExtension == "safetensors" }) else { throw MLXChatError.unavailable }
        for file in files {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  (attributes[.referenceCount] as? NSNumber)?.intValue == 1 else { throw MLXChatError.unavailable }
        }
        let data = try Data(contentsOf: directory.appending(component: "config.json"))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let config = try decoder.decode(Configuration.self, from: data)
        guard let limit = config.textConfig?.maxPositionEmbeddings ?? config.maxPositionEmbeddings, limit > 0 else {
            throw MLXChatError.unavailable
        }
        contextLimit = limit
        try Task.checkCancellation()
        toolTemplate = MLXToolTemplate.resolve(in: directory)
        try Task.checkCancellation()
        // The directory overload has no downloader, Hub ID or remote tokenizer source.
        container = try await LLMModelFactory.shared.loadContainer(
            from: directory, using: #huggingFaceTokenizerLoader()
        )
    }

    func generate(
        _ request: MLXChatRequest,
        contextWindow: Int,
        emit: @escaping @Sendable (AgentCompletionEvent) -> Void
    ) async throws -> ChatCompletionResponse {
        let window = min(contextWindow, contextLimit)
        return try await container.perform { context in
            try Task.checkCancellation()
            let configuration = context.configuration
            if request.isAgent, toolTemplate?.accepts(configuration.toolCallFormat) != true {
                throw MLXChatError.unsupportedTools
            }
            let tools = try request.templateTools()
            let strategy = configuration.reasoningConfig?.promptStrategy
            let options = request.isSummary ? try? strategy?.additionalContext(forThinkingEnabled: false) : nil
            let tokens = try context.tokenizer.applyChatTemplate(
                messages: request.templateMessages(),
                tools: tools.isEmpty ? nil : tools,
                additionalContext: options
            )
            try Task.checkCancellation()
            let parameters = try request.generationParameters(inputTokens: tokens.count, window: window)
            let handler = MLXGenerationHandler(
                tokenizer: context.tokenizer, prompt: tokens, stopStrings: configuration.effectiveStopStrings,
                reasoning: configuration.reasoningConfig, template: request.isAgent ? toolTemplate : nil,
                tools: tools, policy: parameters.toolCallPolicy
            )
            try Task.checkCancellation()
            let iterator = try TokenIterator(
                input: LMInput(tokens: MLXArray(tokens)), model: context.model, parameters: parameters
            )
            let (events, worker) = generateLoopTask(
                promptTokenCount: tokens.count,
                modelConfiguration: configuration,
                tokenizer: context.tokenizer,
                iterator: iterator,
                handler: handler
            )
            return try await Self.consume(events, worker: worker, request: request, emit: emit)
        }
    }

    private static func consume(
        _ events: AsyncStream<Generation>,
        worker: Task<Void, Never>,
        request: MLXChatRequest,
        emit: @escaping @Sendable (AgentCompletionEvent) -> Void
    ) async throws -> ChatCompletionResponse {
        try await withTaskCancellationHandler {
            var round = MLXChatRound(request: request)
            do {
                for await event in events {
                    try Task.checkCancellation()
                    try round.append(event, emit: emit)
                }
                await worker.value
                try Task.checkCancellation()
                return try round.completedResponse()
            } catch {
                // Keep the runtime occupied until MLX has synchronized the execution stream.
                worker.cancel()
                await worker.value
                throw error
            }
        } onCancel: {
            worker.cancel()
        }
    }

    private struct TextConfiguration: Decodable {
        let maxPositionEmbeddings: Int
    }

    private struct Configuration: Decodable {
        let maxPositionEmbeddings: Int?
        let textConfig: TextConfiguration?
    }
}

nonisolated struct MLXGenerationHandler: TokenLoopHandler {
    private let tokenizer: any MLXLMCommon.Tokenizer
    private let template: MLXToolTemplate?
    private var pendingTokens: [Int] = []
    private var decoder: TextToolTokenLoopHandler

    init(
        tokenizer: any MLXLMCommon.Tokenizer,
        prompt: [Int],
        stopStrings: Set<String>,
        reasoning: ReasoningConfig?,
        template: MLXToolTemplate?,
        tools: [MLXLMCommon.ToolSpec],
        policy: ToolCallPolicy
    ) {
        self.tokenizer = tokenizer
        self.template = template
        decoder = TextToolTokenLoopHandler(
            tokenizer: tokenizer,
            stopStrings: stopStrings,
            format: template?.decoderFormat ?? .xmlFunction,
            tools: tools,
            toolCallPolicy: policy,
            reasoning: reasoning.map {
                ($0, ReasoningEventEmitter.promptEndsInsideReasoning(
                    promptTokens: prompt, config: $0, tokenizer: tokenizer
                ))
            }
        )
    }

    mutating func onToken(
        _ token: Int,
        logProbabilities: DeferredTokenLogProbabilities?,
        emit: (sending Generation) -> Bool
    ) -> TokenLoopDisposition {
        guard let template else {
            return decoder.onToken(token, logProbabilities: logProbabilities, emit: emit)
        }
        pendingTokens.append(token)
        // Only a structured SDK event can trigger verification. Never search assistant text for a call.
        let tokens = pendingTokens
        var consumed = false
        let disposition = decoder.onToken(token, logProbabilities: logProbabilities) { [tokenizer] event in
            guard case .toolCall(let call) = event else { return emit(event) }
            guard !consumed, template.matches(call, source: tokenizer.decode(tokenIds: tokens)) else {
                return emit(.rejectedToolCall(.init(
                    reason: .malformedSyntax, format: template.decoderFormat, rawText: ""
                )))
            }
            consumed = true
            return emit(event)
        }
        if consumed { pendingTokens.removeAll(keepingCapacity: true) }
        return disposition
    }

    mutating func onStopToken(
        _ token: Int,
        logProbabilities: DeferredTokenLogProbabilities?,
        emit: (sending Generation) -> Bool
    ) -> TokenLoopDisposition {
        decoder.onStopToken(token, logProbabilities: logProbabilities, emit: emit)
    }

    mutating func onGenerationEnd(emit: (sending Generation) -> Bool) -> TokenLoopDisposition {
        decoder.onGenerationEnd { [template] event in
            // MLX may recover a valid inner function at EOS without the required outer closing tag.
            if case .toolCall = event {
                return emit(.rejectedToolCall(.init(
                    reason: .incompleteOutput, format: template?.decoderFormat ?? .xmlFunction, rawText: ""
                )))
            }
            return emit(event)
        }
    }

    func infoEvent(_ info: GenerateCompletionInfo) -> Generation {
        decoder.infoEvent(info)
    }
}
