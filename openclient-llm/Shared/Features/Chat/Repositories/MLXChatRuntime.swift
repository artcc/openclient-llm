//
//  MLXChatRuntime.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import MLX

nonisolated protocol MLXChatModel: Sendable {
    func generate(
        _ request: MLXChatRequest,
        contextWindow: Int,
        emit: @escaping @Sendable (AgentCompletionEvent) -> Void
    ) async throws -> ChatCompletionResponse
}

actor MLXChatRuntime {
    static let shared = MLXChatRuntime(
        store: .shared,
        clearCache: { Memory.clearCache() },
        load: { try await MLXLocalModel(directory: $0) }
    )

    private let clearCache: @Sendable () -> Void
    private let store: DeviceModelStore?
    private let load: @Sendable (URL) async throws -> any MLXChatModel
    private var resident: (installation: Installation, model: any MLXChatModel)?
    private var active: (path: String, task: Task<ChatCompletionResponse, Error>)?
    private var resetID = UUID()
    private var pressureSource: (any DispatchSourceMemoryPressure)?

    init(
        store: DeviceModelStore? = nil,
        clearCache: @escaping @Sendable () -> Void,
        load: @escaping @Sendable (URL) async throws -> any MLXChatModel
    ) {
        self.store = store
        self.clearCache = clearCache
        self.load = load
    }

    func generate(
        _ request: MLXChatRequest,
        directory: URL,
        contextWindow: Int,
        emit: @escaping @Sendable (AgentCompletionEvent) -> Void = { _ in }
    ) async throws -> ChatCompletionResponse {
        try Task.checkCancellation()
        guard active == nil else { throw MLXChatError.busy }
        observeMemoryPressure()
        let currentID = resetID
        let task = Task {
            try Task.checkCancellation()
            let installation = try await self.installation(at: directory)
            let model = try await self.model(for: installation, directory: directory, window: contextWindow)
            try Task.checkCancellation()
            let response = try await model.generate(request, contextWindow: contextWindow, emit: emit)
            try Task.checkCancellation()
            guard try await installation == self.installation(at: directory) else { throw MLXChatError.unavailable }
            return response
        }
        active = (directory.path, task)
        defer {
            if active?.task == task { active = nil }
        }
        do {
            let response = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            try Task.checkCancellation()
            guard resetID == currentID else { throw CancellationError() }
            return response
        } catch {
            if Task.isCancelled || resetID != currentID || error is CancellationError { throw CancellationError() }
            if let error = error as? AgentStreamError {
                LogManager.warning("MLX rejected an invalid agent round")
                throw error
            }
            if let error = error as? MLXChatError {
                handleFailure(error)
                throw error
            }
            LogManager.error("MLX prompt preparation or generation failed type=\(type(of: error))")
            throw MLXChatError.invalidResponse
        }
    }

    func waitForGeneration() async {
        guard let task = active?.task else { return }
        _ = await task.result
        if active?.task == task { active = nil }
    }

    func unload(directory: URL) throws {
        guard active?.path != directory.path else { throw MLXChatError.busy }
        if resident?.installation.path == directory.path { clearResident() }
    }

    func releaseIdleModel() {
        guard active == nil else { return }
        clearResident()
    }

    func reset() async {
        resetID = UUID()
        pressureSource?.cancel()
        pressureSource = nil
        guard let task = active?.task else {
            clearResident()
            return
        }
        task.cancel()
        resident = nil
        _ = await task.result
        if active?.task == task { active = nil }
        if active == nil, resident == nil { clearCache() }
    }

    private func observeMemoryPressure() {
        guard pressureSource == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global())
        source.setEventHandler { [weak self] in
            Task { await self?.releaseIdleModel() }
        }
        pressureSource = source
        source.activate()
    }

    private func clearResident() {
        guard resident != nil else { return }
        resident = nil
        clearCache()
    }

    private func handleFailure(_ error: MLXChatError) {
        switch error {
        case .unavailable:
            clearResident()
        case .invalidResponse:
            LogManager.error("MLX generation produced an invalid response")
        case .resourcePressure:
            LogManager.warning("MLX generation blocked by resource pressure")
        case .unsupportedTools:
            LogManager.warning("MLX tool template or runtime format unsupported")
        case .contextExceeded, .unsupportedImage, .unreadableDocument, .busy:
            LogManager.warning("MLX generation rejected reason=\(error)")
        }
    }

    private func installation(at directory: URL) async throws -> Installation {
        do {
            let verified = try await store?.verifiedInstallation(at: directory)
            return try Installation(directory: directory, verified: verified)
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw CancellationError() }
            LogManager.error("MLX installation verification failed reason=\(DeviceModelDownloadLog.reason(error))")
            throw MLXChatError.unavailable
        }
    }

    private func model(for installation: Installation, directory: URL, window: Int) async throws -> any MLXChatModel {
        let coldLoad = resident?.installation != installation
        if coldLoad { clearResident() }
        if let verified = installation.verified {
            guard let context = verified.context, window > 0, window <= context.positions else {
                throw MLXChatError.contextExceeded
            }
            if let reason = await DeviceModelManager.Runtime.incompatibility(
                bytes: verified.receipt.plan.totalBytes, coldLoad: coldLoad,
                cacheBytes: window * context.cacheBytesPerToken
            ) {
                throw MLXChatError.resourcePressure(reason)
            }
        }
        try Task.checkCancellation()
        if let resident, resident.installation == installation { return resident.model }
        do {
            LogManager.info("Loading local MLX model")
            let model = try await load(directory)
            try Task.checkCancellation()
            guard try await installation == self.installation(at: directory) else { throw MLXChatError.unavailable }
            try Task.checkCancellation()
            resident = (installation, model)
            LogManager.success("Local MLX model loaded")
            return model
        } catch {
            clearCache()
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            LogManager.error("Could not load local MLX model type=\(type(of: error))")
            throw MLXChatError.unavailable
        }
    }
}

private extension MLXChatRuntime {
    // Installations are published atomically. A replacement at the same path must not reuse the previous weights.
    nonisolated struct Installation: Equatable, Sendable {
        let path: String
        let fileNumber: UInt64
        let created: Date
        let verified: DeviceModelStore.Verified?

        init(directory: URL, verified: DeviceModelStore.Verified?) throws {
            guard directory.isFileURL,
                  let attributes = try? FileManager.default.attributesOfItem(atPath: directory.path),
                  attributes[.type] as? FileAttributeType == .typeDirectory,
                  let number = attributes[.systemFileNumber] as? NSNumber,
                  let date = attributes[.creationDate] as? Date else { throw MLXChatError.unavailable }
            path = directory.path
            self.verified = verified
            fileNumber = number.uint64Value
            created = date
        }
    }
}
