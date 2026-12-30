//
//  ManageDeviceModelsUseCaseTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class ManageDeviceModelsUseCaseTests: XCTestCase {
    func test_reserve_staleModelWithSameID_rejectsBeforeStartingUse() {
        let manager = DeviceInventory()
        let sut = ManageDeviceModelsUseCase(manager: manager, runtime: MockDeviceModelRuntime())
        manager.readyModels = [.appleDeviceModel(contextSize: 4_096)]

        XCTAssertFalse(sut.reserve(.appleDeviceModel(contextSize: 8_192)))
        XCTAssertFalse(manager.busy)
    }

    func test_finishUse_cancelledMLXTurn_holdsReservationUntilGenerationStops() async {
        // Given
        let manager = DeviceInventory()
        let model = LLMModel.mlxDeviceModel(offer: .init(
            name: "Synthetic", repoID: "Qwen/Synthetic-MLX-4bit", revision: String(repeating: "a", count: 40)
        ), contextSize: 4_096)
        manager.readyModels = [model]
        let waiting = expectation(description: "Waiting for MLX generation to stop")
        let gate = TestAsyncGate()
        let runtime = MockDeviceModelRuntime {
            waiting.fulfill()
            await gate.wait()
        }
        let sut = ManageDeviceModelsUseCase(manager: manager, runtime: runtime)
        XCTAssertTrue(sut.reserve(model))

        // When
        let finishing = Task { await sut.finishUse(model.id) }
        finishing.cancel()
        await fulfillment(of: [waiting], timeout: 2)
        XCTAssertTrue(sut.isInUse(model.id))
        XCTAssertFalse(sut.reserve(model))
        await gate.open()
        await finishing.value

        // Then
        XCTAssertFalse(sut.isInUse(model.id))
    }

    func test_finishUse_appleModel_releasesWithoutWaitingForMLX() async {
        let manager = DeviceInventory()
        let model = LLMModel.appleDeviceModel(contextSize: 4_096)
        manager.readyModels = [model]
        let runtime = MockDeviceModelRuntime { XCTFail("Apple generation should not wait for MLX") }
        let sut = ManageDeviceModelsUseCase(manager: manager, runtime: runtime)

        XCTAssertTrue(sut.reserve(model))
        await sut.finishUse(model.id)

        XCTAssertFalse(sut.isInUse(model.id))
    }
}
