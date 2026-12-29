//
//  TipJarViewModelTests.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class TipJarViewModelTests: XCTestCase {
    // MARK: - Properties

    private var sut: TipJarViewModel!
    private var mockUseCase: MockPurchaseTipUseCase!

    // MARK: - Setup

    override func setUp() async throws {
        try await super.setUp()

        mockUseCase = MockPurchaseTipUseCase()
        let supporter = SupporterViewModel()
        supporter.apply(SupporterStatus(requestDate: .distantPast, activeProductID: nil, expirationDate: nil))
        sut = TipJarViewModel(supporter: supporter, purchaseTipUseCase: mockUseCase)
    }

    override func tearDown() async throws {
        sut = nil
        mockUseCase = nil
        try await super.tearDown()
    }

    // MARK: - Tests — Init

    func test_init_defaultState_isLoading() {
        XCTAssertEqual(sut.state, .loading)
    }

    // MARK: - Tests — viewAppeared

    func test_send_viewAppeared_withEmptyProducts_loadsEmptyState() async {
        // Given
        mockUseCase.productsResult = .success([])

        // When
        sut.send(.viewAppeared)
        await sut.operation?.value

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.products.isEmpty)
        XCTAssertFalse(loadedState.isPurchasing)
        XCTAssertFalse(loadedState.isRestoring)
        XCTAssertFalse(loadedState.showThankYou)
        XCTAssertFalse(loadedState.showRestoreConfirmation)
    }

    func test_send_viewAppeared_withProducts_loadsProducts() async {
        // Given
        let products = makeTipProducts()
        mockUseCase.productsResult = .success(products)

        // When
        sut.send(.viewAppeared)
        sut.send(.viewAppeared)
        await sut.operation?.value

        // Then
        XCTAssertEqual(mockUseCase.fetchCallCount, 1)
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.products.count, 2)
        XCTAssertEqual(loadedState.products.first?.id, "com.artcc.openclient.tip.small")
    }

    func test_send_viewAppeared_withSubscriptions_preservesProductKinds() async {
        // Given
        mockUseCase.productsResult = .success(makeSubscriptionProducts())

        // When
        sut.send(.viewAppeared)
        await sut.operation?.value

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(loadedState.products.map(\.kind), [.monthlySubscription, .annualSubscription])
    }

    func test_send_viewAppeared_onFetchError_stillAllowsRestoration() async {
        // Given
        mockUseCase.productsResult = .failure(NSError(domain: "test", code: -1))

        // When
        sut.send(.viewAppeared)
        await sut.operation?.value
        sut.send(.restorePurchasesTapped)
        await sut.operation?.value

        // Then
        guard case .loaded(let state) = sut.state else { return XCTFail("Expected recovery options") }
        XCTAssertTrue(state.products.isEmpty)
        XCTAssertTrue(state.showRestoreConfirmation)
        XCTAssertEqual(mockUseCase.restoreCallCount, 1)
    }

    // MARK: - Tests — productTapped

    func test_send_productTapped_onSuccess_showsThankYou() async {
        // Given
        let products = makeTipProducts()
        mockUseCase.productsResult = .success(products)
        sut.send(.viewAppeared)
        await sut.operation?.value

        // When
        sut.send(.productTapped(id: "com.artcc.openclient.tip.small"))
        await sut.operation?.value

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.showThankYou)
        XCTAssertNil(sut.supporter.plan)
        XCTAssertFalse(loadedState.isPurchasing)
        XCTAssertEqual(mockUseCase.purchasedProductId, "com.artcc.openclient.tip.small")
    }

    func test_send_productTapped_withAnnualSubscription_purchasesSubscription() async {
        // Given
        let productID = "com.artcc.openclient.support.annual"
        mockUseCase.productsResult = .success(makeSubscriptionProducts())
        mockUseCase.purchaseResult = .success(.success(
            SupporterStatus(requestDate: .now, activeProductID: productID, expirationDate: .distantFuture)
        ))
        sut.send(.viewAppeared)
        await sut.operation?.value

        // When
        sut.send(.productTapped(id: productID))
        await sut.operation?.value

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertTrue(loadedState.showThankYou)
        XCTAssertEqual(mockUseCase.purchasedProductId, productID)
        XCTAssertEqual(sut.supporter.plan, .annual)
    }

    func test_send_productTapped_onCancelled_doesNotShowThankYou() async {
        // Given
        let products = makeTipProducts()
        mockUseCase.productsResult = .success(products)
        mockUseCase.purchaseResult = .success(.cancelled)
        sut.send(.viewAppeared)
        await sut.operation?.value

        // When
        sut.send(.productTapped(id: "com.artcc.openclient.tip.small"))
        await sut.operation?.value

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.showThankYou)
        XCTAssertFalse(loadedState.isPurchasing)
    }

    func test_send_productTapped_onPurchaseError_clearsIsPurchasing() async {
        // Given
        let products = makeTipProducts()
        mockUseCase.productsResult = .success(products)
        mockUseCase.purchaseResult = .failure(URLError(.notConnectedToInternet))
        sut.send(.viewAppeared)
        await sut.operation?.value

        // When
        sut.send(.productTapped(id: "com.artcc.openclient.tip.small"))
        await sut.operation?.value

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.isPurchasing)
        XCTAssertFalse(loadedState.showThankYou)
    }

    // MARK: - Tests — restorePurchasesTapped

    func test_send_restoreVerifiedOnlyOnDevice_keepsPlanWithoutConfirmingSyncUntilRetry() async {
        var status = SupporterStatus(
            requestDate: .now, activeProductID: "com.artcc.openclient.support.monthly",
            expirationDate: .distantFuture, isOffline: true
        )
        mockUseCase.restoreResult = .success(status)
        sut.send(.viewAppeared)
        await sut.operation?.value

        sut.send(.restorePurchasesTapped)
        await sut.operation?.value

        guard case .loaded(let offline) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertEqual(sut.supporter.plan, .monthly)
        XCTAssertFalse(offline.isProcessing)
        XCTAssertFalse(offline.showRestoreConfirmation)
        XCTAssertTrue(offline.restoreFailed)

        status.isOffline = false
        mockUseCase.restoreResult = .success(status)
        sut.send(.restorePurchasesTapped)
        await sut.operation?.value

        guard case .loaded(let online) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertFalse(online.restoreFailed)
        XCTAssertTrue(online.showRestoreConfirmation)
    }

    func test_send_restorePurchasesTapped_onSuccess_showsConfirmation() async {
        // Given
        mockUseCase.productsResult = .success(makeSubscriptionProducts())
        mockUseCase.restoreResult = .success(SupporterStatus(
            requestDate: .now,
            activeProductID: "com.artcc.openclient.support.monthly",
            expirationDate: .distantFuture
        ))
        sut.send(.viewAppeared)
        await sut.operation?.value

        // When
        sut.send(.restorePurchasesTapped)
        sut.send(.productTapped(id: "com.artcc.openclient.support.monthly"))
        await sut.operation?.value

        // Then
        XCTAssertNil(mockUseCase.purchasedProductId)
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertEqual(mockUseCase.restoreCallCount, 1)
        XCTAssertFalse(loadedState.isRestoring)
        XCTAssertTrue(loadedState.showRestoreConfirmation)
        XCTAssertEqual(sut.supporter.plan, .monthly)
        XCTAssertFalse(loadedState.showThankYou)
    }

    func test_send_restorePurchasesTapped_onError_clearsIsRestoring() async {
        // Given
        mockUseCase.productsResult = .success(makeSubscriptionProducts())
        mockUseCase.restoreResult = .failure(URLError(.notConnectedToInternet))
        sut.send(.viewAppeared)
        await sut.operation?.value

        // When
        sut.send(.restorePurchasesTapped)
        await sut.operation?.value

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.isRestoring)
        XCTAssertFalse(loadedState.showRestoreConfirmation)
        XCTAssertTrue(loadedState.restoreFailed)
    }

    func test_send_restoreConfirmationDismissed_hidesConfirmation() async {
        // Given
        mockUseCase.productsResult = .success(makeSubscriptionProducts())
        sut.send(.viewAppeared)
        await sut.operation?.value
        sut.send(.restorePurchasesTapped)
        await sut.operation?.value

        // When
        sut.send(.restoreConfirmationDismissed)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.showRestoreConfirmation)
    }

    // MARK: - Tests — thankYouDismissed

    func test_send_thankYouDismissed_hidesThankYou() async {
        // Given
        let products = makeTipProducts()
        mockUseCase.productsResult = .success(products)
        sut.send(.viewAppeared)
        await sut.operation?.value
        sut.send(.productTapped(id: "com.artcc.openclient.tip.small"))
        await sut.operation?.value

        // When
        sut.send(.thankYouDismissed)

        // Then
        guard case .loaded(let loadedState) = sut.state else {
            XCTFail("Expected loaded state")
            return
        }
        XCTAssertFalse(loadedState.showThankYou)
    }
}

