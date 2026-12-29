//
//  TipJarViewModel.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@Observable
@MainActor
final class TipJarViewModel {
    // MARK: - Properties

    enum Event {
        case viewAppeared
        case productTapped(id: String)
        case restorePurchasesTapped
        case restoreConfirmationDismissed
        case thankYouDismissed
    }

    enum State: Equatable {
        case loading
        case loaded(LoadedState)
    }

    struct LoadedState: Equatable {
        let products: [TipProduct]
        var isPurchasing = false
        var isRestoring = false
        var showThankYou = false
        var showRestoreConfirmation = false
        var restoreFailed = false

        var isProcessing: Bool { isPurchasing || isRestoring }
        var hasTips: Bool { products.contains { $0.kind == .oneTimeTip } }
        var hasSubscriptions: Bool { products.contains { $0.kind != .oneTimeTip } }
    }

    private(set) var state: State
    let supporter: SupporterViewModel
    @ObservationIgnored private(set) var operation: Task<Void, Never>?
    private let purchaseTipUseCase: PurchaseTipUseCaseProtocol
    private let logUseCase: LogUseCaseProtocol

    // MARK: - Init

    init(
        supporter: SupporterViewModel,
        purchaseTipUseCase: PurchaseTipUseCaseProtocol = PurchaseTipUseCase(),
        logUseCase: LogUseCaseProtocol = LogUseCase(),
        state: State = .loading
    ) {
        self.supporter = supporter
        self.purchaseTipUseCase = purchaseTipUseCase
        self.logUseCase = logUseCase
        self.state = state
    }

    // MARK: - Input functions

    func send(_ event: Event) {
        switch event {
        case .viewAppeared:
            guard case .loading = state, operation == nil else { return }
            loadProducts()
        case .productTapped(let id):
            purchase(productId: id)
        case .restorePurchasesTapped:
            restorePurchases()
        case .restoreConfirmationDismissed:
            guard case .loaded(var loadedState) = state else { return }
            loadedState.showRestoreConfirmation = false
            state = .loaded(loadedState)
        case .thankYouDismissed:
            guard case .loaded(var loadedState) = state else { return }
            loadedState.showThankYou = false
            state = .loaded(loadedState)
        }
    }
}

// MARK: - Private

private extension TipJarViewModel {
    func loadProducts() {
        operation = Task {
            do {
                let products = try await purchaseTipUseCase.fetchProducts()
                state = .loaded(LoadedState(products: products))
            } catch {
                logUseCase.execute(.init(.error, "Tip Jar products could not be loaded"))
                // Management and restoration do not require a current offering.
                state = .loaded(LoadedState(products: []))
            }
        }
    }

    func purchase(productId: String) {
        guard case .loaded(var loadedState) = state, !loadedState.isProcessing,
              let product = loadedState.products.first(where: { $0.id == productId }),
              product.kind == .oneTimeTip || supporter.state == .inactive else { return }
        loadedState.isPurchasing = true
        state = .loaded(loadedState)

        operation = Task {
            // A pending purchase can be approved between the tap and this task starting.
            guard product.kind == .oneTimeTip || supporter.state == .inactive else {
                loadedState.isPurchasing = false
                state = .loaded(loadedState)
                return
            }
            do {
                let result = try await purchaseTipUseCase.purchase(productId: productId)
                guard case .loaded(var currentState) = state else { return }
                currentState.isPurchasing = false
                if case .success(let status) = result {
                    supporter.apply(status)
                    currentState.showThankYou = true
                }
                state = .loaded(currentState)
            } catch {
                logUseCase.execute(.init(.error, "Tip Jar purchase failed"))
                guard case .loaded(var currentState) = state else { return }
                currentState.isPurchasing = false
                state = .loaded(currentState)
            }
        }
    }

    func restorePurchases() {
        guard case .loaded(var loadedState) = state, !loadedState.isProcessing else { return }
        loadedState.isRestoring = true
        loadedState.restoreFailed = false
        state = .loaded(loadedState)

        operation = Task {
            do {
                let status = try await purchaseTipUseCase.restorePurchases()
                supporter.apply(status)
                guard case .loaded(var currentState) = state else { return }
                currentState.isRestoring = false
                // On-device entitlements can be valid even when RevenueCat could not sync the receipt.
                currentState.showRestoreConfirmation = !status.isOffline
                currentState.restoreFailed = status.isOffline
                state = .loaded(currentState)
            } catch {
                logUseCase.execute(.init(.error, "Tip Jar restore failed"))
                guard case .loaded(var currentState) = state else { return }
                currentState.isRestoring = false
                currentState.restoreFailed = true
                state = .loaded(currentState)
            }
        }
    }
}
