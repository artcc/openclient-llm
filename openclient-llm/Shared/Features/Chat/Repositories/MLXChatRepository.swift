//
//  MLXChatRepository.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated struct MLXChatRepository: ChatRepositoryProtocol {
    let checksTokenizedPrompt = true
    private let directory: URL
    private let contextWindow: Int
    private let runtime: MLXChatRuntime

    init(directory: URL, contextWindow: Int, runtime: MLXChatRuntime = .shared) {
        self.directory = directory.standardizedFileURL
        self.contextWindow = contextWindow
        self.runtime = runtime
    }

    static func unload(directory: URL) async throws {
        try await MLXChatRuntime.shared.unload(directory: directory.standardizedFileURL)
    }

    static func reset() async {
        await MLXChatRuntime.shared.reset()
    }

    static func releaseIdleModel() async {
        await MLXChatRuntime.shared.releaseIdleModel()
    }

    func sendMessage(
        messages: [ChatMessage],
        model: String,
        parameters: ModelParameters
    ) async throws -> (String, TokenUsage?) {
        let request = MLXChatRequest(messages: messages, parameters: parameters, mode: .summary)
        let response = try await runtime.generate(request, directory: directory, contextWindow: contextWindow)
        guard let choice = response.choices.first, choice.finishReason == "stop", let content = choice.message.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MLXChatError.invalidResponse
        }
        return (content, Self.usage(response))
    }

    func streamMessage(
        messages: [ChatMessage],
        model: String,
        parameters: ModelParameters
    ) -> AsyncThrowingStream<StreamChunk, Error> {
        stream(MLXChatRequest(messages: messages, parameters: parameters, mode: .text)) { event in
            switch event {
            case .token(let text): .token(text)
            case .reasoning(let text): .reasoning(text)
            case .completed(let response): Self.usage(response).map(StreamChunk.usage)
            case .toolCallsDetected: nil
            }
        }
    }

    func agentCompletion(
        messages: [ChatMessage],
        model: String,
        parameters: ModelParameters,
        tools: [ToolDefinition]?
    ) async throws -> ChatCompletionResponse {
        let request = MLXChatRequest(messages: messages, parameters: parameters, mode: .agent(tools ?? []))
        return try await runtime.generate(request, directory: directory, contextWindow: contextWindow)
    }

    func streamAgentCompletion(
        messages: [ChatMessage],
        model: String,
        parameters: ModelParameters,
        tools: [ToolDefinition]?
    ) -> AsyncThrowingStream<AgentCompletionEvent, Error> {
        stream(MLXChatRequest(messages: messages, parameters: parameters, mode: .agent(tools ?? []))) { $0 }
    }

    private func stream<Element: Sendable>(
        _ request: MLXChatRequest,
        transform: @escaping @Sendable (AgentCompletionEvent) -> Element?
    ) -> AsyncThrowingStream<Element, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let response = try await runtime.generate(
                        request, directory: directory, contextWindow: contextWindow
                    ) { event in
                        if let element = transform(event) { continuation.yield(element) }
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

    private static func usage(_ response: ChatCompletionResponse) -> TokenUsage? {
        guard let prompt = response.usage?.promptTokens, let completion = response.usage?.completionTokens,
              let total = response.usage?.totalTokens else { return nil }
        return TokenUsage(promptTokens: prompt, completionTokens: completion, totalTokens: total)
    }
}

nonisolated enum MLXChatError: LocalizedError, Equatable {
    case busy
    case unavailable
    case resourcePressure(String)
    case unsupportedTools
    case unsupportedImage
    case unreadableDocument
    case contextExceeded
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .busy:
            String(localized: "An on-device model is already in use. Wait for it to finish and try again.")
        case .unavailable:
            String(localized: "Could not load the on-device model. Check its installation in Models.")
        case .resourcePressure(let reason):
            reason
        case .unsupportedTools:
            String(localized: "This on-device model does not support tools.")
        case .unsupportedImage:
            String(localized: "This on-device model cannot inspect images directly. Remove the image to continue.")
        case .unreadableDocument:
            String(localized: "Could not read the text of the attached document.")
        case .contextExceeded:
            String(localized: "This conversation exceeds the on-device context limit. Shorten it or start a new chat.")
        case .invalidResponse:
            String(localized: "The on-device model could not complete the response. Please try again.")
        }
    }
}
