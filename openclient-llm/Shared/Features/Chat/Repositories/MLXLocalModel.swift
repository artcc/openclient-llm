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
    private let defaults: MLXGenerationDefaults
    private let toolTemplate: MLXToolTemplate?

    nonisolated static func supportsTools(in directory: URL) -> Bool {
        MLXToolTemplate.resolve(in: directory) != nil
    }

    init(directory: URL) async throws {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let names = Set(files.map(\.lastPathComponent))
        guard names.isSuperset(of: ["config.json", "tokenizer.json"]),
              !names.isDisjoint(with: ["tokenizer_config.json", "chat_template.jinja", "chat_template.json"]),
              files.contains(where: { $0.pathExtension == "safetensors" }) else { throw MLXChatError.unavailable }
        for file in files {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  (attributes[.referenceCount] as? NSNumber)?.intValue == 1 else { throw MLXChatError.unavailable }
        }
        let data = try Data(contentsOf: directory.appending(component: "config.json"))
        let generation = names.contains("generation_config.json")
            ? try Data(contentsOf: directory.appending(component: "generation_config.json")) : nil
        defaults = try MLXGenerationDefaults(configuration: data, generation: generation)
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
        return try await container.perform { context in
            try Task.checkCancellation()
            let configuration = context.configuration
            let format: ToolCallFormat?
            if request.isAgent {
                guard let toolTemplate else { throw MLXChatError.unsupportedTools }
                format = try toolTemplate.runtimeFormat(configuration.toolCallFormat)
            } else {
                format = nil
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
            let parameters = try request.generationParameters(
                inputTokens: tokens.count, window: contextWindow,
                defaults: defaults, sampling: configuration.generationConfig
            )
            let handler = MLXGenerationHandler(
                tokenizer: context.tokenizer, prompt: tokens, stopStrings: configuration.effectiveStopStrings,
                reasoning: configuration.reasoningConfig, template: format,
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
}

nonisolated struct MLXGenerationHandler: TokenLoopHandler {
    private let tokenizer: any MLXLMCommon.Tokenizer
    private let template: ToolCallFormat?
    private var pendingTokens: [Int] = []
    private var hasCall = false
    private var decoder: TextToolTokenLoopHandler

    init(
        tokenizer: any MLXLMCommon.Tokenizer,
        prompt: [Int],
        stopStrings: Set<String>,
        reasoning: ReasoningConfig?,
        template: ToolCallFormat?,
        tools: [MLXLMCommon.ToolSpec],
        policy: ToolCallPolicy
    ) {
        self.tokenizer = tokenizer
        self.template = template
        decoder = TextToolTokenLoopHandler(
            tokenizer: tokenizer,
            stopStrings: stopStrings,
            // MLX 3.33's .json promotes unframed JSON even with recovery disabled. The Qwen
            // decoder requires tags; verification below still enforces the selected dialect.
            format: template == .json ? .qwen35 : (template ?? .xmlFunction),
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
        if template != nil { pendingTokens.append(token) }
        return decode(.token(token, logProbabilities), emit: emit)
    }

    mutating func onStopToken(
        _ token: Int,
        logProbabilities: DeferredTokenLogProbabilities?,
        emit: (sending Generation) -> Bool
    ) -> TokenLoopDisposition {
        decode(.stop(token, logProbabilities), emit: emit)
    }

    mutating func onGenerationEnd(emit: (sending Generation) -> Bool) -> TokenLoopDisposition {
        let disposition = decode(.end, emit: emit)
        // A partial next marker can be too short for the SDK to report an incomplete call.
        if let template, hasCall, !pendingTokens.isEmpty,
           !tokenizer.decode(tokenIds: pendingTokens).allSatisfy(\.isWhitespace) {
            return emit(.rejectedToolCall(.init(reason: .incompleteOutput, format: template, rawText: "")))
                ? disposition : .cancelled
        }
        return disposition
    }

    private enum Step {
        case token(Int, DeferredTokenLogProbabilities?)
        case stop(Int, DeferredTokenLogProbabilities?)
        case end

        func process(
            _ decoder: inout TextToolTokenLoopHandler, emit: (sending Generation) -> Bool
        ) -> TokenLoopDisposition {
            switch self {
            case .token(let token, let probabilities):
                decoder.onToken(token, logProbabilities: probabilities, emit: emit)
            case .stop(let token, let probabilities):
                decoder.onStopToken(token, logProbabilities: probabilities, emit: emit)
            case .end:
                decoder.onGenerationEnd(emit: emit)
            }
        }
    }

    private mutating func decode(_ step: Step, emit: (sending Generation) -> Bool) -> TokenLoopDisposition {
        guard let template else { return step.process(&decoder, emit: emit) }
        var consumed = false
        let disposition = step.process(&decoder) { [tokenizer, pendingTokens, hasCall] event in
            guard case .toolCall(let call) = event else { return emit(event) }
            guard !consumed, let verified = MLXToolFrame.verified(
                call, format: template, source: tokenizer.decode(tokenIds: pendingTokens), first: !hasCall
            ) else {
                return emit(.rejectedToolCall(.init(
                    reason: .malformedSyntax, format: template, rawText: ""
                )))
            }
            consumed = true
            return emit(.toolCall(verified))
        }
        if consumed {
            pendingTokens.removeAll(keepingCapacity: true)
            hasCall = true
        }
        return disposition
    }

    func infoEvent(_ info: GenerateCompletionInfo) -> Generation {
        decoder.infoEvent(info)
    }
}
