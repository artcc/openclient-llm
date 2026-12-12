//
//  MockPurchaseTipUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
@testable import openclient_llm

@MainActor
final class MockPurchaseTipUseCase: PurchaseTipUseCaseProtocol {
    // MARK: - Properties

    var productsResult: Result<[TipProduct], Error> = .success([])
    var purchaseResult: Result<TipPurchaseResult, Error> = .success(.success(
        SupporterStatus(requestDate: .now, activeProductID: nil, expirationDate: nil)
    ))
    var restoreResult: Result<SupporterStatus, Error> = .success(
        SupporterStatus(requestDate: .now, activeProductID: nil, expirationDate: nil)
    )
    var purchasedProductId: String?
    var fetchCallCount = 0
    var restoreCallCount = 0

    // MARK: - PurchaseTipUseCaseProtocol

    func fetchProducts() async throws -> [TipProduct] {
        fetchCallCount += 1
        return try productsResult.get()
    }

    func purchase(productId: String) async throws -> TipPurchaseResult {
        purchasedProductId = productId
        return try purchaseResult.get()
    }

    func restorePurchases() async throws -> SupporterStatus {
        restoreCallCount += 1
        return try restoreResult.get()
    }
}
