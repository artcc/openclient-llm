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
        let mlxCacheBudget: @MainActor (Int64) -> Int
        let unload: @MainActor (URL) async throws -> Void
        let reset: @MainActor () async -> Void

        static let live = Runtime(
            appleStatus: { (AppleModelStatus.unavailableReason, AppleModelStatus.contextSize) },
            mlxUnavailableReason: { incompatibility(bytes: $0) },
            mlxCacheBudget: { cacheBudget(bytes: $0) },
            unload: { try await MLXChatRepository.unload(directory: $0) },
            reset: { await MLXChatRepository.reset() }
        )

        private static let metalDevice = MTLCreateSystemDefaultDevice()
        private static let scratchBytes = 768 * 1_048_576

        // Keep the advertised window stable across turns, including when MLX already holds the weights.
        // Recheck actual headroom before every generation, independently of this capacity estimate.
        private static let capacity: Int = {
            let physical = Int(clamping: ProcessInfo.processInfo.physicalMemory) - 2_147_483_648
            let metal = Int(clamping: metalDevice?.recommendedMaxWorkingSetSize ?? 0)
#if os(iOS)
            return min(physical, metal, Int(clamping: os_proc_available_memory()))
#else
            return min(physical, metal)
#endif
        }()

        static func cacheBudget(bytes: Int64) -> Int {
            max(0, capacity - 2 * Int(bytes) - scratchBytes)
        }

        static func incompatibility(bytes: Int64, coldLoad: Bool? = nil, cacheBytes: Int = 0) -> String? {
#if arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
            guard let device = metalDevice, device.supportsFamily(.apple7) else {
                return String(localized: "This model requires a newer Apple GPU.")
            }
            let budget = cacheBudget(bytes: bytes)
            guard budget > 0, cacheBytes <= budget else {
                return String(localized: "This device does not have enough memory for this model.")
            }
            guard ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else {
                return String(localized: "Let the device cool down, then refresh Models.")
            }
            // Only the runtime knows whether the previous weights can be reused or have been evicted.
            guard let coldLoad else { return nil }
            // The transient second copy used during loading is released before the KV cache grows.
            let weights = Int(bytes)
            let peak = coldLoad ? weights + max(weights, cacheBytes) : cacheBytes
            let headroom = UInt64(peak + scratchBytes)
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
