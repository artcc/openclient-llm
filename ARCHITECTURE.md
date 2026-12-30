# Architecture

OpenClient follows **MVVM + UseCase + Repository + Manager** with Swift strict concurrency and `async/await`.

```text
View → ViewModel → UseCase
                      ├── Manager
                      ├── Repository → APIClient / local storage
                      └── UseCase
```

This diagram shows the [dependency rules for app features](specs/architecture.instructions.md#layering).
ViewModels access Managers through injected UseCases. The platform and data flows below describe the current implementation.

## Project Structure

```text
openclient-llm/                    # iOS/iPadOS app and shared app code
├── App/
├── Shared/                        # Both app targets
│   ├── Features/
│   │   ├── AudioTranscription/
│   │   │   ├── Models/
│   │   │   ├── Repositories/
│   │   │   └── UseCases/
│   │   ├── Chat/
│   │   │   ├── Models/
│   │   │   ├── Repositories/
│   │   │   ├── Tools/
│   │   │   ├── UseCases/
│   │   │   ├── ViewModels/
│   │   │   └── Views/
│   │   ├── Home/
│   │   │   ├── UseCases/
│   │   │   ├── ViewModels/
│   │   │   └── Views/
│   │   ├── ImageGeneration/
│   │   │   ├── Models/
│   │   │   ├── Repositories/
│   │   │   └── UseCases/
│   │   ├── Launch/
│   │   │   ├── Models/
│   │   │   ├── UseCases/
│   │   │   ├── ViewModels/
│   │   │   └── Views/
│   │   ├── Models/
│   │   │   ├── Models/
│   │   │   ├── Repositories/
│   │   │   ├── UseCases/
│   │   │   ├── ViewModels/
│   │   │   └── Views/
│   │   ├── Onboarding/
│   │   │   ├── Models/
│   │   │   ├── Repositories/
│   │   │   ├── UseCases/
│   │   │   ├── ViewModels/
│   │   │   └── Views/
│   │   ├── PromptTemplates/
│   │   │   ├── Models/
│   │   │   ├── Repositories/
│   │   │   ├── UseCases/
│   │   │   ├── ViewModels/
│   │   │   └── Views/
│   │   ├── Settings/
│   │   │   ├── Models/
│   │   │   ├── UseCases/
│   │   │   ├── ViewModels/
│   │   │   └── Views/
│   │   ├── Shortcuts/             # AppIntents and AppShortcutsProvider
│   │   └── TextToSpeech/
│   │       ├── Models/
│   │       ├── Repositories/
│   │       └── UseCases/
│   ├── Core/
│   │   ├── Extensions/
│   │   │   ├── Foundation/
│   │   │   └── SwiftUI/
│   │   ├── Managers/              # Settings, sync, device models, routing and SDKs
│   │   ├── Models/                # Remote Config, app-side share payload and other core models
│   │   ├── Networking/
│   │   │   └── Models/
│   │   ├── Tips/
│   │   ├── UseCases/              # Cross-feature operations such as logging
│   │   ├── Utils/
│   │   └── Views/
│   └── Resources/                 # Shared assets, localization, Mermaid and app privacy manifest
└── Resources/

openclient-llm-macOS/              # macOS target
├── App/
├── Views/
└── Resources/

ShareExtension/                    # iOS/iPadOS Share Extension
├── App/
│   └── Models/                    # Extension-side transfer payload and store
└── Resources/

WidgetsShared/                     # Shared by both WidgetKit extension targets
├── App/
│   ├── Controls/                  # New Chat control and intent
│   ├── Intents/                   # Tagged conversations configuration
│   ├── Models/                    # App Group stores and snapshots shared with both apps
│   └── Widgets/                   # Providers and views
└── Resources/

WidgetsExtension-iOS/              # Native iOS/iPadOS WidgetKit extension
└── Resources/                     # Info.plist and Data Protection/App Group entitlements

WidgetsExtension-macOS/            # Native macOS WidgetKit extension
└── Resources/                     # Info.plist and App Group entitlements

openclient-llm-test/               # iOS-hosted unit tests
├── Core/
│   ├── Managers/
│   ├── Models/
│   ├── Networking/
│   ├── Tips/
│   └── Utils/
├── Features/
│   ├── Chat/
│   │   └── Tools/
│   ├── Home/
│   ├── ImageGeneration/
│   ├── Launch/
│   ├── Models/
│   ├── Onboarding/
│   ├── PromptTemplates/
│   ├── Settings/
│   └── TextToSpeech/
│       └── Models/
├── Mocks/                         # Reusable protocol-backed test doubles
└── Support/                       # Shared test harnesses and infrastructure
```

The Xcode project contains six native targets: `openclient-llm`, `openclient-llm-macOS`,
`openclient-llm-test`, `ShareExtension`, `WidgetsExtension-iOS`, and `WidgetsExtension-macOS`. App Store builds
configure RevenueCat at launch when an Apple public SDK key is present. The shared `TipJarManager` loads the current
offering and delegates purchases and restoration to RevenueCat, which owns transaction processing.

## Layer Responsibilities

| Layer | Responsibility |
|---|---|
| **View** | Renders ViewModel state, sends events and handles native presentation. |
| **ViewModel** | `@Observable @MainActor`. Receives events through `send(_:)`, owns presentation state and UI tasks, and delegates operations to injected UseCases. |
| **UseCase** | Owns a business operation or related set of operations. Coordinates Managers, Repositories and other UseCases. |
| **Repository** | Adapts server APIs, on-device inference engines and local storage to feature protocols. |
| **Manager** | Encapsulates shared services such as storage, device access, sync, routing and SDK integration behind the UseCase boundary. |
| **APIClient** | Sends requests and streams responses from the configured LiteLLM/OpenAI-compatible server using `URLSession`. |

Launch and Settings check local Tip Jar availability through `ManageSupporterUseCase`. Settings and the Tip Jar
share a `SupporterViewModel` that refreshes and observes subscription status through this UseCase.
`PurchaseTipUseCase` handles the catalog, purchases and restoration through `TipJarManager`.

`ManageLaunchAnnouncementsUseCase` combines first-install and dismissal preferences with the shared announcement
session. Launch selects the announcement, and both Launch and Home suppress What's New when any window receives
an external entry. `LaunchViewModel` loads Remote Config through `LoadRemoteConfigUseCase`. `SettingsViewModel`
uses the same UseCase to read the latest Tip Jar, feedback and icon pack options without triggering a fetch. It passes the
icon packs to `ManageAppIconUseCase`, which resolves visible categories and handles icon changes through `AppIconManager`.

Each Home window shares one `ManageAppReviewUseCase` with its non-private chats. Search and menu bar chats
record usage independently of that window's visit. `AppReviewManager` stores local totals and coordinates process
limits with the announcement session. SwiftUI presents the StoreKit request on return to active history.

Chat, Models and Settings receive groups of protocol-backed UseCases for their preferences. Each group shares
a settings facade across its operations. `SettingsManager` reads preferences from `UserDefaults` and delegates
server configuration, credentials and the authorization scope shared by MCP and Skills Hub to `KeychainManager`.
Remote Config and model downloads use separate network clients that do not inherit the configured server's
credentials, custom headers or chat ID.

After a successful reset, Settings reloads its state before publishing through `AppDataResetEventsUseCase`.
Open chats, conversation lists and other Settings windows invalidate pending work synchronously. The publishing
window ignores its own event. Launch handles initial cleanup separately.

## Platform Strategy

- **`Shared/`** — Business logic, models, networking, ViewModels, UseCases, Repositories, Managers, and most views. Referenced by both app targets.
- **On-device inference** — Only the two apps run Foundation Models and MLX. The macOS menu bar chat can use a ready
  on-device model without a configured server. On iOS and iPadOS, `StreamingBackgroundUseCase` reports background
  entry synchronously. Chat interrupts MLX generation and requests a runtime reset through `ManageDeviceModelsUseCase`
  because a standard background task cannot keep using Metal. Server responses can continue with periodic saves.
- **`openclient-llm/`** (outside Shared) — iOS/iPadOS app entry point, app and scene delegates, and platform resources.
- **`openclient-llm-macOS/`** — macOS-specific views, app entry point, macOS resources. No shared logic duplicated here.
- **`MACOS_DMG`** — The GitHub workflow builds the same macOS target for direct distribution. It uses
  `app_update.macos_dmg` for updates and skips banners, What's New, App Store reviews, and RevenueCat.
- **`ShareExtension/`** — The extension and app maintain compatible `ShareExtensionItem` and `ShareExtensionStore`
  types independently. They exchange JSON and attachments through `group.com.artcc.openclient-llm`; the extension
  does not link `Shared/`.
- **`WidgetsShared/`** — Seven widgets and a New Chat control compiled into the native iOS/iPadOS and macOS widget
  extensions. The widget UI does not link the shared feature layer; both extensions read snapshots from the App Group and
  navigate through `openclient://` deep links. `AppGroupStore`, `WidgetConversation`, and `WidgetControlStore` also compile
  into both apps. The widget extensions also use the apps' shared string catalog.
- **`WidgetsExtension-iOS/` / `WidgetsExtension-macOS/`** — Platform-owned plists and entitlements. Only the iOS extension
  enables complete Data Protection so sensitive widgets are hidden while the device is locked.
- **`#if os(iOS)` / `#if os(macOS)`** — Used inside shared views for platform-specific UI variations.
- Settings, Chat and Home reuse `AppSheet` for standard sheets with a Done action. macOS presents the skill preview
  in a nested sheet; iOS and iPadOS use the catalog sheet's navigation stack.
- The macOS main window uses its navigation sidebar to select chat folders. The sidebar and history share the scene's
  conversation list ViewModel; the detail pane displays the selected history or conversation.
- On iOS and iPadOS, the Chats history, compact folder drawer and iPad tab sidebar share one scene-owned history
  ViewModel. Adapting between drawer and sidebar does not replace the chat navigation stack.

The iOS and macOS app targets set `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. The test and extension targets do not;
tests that access app-isolated types declare `@MainActor` explicitly.

## Model Discovery and Installation

- **Server models** — `FetchModelsUseCase` loads and enriches the configured server's catalog. Both **Local**
  (such as Ollama) and **Cloud** entries use the server transport.
- **On Device** — Models, Chat, Launch and the macOS menu bar read availability through `ManageDeviceModelsUseCase`.
  The shared `DeviceModelManager` owns the observable inventory, downloads and model reservations across windows,
  independently of server discovery. Launch refreshes availability on activation and releases idle MLX resources
  in the background.
- **Download offers** — `RemoteConfigManager` caches `on_device_models` separately for development and production.
  Each offer supplies a display name, repository ID, pinned revision and capabilities. Removing an offer does not
  uninstall a model. `DeviceModelManager` applies capability changes to matching installations across open windows.

When the user requests download details, `DeviceModelStore` fetches metadata from Hugging Face at the pinned
revision and checks provenance, configuration and MLX support. Weight transfer requires a separate confirmation.
The store verifies file sizes and digests before atomically publishing an installation in the backup-excluded
`Application Support/DeviceModels` directory. Apple manages its own system model.

## Chat Execution

For completed Markdown messages, `MermaidBlockViewModel` delegates visible diagrams to `RenderMermaidUseCase`.
The shared `MermaidRenderer` serializes jobs in an offscreen, nonpersistent `WKWebView` using the scripts in
`Shared/Resources/Mermaid/`. SwiftUI displays a native image. Only the original Markdown travels with the message.
Private Chat bypasses the image cache and releases the web view after each render.

`ChatViewModel` resolves the conversation's saved model before the new-chat default and captures it for each turn.
Server IDs that collide with the reserved `openclient:device:` namespace are escaped in the catalog and restored
on the wire. An unavailable on-device model leaves the history accessible and generation disabled until the model
becomes available or the user selects another one. Switching an on-device chat to a server model requires confirmation.

```text
ChatViewModel → PrepareChatTurnUseCase
                └── StreamMessageUseCase / AgentStreamUseCase / CompactConversationUseCase
                    └── ChatRepositoryProtocol
                         ├── ChatRepository      → APIClient → configured server
                         ├── AppleChatRepository → Foundation Models
                         └── MLXChatRepository   → MLXChatRuntime → verified local files
```

The same engine handles the response and any context summaries. `MLXChatRuntime` keeps one resident model and runs
one generation at a time across windows. `ManageDeviceModelsUseCase` waits for the MLX worker to stop before
releasing the model reservation, including on cancellation.

`PrepareChatMediaUseCase` assembles speech and image operations. Each remote chat client captures the server
configuration and chat ID when created. `ReadAloudUseCase` reuses the captured speech client, model and voice
and checks authorization before and after synthesizing each clip. Chat revalidates the turn's authorization scope
around compaction and dispatch. A checkpoint protects edits and regenerations until dispatch, and local turns
until engine acceptance.

Models with `.functionCalling` use `AgentStreamUseCase` and `ToolRegistry`; dedicated image models use the separate
image generation flow. Foundation Models uses guided generation to choose an answer or a tool call. MLX requires
both `functionCalling` in the cached offer for the installed revision and a compatible verified template. The same
registry controls offline date, time and memory tools. Server tools require explicit consent scoped to the open chat,
model and server authorization scope. Speech actions require separate confirmation.

### Tool Discovery and Skills Hub

`ManageMCPDiscoveryUseCase` publishes each accepted revision to eligible Chat and Settings windows. They apply the
result locally, including partial and total failures. `ManageMCPPermissionsUseCase` checks the displayed definitions
against the published configuration and merges edits with the current preferences.

`ToolRegistry` exposes eligible built-ins directly. For MCP, `search_mcp_tools` searches the discovered catalog
locally. `AgentStreamUseCase` adds matching schemas to later rounds as context allows. Each round authorizes only
the tools advertised in that request and batches MCP approval prompts before execution.

Settings, Chat and the macOS menu bar share `SkillCatalog.shared`. This presentation model observes one
`ManageSkillsUseCase`, which loads metadata through `SkillsRepository` and `APIClient` independently of MCP
discovery and synchronously invalidates revoked grants. `SettingsManager` stores local enablement and fingerprints scoped
to the server, authorization scope, skill identity and revision. On-device chats require server-tool consent even
to search the cached catalog.

`SkillRun` owns the selected packages for one model turn. Manual selection validates all packages and their combined
context before accepting the draft. The model receives their instructions in selection order, including for server
chat models without function calling. In the agent loop,
`search_skills` searches enabled metadata locally. Later rounds can use `activate_skill` for a returned match and
`read_skill_resource` for a listed text file. Skill content grants no tool permissions.

The `SkillArchive` actor validates ZIP packages in memory and reads only `SKILL.md` and requested text resources.
It never runs scripts or extracts files to disk. The agent preserves call IDs, names and brief status messages in
conversation checkpoints. Raw skill arguments, instructions and resources stay out of drafts, summaries, persisted
tool transcripts, backups and iCloud.

## Conversation Storage and Sync

`ConversationListViewModel` displays local history before requesting synchronization. `ConversationRepository`
shares a `ConversationStorage` actor for local JSON and a `ConversationSyncCoordinator` that coalesces sync requests.
History reads and updates folders through `ManageConversationFoldersUseCase`. `ConversationEventsUseCase` lets
open windows reload local history after saves, forks and imports without starting another sync.

Image and PDF previews use `LoadAttachmentUseCase` to read transient bytes or load files from `AttachmentRepository`.
`ManageChatDraftsUseCase` observes changes across windows and clears submitted drafts in `ChatDraftStore` only
when the saved revision still matches. Private Chat keeps its transcript and draft in memory.
`SpotlightManager` serializes index writes and removals. Reset clears the conversation domain. A purge queues
removal of the affected IDs as soon as the local transaction commits, preserving later revisions.

History shares a selected conversation through a JSON `Transferable`. The ViewModel checks the selected revision
before exporting. A backup import reports the committed batch separately from subsequent iCloud and refresh errors.

When enabled, `CloudSyncManager` uses private iCloud Documents for conversations, drafts, attachments, folders,
profile, memories and custom prompt templates. On-device inference uses the same sync preference as server chat.
Conversation backups and sync carry the model ID, never downloaded weights, runtime caches or tool consent.
Opening restored history does not trigger a model download.
The Settings window changing sync intent coordinates the transition through `ManageCloudSyncRuntimeUseCase`,
which checks account association and exposes shared sync status. Other windows observe the preference through
`ManageCloudSyncSettingsUseCase` and cancel obsolete work.
`LoadPromptTemplatesUseCase` reports external changes to the template list. The prompt template editor keeps
the draft on failure. If the cloud write fails after the local save, the repository reports the saved revision
so the list can display it while the editor offers a retry.

The Personal Context editor loads, saves and observes the profile through `ManageUserProfileUseCase`.
Settings uses the same UseCase to apply the user's choice in a profile conflict. `UserProfileManager`
owns persistence and reconciliation. Chat reads the profile through `GetUserProfileContextUseCase`.

The Memory editor and the agent's `save_memory` and `delete_memory` tools use `ManageMemoryUseCase`.
It forwards successful tool changes to open editors and delegates storage and synchronization to `MemoryManager`,
which checks the original item during the serialized write to prevent conflicting edits.
`GetMemoryContextUseCase` supplies only enabled items to chat. Private Chat excludes both memory UseCases.

## Home Navigation

Platform delegates and App Intents publish shortcuts to `ShortcutManager`. Home observes and consumes each pending
action through `ManageShortcutsUseCase`. SwiftUI handles the platform-specific search presentation.

`ResolveURLSchemeUseCase` consumes deep links from `URLSchemeManager`, including conversations handed off by
the macOS menu bar. Home reuses a matching conversation or looks it up by ID through `LoadConversationsUseCase`,
as it does for Spotlight. Search uses the shortcut flow. For prefilled chats and shares, Home passes the matching
`ConsumeChatInputUseCaseProtocol` implementation to Chat. Only the destination chat consumes the input when its
composer is ready. Neither flow sends a message automatically.

## Share Extension Data Flow

```text
Other App (Telegram, Safari...)
    └── Share Sheet → ShareViewController (extension)
                          ├── Writes attachment binaries   → App Group container/SharePending/
                          ├── Writes ShareExtensionItem JSON → App Group container/share_pending.json
                          └── Opens openclient://share

openclient://share → SceneDelegate.handle(url:)
    └── ShareManager.shared.hasPendingShare = true

HomeView.onChange(hasPendingShare)
    └── HomeViewModel.send(.shareItemReceived)
            ├── Create a conversation with the selected model
            ├── ReceiveShareUseCase → ShareManager → ShareExtensionStore.load()
            └── Bind the item to the new conversation ID and publish pendingConversation

HomeView.onChange(pendingConversation)
    └── HomeViewModel.makeChatViewModel → ChatViewModel.publishInitialState
            ├── ReceiveShareUseCase.consume(for:) → copy attachment bytes and clear the matching item
            └── Apply text or URL and prepare attachments in the destination composer
```

On iOS and iPadOS, `SendFileToChatIntent` writes the same App Group payload and sets `hasPendingShare` directly.
Both paths populate the composer without sending a message.
Writers and readers coordinate access to the single pending JSON file. New deliveries include an optional UUID
for matching; older payloads remain readable. Windows reserve attachment files until consumption so clearing one
delivery cannot remove files still in use by another window.

## Widget Data Flow

```text
ConversationRepository
    ├── Builds recent and pinned conversation snapshots plus a list of tag names
    ├── AppGroupStore → group.com.artcc.openclient-llm
    └── WidgetCenter.reloadTimelines(ofKind:)

WidgetsExtension-iOS / WidgetsExtension-macOS
    ├── Read WidgetConversation snapshots from AppGroupStore
    ├── Filter the recent snapshot by the selected tag for Tagged Conversations
    ├── Render the shared WidgetsShared views and providers
    └── Open openclient://new-chat, search, or conversation deep links

NewChatControlWidget → NewChatControlIntent
    └── WidgetControlStore.requestNewChat()
            └── SceneDelegate (iOS/iPadOS) or AppDelegate (macOS) consumes the request on activation
                    └── ShortcutManager.pendingAction = .newChat
```
