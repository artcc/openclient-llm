//
//  TipJarManagerTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 12/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import RevenueCat
import XCTest
@testable import openclient_llm

@MainActor
final class TipJarManagerTests: XCTestCase {
    func test_loadPackages_currentOffering_preservesPricesAndBillingPeriods() throws {
        let packages = [
            package("$rc_annual", price: 20, period: .init(value: 1, unit: .year)),
            package("tip_large", price: 5),
            package("tip_medium", price: 3),
            package("$rc_monthly", price: 2, period: .init(value: 1, unit: .month)),
            package("tip_small", price: 1)
        ]

        let products = try TipJarManager().loadPackages(packages)

        XCTAssertEqual(products.map(\.price), [1, 2, 3, 5, 20])
        XCTAssertEqual(products.map(\.kind), [
            .oneTimeTip, .monthlySubscription, .oneTimeTip, .oneTimeTip, .annualSubscription
        ])
        XCTAssertEqual(products.first?.id, "store.tip_small")
        XCTAssertEqual(products.first?.displayPrice, "$1.00")
    }

    func test_loadPackages_unrecognizedOrMismatchedPackages_doesNotOfferIncorrectTerms() throws {
        let tip = package("tip_small", price: 1)
        let invalid = [
            package("unknown", price: 3),
            package("tip_medium", price: 4, period: .init(value: 1, unit: .month)),
            package("$rc_monthly", price: 5, period: .init(value: 1, unit: .year)),
            package("$rc_annual", price: 6, period: .init(value: 2, unit: .year))
        ]
        let manager = TipJarManager()

        let products = try manager.loadPackages(invalid + [tip, tip])

        XCTAssertEqual(products.map(\.id), ["store.tip_small"])
        XCTAssertThrowsError(try manager.loadPackages(invalid))
    }

    private func package(_ identifier: String, price: Decimal, period: SubscriptionPeriod? = nil) -> Package {
        let product = TestStoreProduct(
            localizedTitle: identifier,
            price: price,
            currencyCode: "USD",
            localizedPriceString: "$\(price).00",
            productIdentifier: "store.\(identifier)",
            productType: period == nil ? .consumable : .autoRenewableSubscription,
            localizedDescription: "",
            subscriptionPeriod: period,
            locale: Locale(identifier: "en_US")
        )
        return Package(
            identifier: identifier,
            packageType: .custom,
            storeProduct: product.toStoreProduct(),
            presentedOfferingContext: PresentedOfferingContext(offeringIdentifier: "default"),
            webCheckoutUrl: nil
        )
    }
}