// MARK: - Supporters

extension TipJarViewModelTests {
    func test_send_entitlementActivatedAfterTap_doesNotStartAnotherPurchase() async {
        mockUseCase.productsResult = .success(makeSubscriptionProducts())
        sut.send(.viewAppeared)
        await sut.operation?.value

        sut.send(.productTapped(id: "com.artcc.openclient.support.monthly"))
        sut.supporter.apply(SupporterStatus(
            requestDate: .now,
            activeProductID: "com.artcc.openclient.support.annual",
            expirationDate: .distantFuture
        ))
        await sut.operation?.value

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertFalse(state.isProcessing)
        XCTAssertNil(mockUseCase.purchasedProductId)
        XCTAssertEqual(sut.supporter.plan, .annual)
    }

    func test_send_unverifiedSubscription_blocksSubscriptionPurchaseButAllowsRestoration() async {
        let useCase = MockManageSupporterUseCase { _ in throw URLError(.notConnectedToInternet) }
        let supporter = SupporterViewModel(manageSupporterUseCase: useCase)
        sut = TipJarViewModel(supporter: supporter, purchaseTipUseCase: mockUseCase)
        mockUseCase.productsResult = .success(makeSubscriptionProducts())
        sut.send(.viewAppeared)
        await sut.operation?.value

        sut.send(.productTapped(id: "com.artcc.openclient.support.monthly"))
        await sut.operation?.value
        XCTAssertNil(mockUseCase.purchasedProductId)

        await supporter.refresh()
        XCTAssertEqual(supporter.state, .unavailable)
        sut.send(.productTapped(id: "com.artcc.openclient.support.annual"))
        await sut.operation?.value
        XCTAssertNil(mockUseCase.purchasedProductId)

        sut.send(.restorePurchasesTapped)
        await sut.operation?.value
        XCTAssertEqual(mockUseCase.restoreCallCount, 1)
        XCTAssertEqual(supporter.state, .inactive)
    }

