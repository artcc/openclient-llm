//
//  RevenueCatManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 12/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import RevenueCat

@MainActor
enum RevenueCatManager {
    static var isConfigured: Bool { Purchases.isConfigured }
    private static let supporterEntitlement = "supporter"
    private static let migrationKey = "revenueCat.didMigratePurchases"
    private static var migrationTask: Task<Void, Never>?

    static func configure() {
        guard !Constants.App.isMacOSDMG, !isConfigured else { return }
        let environment = ProcessInfo.processInfo.environment
        guard environment["XCTestConfigurationFilePath"] == nil,
              environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }

        let value = Bundle.main.object(forInfoDictionaryKey: "REVENUECAT_API_KEY") as? String
        guard let apiKey = appleSDKKey(from: value) else {
            LogManager.debug("RevenueCat disabled: no Apple SDK key configured")
            return
        }

        // SDK messages can include customer identifiers and transaction details.
        Purchases.logLevel = .error
        Purchases.logHandler = { @Sendable _, _ in LogManager.error("RevenueCat SDK error") }
        let configuration = RevenueCat.Configuration.builder(withAPIKey: apiKey)
            .with(deviceIdentifierCollectionMode: .manualOnly)
            .build()
        let purchases = Purchases.configure(with: configuration)
        LogManager.debug("RevenueCat configured")

        migrationTask = Task {
            defer { migrationTask = nil }
            await migratePurchasesIfNeeded(isExistingInstall: SettingsManager().getIsOnboardingCompleted()) {
                var info = try await purchases.customerInfo()
                if info.entitlements.active[supporterEntitlement] == nil ||
                    info.entitlements.verification == .verifiedOnDevice {
                    info = try await purchases.syncPurchases()
                }
                // Offline entitlements can recognize a subscriber without uploading the previous transaction.
                guard info.entitlements.verification != .verifiedOnDevice else { throw MigrationError.offline }
            }
        }
    }

    private enum MigrationError: Error {
        case offline
    }

    static func waitForMigration() async {
        await migrationTask?.value
    }

    static func fetchSupporterStatus(forceRefresh: Bool) async throws -> SupporterStatus {
        guard isConfigured else { throw TipJarManager.TipJarError.notConfigured }
        await waitForMigration()
        try Task.checkCancellation()
        let info = try await Purchases.shared.customerInfo(
            fetchPolicy: forceRefresh ? .fetchCurrent : .notStaleCachedOrFetched
        )
        return supporterStatus(from: info)
    }

    static func observeSupporterStatus(_ receive: (SupporterStatus) -> Void) async {
        guard isConfigured else { return }
        await waitForMigration()
        guard !Task.isCancelled else { return }
        if let cached = Purchases.shared.cachedCustomerInfo {
            receive(supporterStatus(from: cached))
        }
        for await info in Purchases.shared.customerInfoStream {
            guard !Task.isCancelled else { return }
            receive(supporterStatus(from: info))
        }
    }

    static func supporterStatus(from info: CustomerInfo, restored: Bool = false) -> SupporterStatus {
        let entitlement = info.entitlements.active[supporterEntitlement]
        let productID = entitlement?.productIdentifier
        let gracePeriod = productID.flatMap { info.subscriptionsByProductIdentifier[$0]?.gracePeriodExpiresDate }
        let isOffline = info.entitlements.verification == .verifiedOnDevice
        if restored && !isOffline {
            UserDefaults.standard.set(true, forKey: migrationKey)
        }
        return SupporterStatus(
            requestDate: info.requestDate,
            activeProductID: productID,
            expirationDate: [entitlement?.expirationDate, gracePeriod].compactMap { $0 }.max(),
            isOffline: isOffline,
            migrationPending: !UserDefaults.standard.bool(forKey: migrationKey)
        )
    }

    static func appleSDKKey(from value: String?) -> String? {
        guard let key = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              key.wholeMatch(of: /appl_[a-zA-Z0-9]+/) != nil else { return nil }
        return key
    }

    static func migratePurchasesIfNeeded(
        isExistingInstall: Bool,
        defaults: UserDefaults = .standard,
        synchronize: () async throws -> Void
    ) async {
        guard !defaults.bool(forKey: migrationKey) else { return }
        do {
            if isExistingInstall {
                try await synchronize()
            }
            defaults.set(true, forKey: migrationKey)
        } catch {
            LogManager.warning("RevenueCat purchase migration deferred until next launch")
        }
    }
}
