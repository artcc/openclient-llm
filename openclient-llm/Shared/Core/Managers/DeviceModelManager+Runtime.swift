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

        private static let hardwareCapacity: Int = {
            let physical = Int(clamping: ProcessInfo.processInfo.physicalMemory) - 2_147_483_648
            let metal = Int(clamping: metalDevice?.recommendedMaxWorkingSetSize ?? 0)
            return min(physical, metal)
        }()

        private static var peakHeadroom = 0

        static func refreshCapacity() {
#if os(iOS)
            // Sample only on refresh so the displayed window stays in sync with the selectable model.
            // Resident weights already reduce headroom; check actual free memory again before generation.
            peakHeadroom = max(peakHeadroom, Int(clamping: os_proc_available_memory()))
#endif
        }

        static func cacheBudget(bytes: Int64) -> Int {
#if os(iOS)
            let capacity = min(hardwareCapacity, peakHeadroom)
#else
            let capacity = hardwareCapacity
#endif
            let available = max(0, capacity - scratchBytes)
            guard bytes >= 0, bytes <= available / 2 else { return 0 }
            return available - 2 * Int(bytes)
        }

        static func incompatibility(bytes: Int64, coldLoad: Bool? = nil, workingBytes: Int = 0) -> String? {
#if arch(arm64) && !targetEnvironment(simulator) && canImport(MLXLLM)
            guard let device = metalDevice, device.supportsFamily(.apple7) else {
                return String(localized: "This model requires a newer Apple GPU.")
            }
            let budget = cacheBudget(bytes: bytes)
            guard budget > 0, workingBytes <= budget else {
                return String(localized: "This device does not have enough memory for this model.")
            }
            guard ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else {
                return String(localized: "Let the device cool down, then refresh Models.")
            }
            // Only the runtime knows whether the previous weights can be reused or have been evicted.
            guard let coldLoad else { return nil }
            // The transient second copy used during loading is released before the KV cache grows.
            let weights = Int(bytes)
            let peak = coldLoad ? weights + max(weights, workingBytes) : workingBytes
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
