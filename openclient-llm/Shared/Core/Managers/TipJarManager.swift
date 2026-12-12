//
//  TipJarManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 25/04/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import RevenueCat

@MainActor
protocol TipJarManagerProtocol: Sendable {
    func fetchProducts() async throws -> [TipProduct]
    func purchase(productId: String) async throws -> TipPurchaseResult
    func restorePurchases() async throws -> SupporterStatus
}

enum TipPurchaseResult: Sendable, Equatable {
    case success(SupporterStatus)
    case cancelled
    case pending
}

struct SupporterStatus: Sendable, Equatable {
    enum Plan: Sendable, Equatable {
        case monthly
        case annual
        case unspecified
    }

    let requestDate: Date
    let activeProductID: String?
    let expirationDate: Date?
    var isOffline = false
    var migrationPending = false

    func plan(at date: Date) -> Plan? {
        guard let activeProductID, expirationDate.map({ $0 > date }) ?? true else { return nil }
        switch activeProductID {
        case "com.artcc.openclient.support.monthly": return .monthly
        case "com.artcc.openclient.support.annual": return .annual
        default: return .unspecified
        }
    }
}

struct TipProduct: Identifiable, Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case oneTimeTip
        case monthlySubscription
        case annualSubscription
    }

    let id: String
    let displayName: String
    let displayPrice: String
    let price: Decimal
    let kind: Kind
}

@MainActor
final class TipJarManager: TipJarManagerProtocol {
    // MARK: - Properties

    enum TipJarError: Error {
        case notConfigured
        case noProducts
        case unavailableProduct
        case operationInProgress
    }

    // Separate Settings windows share a single RevenueCat client.
    private static var isProcessing = false
    private var packagesByProductID: [String: Package] = [:]
    private var purchases: Purchases {
        get throws {
            guard RevenueCatManager.isConfigured else { throw TipJarError.notConfigured }
            return Purchases.shared
        }
    }

    // MARK: - TipJarManagerProtocol

    func fetchProducts() async throws -> [TipProduct] {
        // All purchase and restore controls depend on this load completing, even for an empty offering.
        await RevenueCatManager.waitForMigration()
        try Task.checkCancellation()
        let offerings = try await purchases.offerings()
        return try loadPackages(offerings.current?.availablePackages ?? [])
    }

    func purchase(productId: String) async throws -> TipPurchaseResult {
        // Use the exact package shown to the user, including its offering context.
        guard let package = packagesByProductID[productId] else { throw TipJarError.unavailableProduct }
        guard !Self.isProcessing else { throw TipJarError.operationInProgress }
        Self.isProcessing = true
        defer { Self.isProcessing = false }
        do {
            let result = try await purchases.purchase(package: package)
            if result.userCancelled { return .cancelled }
            return .success(RevenueCatManager.supporterStatus(from: result.customerInfo))
        } catch let error as RevenueCat.ErrorCode {
            switch error {
            case .purchaseCancelledError: return .cancelled
            case .paymentPendingError: return .pending
            default: throw error
            }
        }
    }

    func restorePurchases() async throws -> SupporterStatus {
        guard !Self.isProcessing else { throw TipJarError.operationInProgress }
        Self.isProcessing = true
        defer { Self.isProcessing = false }
        let info = try await purchases.restorePurchases()
        return RevenueCatManager.supporterStatus(from: info, restored: true)
    }

    // MARK: - Offering

    func loadPackages(_ packages: [Package]) throws -> [TipProduct] {
        packagesByProductID.removeAll()
        var products: [TipProduct] = []
        for package in packages {
            let product = package.storeProduct
            let productID = product.productIdentifier
            guard packagesByProductID[productID] == nil, let kind = kind(for: package) else { continue }
            packagesByProductID[productID] = package
            products.append(TipProduct(
                id: productID,
                displayName: product.localizedTitle,
                displayPrice: product.localizedPriceString,
                price: product.price,
                kind: kind
            ))
        }
        guard !products.isEmpty else { throw TipJarError.noProducts }
        return products.sorted { $0.price < $1.price }
    }

    private func kind(for package: Package) -> TipProduct.Kind? {
        let product = package.storeProduct
        switch product.productType {
        case .consumable:
            return ["tip_small", "tip_medium", "tip_large"].contains(package.identifier) ? .oneTimeTip : nil
        case .autoRenewableSubscription:
            guard let period = product.subscriptionPeriod, period.value == 1 else { return nil }
            switch (package.identifier, period.unit) {
            case ("$rc_monthly", .month): return .monthlySubscription
            case ("$rc_annual", .year): return .annualSubscription
            default: return nil
            }
        default:
            return nil
        }
    }
}
