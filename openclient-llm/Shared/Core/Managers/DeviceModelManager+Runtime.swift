//
//  DeviceModelManager+Runtime.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import Metal
#if os(iOS)
import os
#endif

extension DeviceModelManager {
    @MainActor
    struct Runtime {
        let appleStatus: @MainActor () -> (reason: String?, contextSize: Int)
        let mlxUnavailableReason: @MainActor (Int64) -> String?
        let unload: @MainActor (URL) async throws -> Void
        let reset: @MainActor () async -> Void

        static let live = Runtime(
            appleStatus: { (AppleModelStatus.unavailableReason, AppleModelStatus.contextSize) },
            mlxUnavailableReason: { incompatibility(bytes: $0) },
            unload: { try await MLXChatRepository.unload(directory: $0) },
            reset: { await MLXChatRepository.reset() }
        )

        static let mlxContextSize = DeviceModelPlan.contextSize
        private static let metalDevice = MTLCreateSystemDefaultDevice()

        static func incompatibility(bytes: Int64, coldLoad: Bool? = nil) -> String? {
#if arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
            guard let device = metalDevice, device.supportsFamily(.apple7) else {
                return String(localized: "This model requires a newer Apple GPU.")
            }
            // Budget for loading and resident weights, the bounded KV cache, prefill and Metal scratch space.
            let overhead = UInt64(DeviceModelPlan.cacheBudget) + 768 * 1_048_576
            let required = 2 * UInt64(clamping: bytes) + overhead
            guard device.recommendedMaxWorkingSetSize >= required,
                  ProcessInfo.processInfo.physicalMemory >= required + 2_147_483_648 else {
                return String(localized: "This device does not have enough memory for this model.")
            }
            guard ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else {
                return String(localized: "Let the device cool down, then refresh Models.")
            }
            // Only the runtime knows whether the previous weights can be reused or have been evicted.
            guard let coldLoad else { return nil }
            let headroom = coldLoad ? required : overhead
#if os(iOS)
            let available = UInt64(os_proc_available_memory())
#else
            let available = device.recommendedMaxWorkingSetSize - min(
                device.recommendedMaxWorkingSetSize, UInt64(device.currentAllocatedSize)
            )
#endif
            guard available >= headroom else {
                return String(localized: "Memory is low. Close other apps and refresh Models.")
            }
            return nil
#else
            return String(localized: "MLX requires a physical device with Apple silicon.")
#endif
        }
    }
}
