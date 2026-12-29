//
//  HelpViewModelTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class HelpViewModelTests: XCTestCase {
    func test_resetTips_repeatedRequestDuringReset_confirmsOnceAfterCompletion() async {
        let reset = ResetTipsDouble()
        let sut = HelpViewModel(resetFeatureTipsUseCase: reset)
        reset.onReset = { [weak sut] in
            guard let sut else { return XCTFail("Missing help screen") }
            XCTAssertTrue(sut.isResettingTips)
            XCTAssertFalse(sut.didResetTips)
            await sut.resetTips()
        }

        await sut.resetTips()

        XCTAssertEqual(reset.calls, 1)
        XCTAssertFalse(sut.isResettingTips)
        XCTAssertTrue(sut.didResetTips)
    }
}

private final class ResetTipsDouble: ResetFeatureTipsUseCaseProtocol {
    var onReset: (() async -> Void)?
    private(set) var calls = 0

    func execute() async {
        calls += 1
        if calls == 1 { await onReset?() }
    }
}
