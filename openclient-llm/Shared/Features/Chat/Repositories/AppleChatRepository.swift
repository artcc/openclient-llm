//
//  AppleChatRepository.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import FoundationModels

nonisolated struct AppleChatRepository: ChatRepositoryProtocol {
    private let contextWindow: Int
    private let engine: any AppleChatEngine

    init(contextWindow: Int, engine: any AppleChatEngine = AppleSystemEngine()) {
        self.contextWindow = contextWindow
        self.engine = engine
    }

    func sendMessage(
        messages: [ChatMessage],
        model: String,
        parameters: ModelParameters
    ) async throws -> (String, TokenUsage?) {
        let response = try await generate(messages: messages, parameters: parameters, mode: .summary)
        guard let content = response.choices.first?.message.content else { throw AppleChatError.invalidResponse }
        return (content, Self.usage(response))
    }

    func streamMessage(
        messages: [ChatMessage],
        model: String,
        parameters: ModelParameters
    ) -> AsyncThrowingStream<StreamChunk, Error> {
        stream(messages: messages, parameters: parameters, mode: .text) { event in
            switch event {
            case .token(let token): .token(token)
            case .completed(let response): Self.usage(response).map(StreamChunk.usage)
            case .reasoning, .toolCallsDetected: nil
            }
        }
    }

    func agentCompletion(
        messages: [ChatMessage],
        model: String,
        parameters: ModelParameters,
        tools: [ToolDefinition]?
    ) async throws -> ChatCompletionResponse {
        try await generate(messages: messages, parameters: parameters, mode: .agent(tools ?? []))
    }

    func streamAgentCompletion(
        messages: [ChatMessage],
        model: String,
        parameters: ModelParameters,
        tools: [ToolDefinition]?
    ) -> AsyncThrowingStream<AgentCompletionEvent, Error> {
        stream(messages: messages, parameters: parameters, mode: .agent(tools ?? [])) { $0 }
    }
}

// MARK: - Generation

private nonisolated extension AppleChatRepository {
    func stream<Element: Sendable>(
        messages: [ChatMessage],
        parameters: ModelParameters,
        mode: AppleChatRequest.Mode,
        transform: @escaping @Sendable (AgentCompletionEvent) -> Element?
    ) -> AsyncThrowingStream<Element, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let response = try await generate(messages: messages, parameters: parameters, mode: mode) { event in
                        if let element = transform(event), case .terminated = continuation.yield(element) {
                            throw CancellationError()
                        }
                    }
                    try Task.checkCancellation()
                    if let terminal = transform(.completed(response)) { continuation.yield(terminal) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    @concurrent
    func generate(
        messages: [ChatMessage],
        parameters: ModelParameters,
        mode: AppleChatRequest.Mode,
        emit: @Sendable (AgentCompletionEvent) throws -> Void = { _ in }
    ) async throws -> ChatCompletionResponse {
        do {
            try Task.checkCancellation()
            let window = try min(contextWindow, engine.availableContextSize)
            let request = try AppleChatRequest(messages: messages, mode: mode)
            try Task.checkCancellation()
            let input = try await engine.tokenCount(for: request.entries)
            try Task.checkCancellation()
            let options = try generationOptions(parameters, input: input, window: window)
            var round = AppleChatRound(decision: request.decision)
            let (final, usage) = try await engine.generate(request, options: options) { snapshot in
                if case .summary = mode {
                    try Task.checkCancellation()
                    return
                }
                try round.receive(snapshot, emit: emit)
            }
            let response = try round.completion(final, usage: usage, emit: emit)
            try Task.checkCancellation()
            if case .agent = mode { return response }
            guard let content = response.choices.first?.message.content,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AppleChatError.invalidResponse
            }
            return response
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            let failure = AppleChatError.sanitized(error)
            LogManager.error("Apple model generation failed reason=\(failure)")
            throw failure
        }
    }

    static func usage(_ response: ChatCompletionResponse) -> TokenUsage? {
        guard let prompt = response.usage?.promptTokens, let completion = response.usage?.completionTokens,
              let total = response.usage?.totalTokens else { return nil }
        return TokenUsage(promptTokens: prompt, completionTokens: completion, totalTokens: total)
    }

    func generationOptions(_ parameters: ModelParameters, input: Int, window: Int) throws -> GenerationOptions {
        guard window > 0, input >= 0, input < window,
              input <= ContextWindowBuilder().usableInputTokens(for: window) else {
            throw AppleChatError.contextExceeded
        }
        let output = min(parameters.maxTokens ?? window, window - input)
        guard output > 0 else { throw AppleChatError.contextExceeded }
        let temperature = parameters.temperature.map { min(1, max(0, $0)) }
        let sampling = parameters.topP.map {
            GenerationOptions.SamplingMode.random(probabilityThreshold: min(1, max(0, $0)))
        }
        #if compiler(>=6.4)
        return GenerationOptions(samplingMode: sampling, temperature: temperature, maximumResponseTokens: output)
        #else
        return GenerationOptions(sampling: sampling, temperature: temperature, maximumResponseTokens: output)
        #endif
    }
}

// MARK: - Foundation Models

nonisolated protocol AppleChatEngine: Sendable {
    var availableContextSize: Int { get throws }
    func tokenCount(for entries: [Transcript.Entry]) async throws -> Int
    func generate(
        _ request: AppleChatRequest,
        options: GenerationOptions,
        onSnapshot: (GeneratedContent) throws -> Void
    ) async throws -> (GeneratedContent, TokenUsage?)
}

private nonisolated struct AppleSystemEngine: AppleChatEngine {
    private let model = SystemLanguageModel.default

    var availableContextSize: Int {
        get throws {
            if let error = AppleChatError.unavailability(of: model) { throw error }
            return model.contextSize
        }
    }

    func tokenCount(for entries: [Transcript.Entry]) async throws -> Int {
        try await model.tokenCount(for: entries)
    }

    func generate(
        _ request: AppleChatRequest,
        options: GenerationOptions,
        onSnapshot: (GeneratedContent) throws -> Void
    ) async throws -> (GeneratedContent, TokenUsage?) {
        if let error = AppleChatError.unavailability(of: model) { throw error }
        let session = LanguageModelSession(model: model, tools: [], transcript: Transcript(entries: request.history))
        try Task.checkCancellation()
        if let decision = request.decision {
            let stream = session.streamResponse(to: request.prompt, schema: decision.schema, options: options)
            for try await snapshot in stream {
                try onSnapshot(snapshot.rawContent)
            }
            try Task.checkCancellation()
            let response = try await stream.collect()
            return (response.content, usage(response))
        }
        let stream = session.streamResponse(to: request.prompt, options: options)
        for try await snapshot in stream {
            try onSnapshot(GeneratedContent(snapshot.content))
        }
        try Task.checkCancellation()
        let response = try await stream.collect()
        return (GeneratedContent(response.content), usage(response))
    }

    private func usage<Content: Generable>(_ response: LanguageModelSession.Response<Content>) -> TokenUsage? {
        #if compiler(>=6.4)
        if #available(iOS 27, macOS 27, *), response.usage.totalTokenCount > 0 {
            return TokenUsage(
                promptTokens: response.usage.input.totalTokenCount,
                completionTokens: response.usage.output.totalTokenCount,
                totalTokens: response.usage.totalTokenCount
            )
        }
        #endif
        return nil
    }
}
