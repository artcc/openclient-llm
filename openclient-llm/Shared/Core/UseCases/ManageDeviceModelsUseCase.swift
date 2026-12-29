//
//  ManageDeviceModelsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import Foundation

@MainActor
protocol ManageDeviceModelsUseCaseProtocol {
    var entries: [DeviceModelEntry] { get }
    var readyModels: [LLMModel] { get }
    var inventoryError: String? { get }
    var totalBytes: Int64? { get }
    var isResetting: Bool { get }
    var availabilityChanges: AnyPublisher<Void, Never> { get }
    var willReset: AnyPublisher<Void, Never> { get }
    var modelRemovals: AnyPublisher<String, Never> { get }
    func refresh() async
    func perform(_ action: DeviceModelEntry.Action, for entry: DeviceModelEntry)
    func isInUse(_ modelID: String) -> Bool
    func reserve(_ model: LLMModel) -> Bool
    func finishUse(_ modelID: String) async
    func directory(for modelID: String) -> URL?
    func releaseIdleModel() async
    func resetMLXRuntime() async
}

nonisolated protocol DeviceModelRuntimeProtocol: Actor {
    func waitForGeneration() async
    func releaseIdleModel()
    func reset() async
}

extension MLXChatRuntime: DeviceModelRuntimeProtocol {}

@MainActor
struct ManageDeviceModelsUseCase: ManageDeviceModelsUseCaseProtocol {
    private let manager: DeviceModelManagerProtocol
    private let injectedRuntime: (any DeviceModelRuntimeProtocol)?

    // Reading the catalog alone should not initialize MLX or its model store in previews and tests.
    private var runtime: any DeviceModelRuntimeProtocol { injectedRuntime ?? MLXChatRuntime.shared }

    init(
        manager: DeviceModelManagerProtocol = DeviceModelManager.shared,
        runtime: (any DeviceModelRuntimeProtocol)? = nil
    ) {
        self.manager = manager
        injectedRuntime = runtime
    }

    var entries: [DeviceModelEntry] { manager.entries }
    var readyModels: [LLMModel] { manager.readyModels }
    var inventoryError: String? { manager.inventoryError }
    var totalBytes: Int64? { manager.totalBytes }
    var isResetting: Bool { manager.isResetting }

    var availabilityChanges: AnyPublisher<Void, Never> {
        manager.notifications.publisher(for: .deviceModelsDidChange).map { _ in () }.eraseToAnyPublisher()
    }

    var willReset: AnyPublisher<Void, Never> {
        manager.notifications.publisher(for: .deviceModelsWillReset).map { _ in () }.eraseToAnyPublisher()
    }

    var modelRemovals: AnyPublisher<String, Never> {
        manager.modelRemovals.eraseToAnyPublisher()
    }

    func refresh() async { await manager.refresh() }

    func perform(_ action: DeviceModelEntry.Action, for entry: DeviceModelEntry) {
        // Keep the confirmed revision and plan so the manager can reject stale actions.
        _ = manager.send(action, for: entry)
    }

    func isInUse(_ modelID: String) -> Bool { manager.isInUse(modelID) }

    func reserve(_ model: LLMModel) -> Bool {
        readyModels.contains(model) && manager.beginUse(model.id)
    }

    func finishUse(_ modelID: String) async {
        // A cancelled MLX turn may still be using the installation.
        if modelID != LLMModel.appleDeviceID {
            await runtime.waitForGeneration()
        }
        manager.endUse(modelID)
    }

    func directory(for modelID: String) -> URL? { manager.directory(for: modelID) }

    func releaseIdleModel() async { await runtime.releaseIdleModel() }

    func resetMLXRuntime() async { await runtime.reset() }
}
