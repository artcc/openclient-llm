---
description: "RevenueCat configuration, Tip Jar offerings, purchase ownership, subscription migration, and restoration."
applyTo: "**/{RevenueCatManager*,TipJar*,SupporterViewModel*,ManageSupporterUseCase*,SettingsView+TipJar,PurchaseTipUseCase*,OpenClientApp,AppDelegate}.swift"
---

# RevenueCat

## SDK ownership

- Both app targets call the shared `RevenueCatManager.configure()` once at startup. Keep RevenueCat out of widgets
  and the Share Extension. Use anonymous SDK identities and `.manualOnly` device identifier collection. Do not
  call `collectDeviceIdentifiers()` or send advertising or vendor identifiers. This does not disable RevenueCat's
  pseudonymous app user ID, technical requests at launch, or purchase processing.
- `REVENUECAT_API_KEY` is an optional Apple public SDK key supplied via the ignored `Secrets.xcconfig` and both
  app targets' `Info.plist` files. Xcode Cloud generates the setting from its environment; PR builds leave it blank.
  Follow `security.instructions.md` for key handling and logging. Never put privileged credentials in the client.
- Skip configuration for missing or invalid values, tests, and previews. Check configuration before accessing
  `Purchases.shared`. Without configuration, hide all Tip Jar entry points even when Remote Config enables tips.
  `settings_section.tip_option: false` always hides them. See `design-ui.instructions.md` for announcements.
- The direct-download `MACOS_DMG` build skips RevenueCat configuration even if an SDK key is present.
- RevenueCat owns the entire purchase lifecycle. Do not enable observer mode, fetch StoreKit products directly,
  listen for or finish transactions in the app, or fall back to `AppStore.sync()`. App Store review requests
  are independent of purchases.

## Catalog and purchases

- Keep the native SwiftUI Tip Jar and the `TipJarViewModel` → `PurchaseTipUseCase` → `TipJarManager` boundary.
  The manager loads the current RevenueCat offering (`default` in the project) and retains the displayed packages
  for purchase. Use the store product ID as the UI identity and preserve the package's offering context.
- Accept `tip_small`, `tip_medium`, and `tip_large` only for consumables. Accept `$rc_monthly` and `$rc_annual`
  only for auto-renewable subscriptions with matching one-month and one-year billing periods. Use localized store
  titles and price strings and sort by numeric price. Ignore unknown, mismatched, or duplicate products.
- The `supporter` entitlement covers the two subscriptions only. Support is voluntary and unlocks no app features.
  A successful consumable purchase does not require an entitlement.
- Purchase the selected package through RevenueCat. Treat cancellation and pending approval separately from success.
  Only success triggers the thank-you confirmation. Serialize purchases and restores across Settings windows.

## Supporter status

- Launch and Settings check local Tip Jar availability through `ManageSupporterUseCase`. Settings passes the same
  dependency to the `SupporterViewModel` it shares with the Tip Jar for status refresh and observation.
- When the Tip Jar is enabled, use RevenueCat's cached
  `CustomerInfo`, refresh stale data on appearance and observe changes. Request current data when opening
  the Tip Jar, returning from subscription management and at expiration. Never persist a separate subscription
  flag or restore just to check status.
- Resolve only the active `supporter` entitlement. Map `com.artcc.openclient.support.monthly` and
  `com.artcc.openclient.support.annual` to their billing periods even when the offering is unavailable. For
  other active products acknowledge support without guessing a period. Cancellation of renewal alone does not
  end support. Respect expiration and applicable grace periods, including offline.
- Apply purchase and restoration results immediately. Ignore older snapshots from the same clock and preserve
  a still-valid plan on refresh failure. Replaying a server snapshot from before an offline restoration must
  not remove a valid restored plan. Keep observed snapshots ordered during refresh. Only confirmed inactivity
  permits subscription offers. An unknown status must not prevent restoration or one-time support.

## Migration and restoration

- On the first configured launch of an existing installation (onboarding completed), check `CustomerInfo` and
  call `syncPurchases()` if `supporter` is inactive or only verified on device. Persist only a local completion
  flag after success; retry failed or offline-only migration on a later launch. Fresh installations skip this migration.
- Wait for initial migration before resolving the supporter state or enabling purchase and restore actions.
  An empty history after a failed migration is not proof of inactivity. A successful online restoration
  also completes migration.
- Use `restorePurchases()` only for an explicit user request. Consumed tips are not restorable subscriptions.
- An on-device-only restoration may identify an active plan, but must not confirm receipt synchronization.
  Keep restoration available for retry after a failed sync.
- Keep unit tests independent of live credentials, stores, and customer data. Verify real purchase flows separately
  in an authorized sandbox session.
