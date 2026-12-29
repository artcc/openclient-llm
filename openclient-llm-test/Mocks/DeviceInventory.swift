//
//  DeviceInventory.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import XCTest
@testable import openclient_llm

@MainActor
final class DeviceInventory: DeviceModelManagerProtocol {
    let notifications = NotificationCenter()
    let modelRemovals = PassthroughSubject<String, Never>()
    var entries: [DeviceModelEntry] = []
    var readyModels: [LLMModel] = []
    var inventoryError: String?
    var totalBytes: Int64?
    var isResetting = false
    var busy = false
    var directoryURL: URL?
    private(set) var refreshCount = 0

    func refresh() async { refreshCount += 1 }

    func send(_ action: DeviceModelEntry.Action, for entry: DeviceModelEntry) -> Task<Void, Never>? {
        XCTFail("Unexpected model transfer")
        return nil
    }

    func isInUse(_ modelID: String) -> Bool { busy }

    func beginUse(_ modelID: String) -> Bool {
        guard !busy else { return false }
        busy = true
        return true
    }

    func endUse(_ modelID: String) { busy = false }
    func directory(for modelID: String) -> URL? { directoryURL }
}

actor MockDeviceModelRuntime: DeviceModelRuntimeProtocol {
    private let onWait: @Sendable () async -> Void
    private(set) var releaseCount = 0
    private var onReset: (@Sendable () -> Void)?

    init(onWait: @escaping @Sendable () async -> Void = {}) {
        self.onWait = onWait
    }

    func waitForGeneration() async { await onWait() }
    func releaseIdleModel() { releaseCount += 1 }
    func observeReset(_ handler: @escaping @Sendable () -> Void) { onReset = handler }
    func reset() { onReset?() }
}