    func test_send_activeSubscriber_blocksAnotherSubscriptionButAcceptsTips() async {
        let active = SupporterStatus(
            requestDate: .now,
            activeProductID: "com.artcc.openclient.support.monthly",
            expirationDate: .distantFuture
        )
        sut.supporter.apply(active)
        mockUseCase.purchaseResult = .success(.success(active))
        mockUseCase.productsResult = .success(makeSubscriptionProducts() + makeTipProducts())
        sut.send(.viewAppeared)
        await sut.operation?.value

        for product in makeSubscriptionProducts() {
            sut.send(.productTapped(id: product.id))
            await sut.operation?.value
            XCTAssertNil(mockUseCase.purchasedProductId)
        }

        sut.send(.productTapped(id: "com.artcc.openclient.tip.small"))
        await sut.operation?.value
        XCTAssertEqual(mockUseCase.purchasedProductId, "com.artcc.openclient.tip.small")
        XCTAssertEqual(sut.supporter.plan, .monthly)
    }

    func test_send_pendingSubscription_doesNotShowThankYouOrActivateSupport() async {
        mockUseCase.productsResult = .success(makeSubscriptionProducts())
        mockUseCase.purchaseResult = .success(.pending)
        sut.send(.viewAppeared)
        await sut.operation?.value

        sut.send(.productTapped(id: "com.artcc.openclient.support.annual"))
        await sut.operation?.value

        guard case .loaded(let state) = sut.state else { return XCTFail("Expected loaded state") }
        XCTAssertNotNil(mockUseCase.purchasedProductId)
        XCTAssertFalse(state.isProcessing)
        XCTAssertFalse(state.showThankYou)
        XCTAssertNil(sut.supporter.plan)
    }
}

// MARK: - Helpers

private extension TipJarViewModelTests {
    func makeTipProducts() -> [TipProduct] {
        [
            TipProduct(
                id: "com.artcc.openclient.tip.small",
                displayName: "Small Tip",
                displayPrice: "$0.99",
                price: 0.99,
                kind: .oneTimeTip
            ),
            TipProduct(
                id: "com.artcc.openclient.tip.medium",
                displayName: "Medium Tip",
                displayPrice: "$2.99",
                price: 2.99,
                kind: .oneTimeTip
            )
        ]
    }

    func makeSubscriptionProducts() -> [TipProduct] {
        [
            TipProduct(
                id: "com.artcc.openclient.support.monthly",
                displayName: "Monthly Support",
                displayPrice: "$1.99",
                price: 1.99,
                kind: .monthlySubscription
            ),
            TipProduct(
                id: "com.artcc.openclient.support.annual",
                displayName: "Annual Support",
                displayPrice: "$19.99",
                price: 19.99,
                kind: .annualSubscription
            )
        ]
    }
}
