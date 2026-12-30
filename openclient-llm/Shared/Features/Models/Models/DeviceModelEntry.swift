//
//  DeviceModelEntry.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

struct DeviceModelEntry: Identifiable {
    enum Phase: Equatable {
        case available
        case preparing
        case awaitingConfirmation
        case downloading(Int64)
        case verifying
        case pausing
        case paused
        case discarding
        case installed
        case removing
        case failed(String)
    }

    enum Action {
        case prepare
        case install
        case pause
        case discard
        case remove
    }

    let model: LLMModel
    let offer: DeviceModelOffer?
    let plan: DeviceModelPlan?
    let installation: DeviceModelInstallation?
    let phase: Phase
    let unavailableReason: String?

    var id: String { model.id }
    var declaredContext: DeviceModelContext? { installation == nil ? plan?.context : installation?.context }
    var isReady: Bool {
        guard unavailableReason == nil else { return false }
        if case .failed = phase { return installation != nil }
        return phase == .installed
    }
}
