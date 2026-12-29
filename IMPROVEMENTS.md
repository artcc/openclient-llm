# Improvements

This file tracks technical debt and follow-up work. [Architecture](specs/architecture.instructions.md#layering)
defines the dependency rules for new code.

## Manager migration

**13 of 13 complete · 0 pending.** All tracked ViewModel accesses now go through UseCases.

Counts refer to distinct ViewModels with direct access, including extensions, protocol dependencies and static calls.
ViewModel names omit the `ViewModel` suffix.
The tracker covers ViewModel dependencies; a completed row does not imply the entire feature has been migrated.

| # | Manager | Status | Direct VMs | ViewModels | Complexity | Scope or outcome |
|---|---|---|---:|---|---|---|
| 1 | `AppIconManager` | Complete | 0 | — | Low | Settings loads and changes icons through `ManageAppIconUseCase`. |
| 2 | `CloudSyncManager` | Complete | 0 | — | Very low | Removed the unused Settings injection. Existing sync coordination and UseCases are unchanged. |
| 3 | `AppReviewManager` | Complete | 0 | — | Medium | Chat and Home use `ManageAppReviewUseCase` for saved replies and per-window requests with shared limits. |
| 4 | `ShortcutManager` | Complete | 0 | — | Low | Home observes and consumes shortcuts through `ManageShortcutsUseCase`, including search from deep links. |
| 5 | `ShareManager` | Complete | 0 | — | Medium | `ReceiveShareUseCase` delivers content to the destination chat and copies attachments before clearing the inbox. |
| 6 | `URLSchemeManager` | Complete | 0 | — | Medium | `ResolveURLSchemeUseCase` routes deep links, matches resolved conversations and binds prefilled text to its chat. |
| 7 | `RemoteConfigManager` | Complete | 0 | — | Low | Launch loads configuration through `LoadRemoteConfigUseCase`. Settings reads the latest options through the same UseCase without fetching again. |
| 8 | `UserProfileManager` | Complete | 0 | — | Medium | `ManageUserProfileUseCase` loads, saves and observes the profile and applies the conflict resolution selected in Settings. |
| 9 | `MemoryManager` | Complete | 0 | — | High | The editor and chat tools use `ManageMemoryUseCase` for memory items, synchronization and change notifications. `GetMemoryContextUseCase` supplies enabled items to chat. |
| 10 | `DeviceModelManager` | Complete | 0 | — | High | `ManageDeviceModelsUseCase` coordinates inventory, downloads and model use for Models, Chat, Launch and the macOS menu bar. |
| 11 | `RevenueCatManager` | Complete | 0 | — | Low | Launch and Settings check Tip Jar availability through `ManageSupporterUseCase`. Supporter uses it to refresh and observe subscription status. |
| 12 | `LogManager` | Complete | 0 | — | Low | Views forward diagnostics to their ViewModels, which use `LogUseCase` to preserve the original log level and source location. |
| 13 | `SettingsManager` | Complete | 0 | — | Very high | [21 of 21 subtasks complete](#13-settingsmanager). Protocol-backed UseCases handle preferences, discovery, authorization and request setup. |

### 13. SettingsManager

**Baseline:** 22 Swift files for six ViewModels contain 202 lines mentioning the Manager, including injection,
captures and forwarding. Of those, 174 reference a member directly (`settingsManager.` or `SettingsManager.`):
Chat 80, Settings 54, Models 29, Launch 6, ConversationList 3 and Tools 2. The table assigns each of these
references once. Counts describe the initial scope, not effort or progress.

Also cover `SkillCatalog` (15 more member references through `settings`), views, both app entry points,
the macOS menu bar and tool construction. A dash in **Refs** means the work sits outside the six-VM count
or shares a call site counted elsewhere. Keep existing storage, keys, formats, shared lifetimes and service
implementations. Leave unrelated Repository, Manager and infrastructure dependencies for separate work.

Use the order below. **Needs** lists prerequisite subtasks within #13. Reuse related UseCases across rows;
these are reviewable changes, not a list of new types. Keep presentation, drafts, tasks and cancellation in
ViewModels. Inject protocol-backed operations and expose values or typed events. Do not copy the full
`SettingsManagerProtocol` into a UseCase or pass the Manager back through callbacks.

| ID | Status | Complexity | Refs | Needs | Scope and regression checks |
|---|---|---|---:|---|---|
| 13.01 | Complete | Low | 6 | — | **Launch announcements.** Move fresh-install version, seen news IDs and dismissed banner keys behind one operation group. Preserve update priority, DMG exclusions, external entry, shared presentation and review suppression. Test dismissal versus deferral in two windows. |
| 13.02 | Complete | Low | — | — | **Memory tip.** Replace the Manager in `ConversationListView` and `SettingsView` with ViewModel events and state. Use the unfiltered count on first display and changes. Test 2 → 3 → 2 conversations, reopening Settings and reset. |
| 13.03 | Complete | Medium | 4 | — | **Token display and privacy.** Reuse `GetChatPreferencesUseCase` for existing reads. Move Settings writes and the iOS app's privacy check behind use cases. Preserve both defaults, immediate obscuring on inactivity and the platform-specific controls. |
| 13.04 | Complete | Medium | 9 | — | **Appearance.** Cover Settings, Chat and both `OpenClientApp` roots, including `@AppStorage` key references. Observe theme and bubble changes across windows and the menu bar. Edit the latest stored color, retain custom and text colors, ignore late picker updates and verify reset. |
| 13.05 | Complete | Medium | 4 | — | **Global model configuration.** Share load, save, read-back and change observation between Settings and Chat. Preserve whole-block conversation overrides, local context limits and the configuration captured throughout a turn, including compaction. |
| 13.06 | Complete | High | 14 | — | **Default chat model.** Share selection and `requiresModelSelection` between Models, ConversationList and Chat. Reuse `GetChatPreferencesUseCase` and `SaveSelectedModelUseCase`; preserve Home's `GetSelectedModelUseCase` contract. Test another window changing the default, explicit removal, unavailable local models, reinstall and fresh launch. |
| 13.07 | Complete | Medium | 12 | — | **Audio models and voices.** Move Models' TTS, STT, realtime and voice rules, including `normalizedTTSVoiceId` and captured setters. Reuse `ResolveAudioModelIdsUseCase` where applicable. Keep Chat reads free of writes; test Apple STT, missing models, custom voice trimming and independent defaults. |
| 13.08 | Complete | High | 7 | — | **iCloud intent.** Share the persisted toggle between Settings and history retries. Keep the last successful sync date in Settings and runtime availability separate. Preserve account approval, conflict handling, generation checks, cancellation and coordinator lifetime. Test disabling during a retry or conflict, re-enabling and duplicate starts. |
| 13.09 | Complete | High | 18 | — | **Built-in tools.** Share live enablement and change events between Tools and Chat, including `ToolsView`, `ConfiguredBuiltInTool`, prompts and token estimates. Test disabling after advertisement, offline availability, Private Chat exclusions and reset. |
| 13.10 | Complete | High | 15 | 09 | **Vision and image model choices.** Share specialist IDs between Models and Chat. Preserve independent choices, explicit clearing, missing IDs and capability checks. Revalidate the selected specialist in pending image operations and test changes from another window. |
| 13.11 | Complete | High | 8 | — | **Server settings.** Reuse `SaveServerConfigurationUseCase`, connection tests and health checks. Load editable values and compare drafts behind the boundary. Preserve DEBUG fallback, Onboarding, Keychain writes, header validation and scope rotation. Test equivalent edits, failed writes after rotation and stale connection results. |
| 13.12 | Complete | Medium | 4 | 11 | **Server catalog and availability.** Use `FetchModelsUseCase` and scoped capability preferences. Move server changes and macOS menu availability behind UseCases. Ignore stale refreshes, keep overrides scoped to the original server and preserve offline chat without a server. |
| 13.13 | Complete | High | 11 | 11 | **Chat server identity and consent.** Expose validated origin and current authorization scope for the model catalog, device chat, speech, image tools and agent turns. Separate voice consent from tool consent. Test empty scope, changed credentials, revocation during a turn and no implicit remote inference. |
| 13.14 | Complete | Medium | 11 | 09, 13 | **Web search.** Reuse `FetchSearchToolsUseCase`, `GetChatPreferencesUseCase`, `SetWebSearchEnabledUseCase` and `WebSearchUseCase`. Isolate tool construction, saved tool name, catalog and result limit. Test missing, valid and empty catalogs, disabled search and late results after a server change or reset. |
| 13.15 | Complete | Very high | 1 | 13 | **Skills Hub.** Include `SkillCatalog`'s concrete Manager and `skillPreferences` outside its protocol. First isolate shared discovery, observation and opaque preferences; then inspection and activation with `SkillRun`. Preserve one shared catalog, requester cancellation, scoped fingerprints, invalidation, preview without chat ID and activation with captured ID. |
| 13.16 | Complete | Very high | 29 | 13 | **MCP discovery.** Share publication, enabled-ID reads and migration, configuration identity and observation across Settings and Chat. Keep `FetchMCPToolsUseCase` for fetching. Separate per-window generations from shared revisions. Test reversed completion order, changed scope, partial and total failure, and refresh loops. |
| 13.17 | Complete | High | 6 | 16 | **MCP preferences.** Share enablement writes and permission reads/writes for individual and bulk edits. Preserve `.ask`, schema and server eligibility, and one notification per changed batch. Test a sheet left open across a scope change. |
| 13.18 | Complete | Very high | 11 | 16, 17 | **MCP authorization and execution.** Move `MCPTool` and repository construction plus live permission, enablement and identity checks out of Chat. Reuse `MCPToolAuthorizationCoordinator` per chat. Verify grouped approval, conflicts, revocation after registration, cancellation and menu bar presentation. |
| 13.19 | Complete | High | — | 07, 10, 13 | **Speech and image requests.** Move consumers of `makeChatAPIClient` for speech, transcription, native images and delegated image tools behind the existing execution UseCases. Test captured chat IDs, local speech, revoked consent, transport selection, timeouts and one reservation per billable attempt. |
| 13.20 | Complete | Very high | 4 | 13–15, 18, 19 | **Chat turns and summaries.** Retire the shared credential reads in `ChatViewModel+Networking` once its other consumers have moved. Compose streaming, agent and compaction operations behind UseCases. Test captured configuration, chat headers, engine consistency, cancellation, retry and no local-to-server fallback. |
| 13.21 | Complete | High | — | 01–20 | **Reset and final audit.** Preserve Settings' successful reset → reload → notification order and Launch's separate initial cleanup. Test failure and late callbacks across windows. Audit all presentation files and test fixtures, verify zero direct VMs and update the parent row, totals and architecture. |

**Verification**

- Direct Manager dependencies were removed from Launch in 01, ConversationList in 08, Tools in 09, Models
  in 12, Settings in 17 and Chat in 20. The final audit found no `SettingsManager` references in presentation.
- The full iOS simulator suite passed (2,383 tests), the unsigned macOS build succeeded and SwiftLint reported
  no violations. See [pending operations](#server-changes-during-pending-operations) for pre-existing findings.
- Keep Settings' synchronous initial load. Do not initialize unrelated credentials or trigger discovery when
  reading a display preference. Keep request clients, repositories and credentials out of Chat presentation.
  Preserve the 60-second default and 600-second native image stream timeout.
- Cover the behavior in the relevant suites below and add missing regression tests. Replace `sut.settingsManager`
  shortcuts with controllable UseCases. In integration tests, share one isolated settings double behind the
  participating UseCases. Preserve the distinction between captured request credentials and live authorization.
- Follow [validation](specs/testing.instructions.md#validation) and [change completion](AGENTS.md#change-completion).
  Review, fix and repeat affected checks before marking a row complete. Independently review high-risk changes.
  Discuss significant behavioral changes before implementing them.

| IDs | Starting points for local tests |
|---|---|
| 01–05 | `LaunchWhatsNewTests`, `LaunchRemoteBannerTests`, `SettingsManagerTipTests`, `SettingsViewModelTests`, `MessageBubbleColorTests`, `ChatViewModelModelConfigurationTests` |
| 06–08 | `ModelsViewModelTests`, `ModelsViewModelSTTTests`, `ModelsViewModelTTSTests`, `ResolveAudioModelIdsUseCaseTests`, `ConversationListViewModelTests`, `ChatViewModelTests`, `SettingsViewModelTests`, `TwoDeviceFullAppCloudTests` |
| 09–10 | `ToolsViewModelTests`, `SettingsManagerBuiltInToolsTests`, `ModelsViewModelImageAndVisionTests`, `ChatViewModelImageToolsTests` |
| 11–14 | `SettingsServerPersistenceTests`, `SettingsCustomHeadersTests`, `SettingsManagerServerConfigurationTests`, `OnboardingServerPersistenceTests`, `FetchModelsUseCaseTests`, `ChatViewModelTests`, `WebSearchUseCaseTests` |
| 15–18 | `SkillCatalogTests`, `SkillsRepositoryTests`, `FetchMCPToolsUseCaseTests`, `SettingsManagerMCPPermissionTests`, `SettingsViewModelTests`, `MCPToolAuthorizationCoordinatorTests`, `ChatViewModelTests`, `MCPToolTests` |
| 19–21 | `ChatViewModelNativeImageTransportTests`, `ChatViewModelImageGenerationAttemptTests`, `ChatViewModelCompactionTests`, `ChatViewModelInterruptionTests`, `ChatViewModelTests`, `ResetAppDataUseCaseTests`, `LaunchViewModelTests` |

## Server changes during pending operations

Both cases below were reproduced with isolated Settings doubles. The same paths existed before the migration.

- **MCP permissions:** discover a tool, change the server and authorization scope, then submit an edit before
  the old catalog is invalidated. The old tool's permission is written under the new scope. Reject stale edits
  in Settings and Chat and cover individual and bulk changes.
- **Search tools:** suspend discovery, complete a reset that clears the catalog and selection, then return a
  nonempty result. Settings persists the old catalog and selects its first tool again. Invalidate outstanding
  requests on reset and check the same case after changing servers.

## Image tool authorization

- Verify how agent and specialist routes handle two empty authorization scopes after a Keychain failure.
  Equality alone can match them. Cover remote requests and local-only turns separately before changing eligibility.
- Investigate revocation of `generate_image` while the attempt is being persisted. The chat-based specialist
  rechecks the specialist and scope after suspension, but the per-tool switch is only rechecked by the dedicated
  image route. Reproduce with a suspended save and a counting repository before changing billing or retry behavior.

## Networking

- Redact or remove the short undecodable SSE payload preview currently emitted by `ChatRepository` debug logging.
