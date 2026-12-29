# Improvements

This file tracks technical debt and follow-up work. [Architecture](specs/architecture.instructions.md#layering)
defines the dependency rules for new code.

## Manager migration

**11 of 13 complete · 2 pending.** Migrate one explicitly approved Manager at a time. Update its row and the totals
after verification. The order below is advisory. Wait for explicit approval before starting the next migration.

Counts refer to distinct ViewModels with direct access, including extensions, protocol dependencies and static calls.
ViewModel names omit the `ViewModel` suffix. **Mixed** means a UseCase also consumes the Manager for some operations.
The tracker covers ViewModel dependencies; a completed row does not imply the entire feature has been migrated.

| # | Manager | Status | Direct VMs | ViewModels | Scope or outcome |
|---|---|---|---:|---|---|
| 1 | `AppIconManager` | Complete | 0 | — | Settings loads and changes icons through `ManageAppIconUseCase`. |
| 2 | `CloudSyncManager` | Complete | 0 | — | Removed the unused Settings injection. Existing sync coordination and UseCases are unchanged. |
| 3 | `AppReviewManager` | Complete | 0 | — | Chat and Home use `ManageAppReviewUseCase` for saved replies and per-window requests with shared limits. |
| 4 | `ShortcutManager` | Complete | 0 | — | Home observes and consumes shortcuts through `ManageShortcutsUseCase`, including search from deep links. |
| 5 | `ShareManager` | Complete | 0 | — | `ReceiveShareUseCase` delivers content to the destination chat and copies attachments before clearing the inbox. |
| 6 | `URLSchemeManager` | Complete | 0 | — | `ResolveURLSchemeUseCase` routes deep links, matches resolved conversations and binds prefilled text to its chat. |
| 7 | `RemoteConfigManager` | Complete | 0 | — | Launch loads configuration through `LoadRemoteConfigUseCase`. Settings reads the latest options through the same UseCase without fetching again. |
| 8 | `UserProfileManager` | Complete | 0 | — | `ManageUserProfileUseCase` loads, saves and observes the profile and applies the conflict resolution selected in Settings. |
| 9 | `MemoryManager` | Complete | 0 | — | The editor and chat tools use `ManageMemoryUseCase` for memory items, synchronization and change notifications. `GetMemoryContextUseCase` supplies enabled items to chat. |
| 10 | `DeviceModelManager` | Pending · Mixed | 2 | Chat, Models | Observe inventory, manage installations and coordinate model use. |
| 11 | `RevenueCatManager` | Complete | 0 | — | Launch and Settings check Tip Jar availability through `ManageSupporterUseCase`. Supporter uses it to refresh and observe subscription status. |
| 12 | `LogManager` | Complete | 0 | — | Views forward diagnostics to their ViewModels, which use `LogUseCase` to preserve the original log level and source location. |
| 13 | `SettingsManager` | Pending · Mixed | 6 | Chat, ConversationList, Launch, Models, Settings, Tools | Reuse or extend focused UseCases for preferences, configuration and permissions. |

## Networking

- Redact or remove the short undecodable SSE payload preview currently emitted by `ChatRepository` debug logging.
