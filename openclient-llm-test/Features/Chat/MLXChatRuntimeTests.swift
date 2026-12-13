//
//  MLXChatRuntimeTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class MLXChatRuntimeTests: XCTestCase {
    func test_reset_duringGeneration_rejectsConcurrentUseAndCancelsBeforeReturning() async throws {
        let started = expectation(description: "Generation started")
        let (gate, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let blocked = SyntheticModel {
            started.fulfill()
            for await _ in gate { break }
            try Task.checkCancellation()
        }
        let runtime = MLXChatRuntime(clearCache: {}, load: { _ in blocked })
        let directory = URL.temporaryDirectory
        let request = MLXChatRequest(messages: [], parameters: .default, mode: .text)
        let task = Task { try await runtime.generate(request, directory: directory, contextWindow: 4_096) }
        await fulfillment(of: [started], timeout: 2)

        do {
            try await runtime.unload(directory: directory)
            XCTFail("Unloaded active model")
        } catch {
            XCTAssertEqual(error as? MLXChatError, .busy)
        }
        do {
            _ = try await runtime.generate(request, directory: directory, contextWindow: 4_096)
            XCTFail("Accepted overlapping generation")
        } catch {
            XCTAssertEqual(error as? MLXChatError, .busy)
        }
        await runtime.reset()
        do {
            _ = try await task.value
            XCTFail("Published a cancelled generation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        try await runtime.unload(directory: directory)
    }

    func test_generate_cachedModelWithRemovedDirectory_failsLocallyInsteadOfReusingWeights() async throws {
        let directory = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let runtime = MLXChatRuntime(clearCache: {}, load: { _ in SyntheticModel {} })
        let request = MLXChatRequest(messages: [], parameters: .default, mode: .text)
        _ = try await runtime.generate(request, directory: directory, contextWindow: 4_096)
        try FileManager.default.removeItem(at: directory)

        do {
            _ = try await runtime.generate(request, directory: directory, contextWindow: 4_096)
            XCTFail("Returned a response from a removed installation")
        } catch {
            XCTAssertEqual(error as? MLXChatError, .unavailable)
        }
    }

    func test_waitForGeneration_cancelledStream_keepsReservationUntilWorkerStops() async throws {
        let started = expectation(description: "Worker started")
        let cancelled = expectation(description: "Worker received cancellation")
        let (gate, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let cleanup = Task { for await _ in gate { break } }
        let model = SyntheticModel {
            try await withTaskCancellationHandler {
                started.fulfill()
                await cleanup.value
                try Task.checkCancellation()
            } onCancel: {
                cancelled.fulfill()
            }
        }
        let runtime = MLXChatRuntime(clearCache: {}, load: { _ in model })
        let directory = URL.temporaryDirectory
        let request = MLXChatRequest(messages: [], parameters: .default, mode: .text)
        let task = Task { try await runtime.generate(request, directory: directory, contextWindow: 4_096) }
        await fulfillment(of: [started], timeout: 2)

        task.cancel()
        await fulfillment(of: [cancelled], timeout: 2)
        let draining = Task { await runtime.waitForGeneration() }
        do {
            try await runtime.unload(directory: directory)
            XCTFail("Unloaded weights while the worker was still using them")
        } catch MLXChatError.busy {}
        continuation.finish()
        await draining.value
        try await runtime.unload(directory: directory)
        do {
            _ = try await task.value
            XCTFail("Published a cancelled response")
        } catch is CancellationError {}
    }

    private nonisolated struct SyntheticModel: MLXChatModel {
        let run: @Sendable () async throws -> Void

        func generate(
            _ request: MLXChatRequest,
            contextWindow: Int,
            emit: @escaping @Sendable (AgentCompletionEvent) -> Void
        ) async throws -> ChatCompletionResponse {
            try await run()
            return ChatCompletionResponse(id: "test", choices: [], usage: nil)
        }
    }
}
