# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.8.20-build-176] - Unreleased

### Added

- Added a Show in Menu Bar switch to Settings → Appearance on macOS to hide or restore the OpenClient icon instantly.
- Added 14 specialized read-only reviewers to the project’s OpenCode configuration.
- Added an OpenCode design agent that requires an active Penpot MCP connection and explicit approval for design edits.

### Changed

- Appearance now sorts settings alphabetically in the app’s language, keeping the message color controls and live preview together.
- Reorganized Settings to put Server and Chat first and group built-in tools, web search, skills, and MCP servers under Integrations.
- Integrations now shows each status below its controls and distinguishes unavailable features from connection and permission errors.

## [1.8.15-build-175] - 2026-12-30

### Added

- Added a live preview and five preset colors plus a custom color for your message bubbles in Settings → Appearance on iOS, iPadOS, and macOS.
- Added Automatic, White, and Black text options for your messages, with a warning when contrast is low.
- Added on-device Mermaid diagrams in chat, with zoom, image sharing and a switch to view and copy the original code.
- Added footers to the Local and Cloud sections in Models explaining how to choose the default model for new chats.
- Added support for selecting multiple skills for the next message from the chat’s Skills sheet or with `/` suggestions.

### Changed

- Appearance shows Theme first and sorts the remaining settings and color options alphabetically in the app’s language, with Custom last in the bubble color menu.
- Message Bubble Color now uses an outlined speech bubble icon in Settings → Appearance.
- Appearance now uses standard Settings icon sizes on iOS and iPadOS, with a smaller app icon preview that scales with Dynamic Type.
- Models keeps the selected model card and any server notice above the sections sorted alphabetically in the app’s language.
- Models now shows a centered loading indicator on first open and reveals on-device models after three seconds if the server is still loading.
- Automatic App Store review requests now appear only on return to chat history after 10 successful replies across at least 3 days, at most once per version and at least 120 days apart.
- Refactored ViewModels to access 13 Managers through injected UseCases.
- UseCases now accept protocol-backed services for notification permissions, haptic feedback, audio playback and on-device model resets.
- Chat now loads image and PDF previews off the main thread through `LoadAttachmentUseCase`.
- Chat and history ViewModels now use injected UseCases to manage folders, save drafts and share conversation updates across windows.
- Chat delegates Read Aloud, background transitions and MLX runtime resets to injected UseCases.
- Settings, Launch, Home and Prompt Library now use injected UseCases for iCloud sync, shared announcements and external template changes.
- Help disables the feature tips reset button until `ResetFeatureTipsUseCase` finishes.
- Opened GitHub Issues to everyone for bug reports and feature requests while keeping pull requests restricted to maintainers.

### Fixed

- Automatic text color improves the contrast of text and links against the message bubble, including the default blue.
- Settings now ignores late web search tool lists that could restore cleared preferences after a reset or overwrite the selection after a server change.
- Chat preserves unsent drafts and attachments when the composer reopens and refreshes remote model choices after a server change.
- Chat now sends tool definitions in a consistent order so compatible servers can reuse cached prompt prefixes.
- Fixed repeated MCP discovery requests between windows when one discovery succeeded and another failed.
- Fixed lost chat changes after a failed save and premature review counts for incomplete saves.
- Cancelled edits and regenerations now preserve the previous conversation, attachments and image tool reservations until dispatch.
- Fixed branching from a visible message before the first save of a response.
- Forks exclude provisional agent replies even when sync adds later messages.
- Fixed history reloads overwriting recent edits or missing a selection change after deletion.
- Backup imports now show the restored counts even if iCloud sync or a subsequent history refresh fails.
- Fixed shared attachments disappearing when another window consumed a newer delivery.
- PDF previews now open attachments held only in memory and show an error if the file cannot be loaded.
- Fixed stale settings and history results reappearing after a reset in another window.
- Fixed duplicate iCloud sync starts and stale sync controls across windows.
- Fixed iCloud deletion retries so they preserve newer data and finish pending local cleanup.
- Memory keeps the draft after a failed local save and offers a sync retry when the change was already saved locally.
- Prompt Library keeps drafts after failed saves and distinguishes local saves from iCloud failures.
- Fixed subscription status remaining stuck while checking a repeated offline estimate.

### Security

- Chat and Settings now reject MCP tool enablement and permission changes from an outdated catalog after the server or credentials change.
- MCP edits now reject replaced tool definitions and preserve changes made in other windows.
- Remote agents and image tools reject missing authorization and recheck access before dispatch.
- Chat discards stale summaries and stops server speech requests when credentials change.
- Chat no longer offers the previous conversation’s export after switching chats.
- Fixed a risk of sharing the wrong conversation when two chats had the same title.
- Reset and iCloud deletions now request removal of deleted conversations from Spotlight.
- Onboarding no longer carries custom headers over to a different server.
- Removed undecodable chat response content and prompt template titles from diagnostic logs.

## [1.8.10-build-169] - 2026-12-21

### Added

- Added LiteLLM Skills Hub to Settings and Chat on iOS, iPadOS, and macOS, with instruction previews, per-skill controls, and explicit `/name` selection for the next message.
- Models with tool support can search enabled skills, load their instructions, and read text resources on demand, with server access subject to consent in on-device chats.
- The iPad sidebar now shows the OpenClient logo and name above the search field.

### Changed

- GitHub release notes for OpenClient and the macOS DMG now use the header image from the repository.
- The macOS menu bar now uses a monochrome OpenClient logo for quick chat.
- Chat history, search results, Models, and Settings now use consistent 32 pt side margins in regular-width iPad windows with tabs at the top.

## [1.8.5-build-162] - 2026-12-15

### Added

- A card at the top of Models shows the default model for new chats, identifies its source (On Device, Local, or Cloud), and opens its details.
- Added a theme picker in Settings → Appearance on iOS, iPadOS, and macOS with System (default), Light, and Dark options.

### Changed

- Enlarged the macOS menu bar chat window from 380 × 540 pt to 450 × 650 pt to show more of the conversation.
- The chat model picker now uses 14 pt Poppins Regular instead of 17 pt Poppins SemiBold on iOS, iPadOS, and macOS, including the menu bar chat.
- Remote Config now supports up to 256 MLX catalog entries and skips invalid or duplicate offers.
- Expanded support for MLX models from Hugging Face, with model size and context limits based on device memory.
- On-device MLX chat now supports more tool call formats and rejects ambiguous or incomplete calls.
- Each list on the Models screen now shows up to five models by default and lets you expand or collapse longer lists independently.
- GitHub issues and pull requests are now reserved for maintainers; users can report bugs and suggest features in the app under Settings → Suggest Features.

### Fixed

- The Models screen now reflects default model changes made in other windows.
- New chats no longer reselect a removed default model automatically after reinstallation.
- New on-device chats, including the macOS menu bar chat, keep their draft, attachments and model selection when a model becomes temporarily unavailable.
- On-device chats now clear a submitted draft only after saving its message and preserve later edits and explicit clears across windows.
- Forking a conversation while an on-device model prepares a reply no longer copies provisional edits or summaries.
- A missing attachment from an earlier message no longer prevents new messages from being saved locally.
- Open chats now reflect changes to web search settings and stop suggesting `web_search` when no search tool is configured.
- MCP tool search now prioritizes exact names when several tools differ only by punctuation or spacing.
- MCP tools now accept numeric choices without confusing numbers with strings or booleans.
- Apple Intelligence now receives both shared and alternative parameters from MCP tools that use `anyOf`.
- MLX chats now use measured token counts to budget tool results and check the latest turn before rejecting it as too long.
- MLX and server chats no longer replace earlier context with a summary cut short by the output limit.

### Security

- A concurrent server model selection can no longer cause a chat with newly saved on-device messages to reopen on a server model.
- Built-in tools enabled during a request can no longer run until the model receives them in a subsequent request.

## [1.8.0-build-157] - 2026-12-14

### Added

- Offline text chat with Apple Intelligence or downloaded MLX models on compatible iPhones, iPads, and Macs, with no server setup required.
- The new On Device section in Models lets you check compatibility, review download sizes and licenses, pause or resume downloads, and remove models without deleting chats.
- The chat model picker lets you choose an on-device model for an existing conversation or set it as the default for new chats.
- Remote Config can update the MLX download catalog without an app release, and installed models remain available offline after delisting.
- Compatible on-device models can use date, time and memory offline and access configured server tools with permission for each chat.
- The new `search_mcp_tools` function lets any tool-capable model find enabled MCP tools on demand, leaving more context for the conversation.
- Debug logs report on-device model download, verification, installation and inference failures.
- Shift-Return now inserts a line break in the macOS chat composer, just like Option-Return.
- Sent messages now display Markdown formatting, including lists, code blocks, and tables, just like assistant replies.

### Fixed

- The OpenAI logo now appears in white in Dark Mode so it stays visible in the Models list and model details.
- Removing a downloaded model now clears its checkmark in Models and leaves new chats without a default if it was selected.
- The server tools button and the warning for unavailable on-device models now have a glass background and more space above the message field for easier reading while scrolling.

### Security

- OpenClient checks downloaded model files against the hashes from the selected release before installation.
- Switching an on-device chat to a server model requires confirmation that earlier messages and attachments may be sent to the server.

## [1.7.70-build-151] - 2026-12-12

### Changed

- The Tip Jar now uses RevenueCat for one-time tips, monthly and annual support subscriptions, and purchase restoration in App Store builds for iOS, iPadOS, and macOS.
- Settings thanks monthly and annual supporters and the Tip Jar shows their active plan instead of offering another subscription.
- Existing installations automatically check for previous support subscriptions after upgrading.
- Builds without a RevenueCat public SDK key hide the Tip Jar in Settings, banners, and What’s New.
- The macOS DMG now uses its own update link and skips invalid links, banners, What’s New cards, and App Store review requests.
- OpenClient now launches with an animated logo and a soft glow that adapts to light and dark mode, with a static version for Reduce Motion.
- The new 3D logo now appears throughout OpenClient, while Settings on iPhone and iPad still previews your chosen Home Screen icon.
- The launch animation leads into a redesigned welcome screen where you can set up your server in two steps or leave it for later.
- Server setup on macOS now groups the form and actions in a compact card over the welcome screen’s soft glow.

## [1.7.65-build-149] - 2026-12-09

### Added

- The Models screen lists LiteLLM Realtime models in their own section and remembers your preferred model, selecting the first available one if your choice is unavailable.
- Short descriptions explain what the Text to Speech, Realtime, and Speech to Text selections control.

### Changed

- Specialist sections now appear in this order: Image and Vision, Text to Speech, Realtime, and Speech to Text.
- Image Generation now appears before Vision within Image and Vision.
- Read Aloud now shows when audio is being prepared and when it is playing, with Stop available in both states.
- Read Aloud can start long, completed replies at the first group of sentences and prepare the next group during playback, splitting only at sentence-ending periods.
- The speech recognition permission prompt now explains in all supported languages that Apple may process dictated audio on its servers.

### Fixed

- Stopping Read Aloud or choosing another message now prevents the earlier request from playing audio or showing an error later.
- Leaving the chat or replacing the text being read now stops that reading, while sending a new message leaves it playing.
- Playback failures and interruptions now return the message to Listen and show an error instead of leaving it marked as playing.
- On iPhone and iPad, Read Aloud no longer takes over an active microphone session or deactivates it when playback ends.
- Custom voice IDs now ignore surrounding whitespace, and submitting a blank ID keeps the previous voice.
- Resetting app data now clears saved Text to Speech voices for all models.

## [1.7.60-build-145] - 2026-11-30

### Added

- Unsent text is saved in existing chats and, when iCloud sync is enabled, can be continued on another device.

### Fixed

- Fixed a crash on iPhone and iPad that could occur when background execution time expired while a chat response was streaming.

## [1.7.55-build-141] - 2026-11-25

### Changed

- The button that opens chat folders on iPad now uses a folder icon to distinguish it from the main sidebar button.
- The What’s New card on iPad now appears in the center of the window whether the sidebar is open or collapsed.

## [1.7.50-build-139] - 2026-11-24

### Added

- Chat folders on iOS, iPadOS, and macOS let you move chats individually or in groups without changing their order in history.
- The macOS sidebar lists folders beneath Chats and lets you drag conversations into a folder or back to Unfiled.
- On iPhone, the folder button in Chats opens a side panel; on iPad, folders appear directly in the sidebar when it is visible.
- New chats started in a folder and forks of chats in that folder inherit its location.
- Deleting a folder returns its chats to Unfiled without deleting any conversations.
- Selected releases show a floating What’s New card in chat history, with a Continue button and an optional action. You can open a chat without dismissing the card first.
- Both What’s New and the announcement banner can link directly to the App Store’s review form.

### Changed

- iCloud sync and full backups now preserve folders, including empty ones, while individual chat exports omit folder information.
- The redesigned announcement banner places its action beside the message when space allows and below it on narrower screens.
- What’s New takes priority when both release highlights and an announcement banner are available.

## [1.7.45-build-135] - 2026-11-04

### Added

- Advanced Server Settings now offers an optional Send Chat ID header with a configurable name and an automatically supplied, stable conversation identifier, omitted from model listing, discovery, and connection checks.

### Changed

- Chat-scoped requests capture the existing conversation ID across messages, tools, images, compaction, and audio, while new chats and forks retain independent identifiers.

### Security

- Automatic chat-ID headers share static-header validation and cross-origin redirect protection, with configuration changes invalidating tool authorization independently of per-chat IDs.

## [1.7.40-build-133] - 2026-11-03

### Added

- Model details on iOS and macOS now allow manually selecting capabilities such as vision, tools, and image generation, with local per-server/model overrides that survive catalog refreshes and can be reset to automatic detection.
- A contextual tip in model details explains how to switch from automatic detection to manual capabilities.

### Changed

- Saved capability selections update the Models list and vision/image-generation selectors while open chats keep their previously loaded capabilities.
- Capability labels in the Models list and detail are sorted alphabetically using localized comparison of their translated names.

## [1.7.40-build-131] - 2026-11-02

### Added

- Advanced Server Settings on iOS and macOS allow adding, editing, and removing custom HTTP headers, stored securely with the server configuration and included in API requests and connection checks.

### Changed

- Server configuration and captured API clients now include custom headers, with header changes invalidating the existing tool authorization scope.

### Security

- Custom headers are validated before saving or sending, and requests carrying them reject redirects to another origin to prevent credential forwarding while preserving existing redirect behavior for requests without custom headers.

## [1.7.35-build-129] - 2026-10-30

### Added

- iPhone Duo screenshots for the App Store listing.

### Changed

- Verified interface compatibility with iPhone Duo's outer and unfolded inner displays in the simulator.

## [1.7.30-build-127] - 2026-10-21

### Added

- Global model parameters in Settings > Chat provide defaults for temperature, maximum response tokens, Top P, and context window, while chats with custom options use their own complete configuration.
- Background-interrupted responses now show a saved interruption status and a manual retry action, including when no text has arrived yet.

### Fixed

- Microphone recording on macOS now has the required Audio Input entitlement and requests microphone permission before capture starts.
- Audio recording now reports startup failures and interruptions, measures captured audio duration, and releases recording resources when stopped or cancelled.
- Pending recording and transcription operations are cancelled when leaving or switching chats, preventing late results from changing another conversation or overwriting draft edits.
- Apple speech recognition now waits for a final result and cancels the underlying recognition task when transcription is cancelled.
- Background task expiration during final saving no longer sends an interruption notification for a generation that has already ended.

## [1.7.25-build-123] - 2026-10-14

### Fixed

- MCP tools now remain visible when LiteLLM redacts the allowed-tool list for route-restricted virtual keys.

## [1.7.20-build-120] - 2026-10-02

### Added

- `edit_image` tool lets function-calling chat models without native image generation edit one current or earlier conversation image through a selected dedicated image model with vision
- Multiple-image selection from the Photo Library preserves selection order and prepares attachments before sending
- Attach Again action reuses conversation images as new pending attachments without saving them outside the app or changing the original message

### Changed

- Pending image attachments now show thumbnails with image previews instead of generic icons
- Delegated image generation and editing share one attempted request per user turn, preserving the limit and delivered images when restoring conversations or regenerating responses

### Fixed

- Pending drag-and-drop loads no longer add attachments or text to a different conversation after navigation or a data reset

## [1.7.20-build-118] - 2026-10-01

### Changed

- Agent text and vision rounds now stream reasoning and responses as they arrive, while native image-generation rounds retain their existing completion flow
- Agent streaming now groups interface updates and flushes pending content before completion, errors, or persistence checkpoints

### Fixed

- Streamed tool calls are reconstructed and validated before execution, rejecting incomplete responses, malformed fragments, and duplicate call identifiers
- SSE parsing now preserves tool arguments across data fields with or without a space, multiline events, and LF, CRLF, or CR line endings
- Provisional text and reasoning are discarded as soon as tool calls are detected, preventing failed tool rounds from being saved as assistant answers

## [1.7.15-build-117] - 2026-09-24

### Fixed

- Image generation with GPT Image models no longer fails because of an unsupported response format parameter

## [1.7.10-build-115] - 2026-09-19

### Changed

- Build compatibility with Xcode 27 and the iOS 27 and macOS 27 SDKs
- Tag filter chips in the conversation list now render with Liquid Glass on macOS, matching iOS and iPadOS
- Onboarding actions now use Liquid Glass button styles on macOS, matching iOS and iPadOS
- The remote banner now animates into view on macOS with the same transition used on iOS and iPadOS

### Fixed

- The conversation list no longer shows a duplicate separator between the tag filter bar and the conversation sections
- The Models screen no longer repeatedly requests model data when its SwiftUI task restarts
- **Minor bug fixes**

## [1.7.5-build-110] - 2026-09-15

### Added

- Markdown footnotes with numbered references and multiline notes collected at the end of assistant responses
- Native subscript and superscript rendering for `<sub>` and `<sup>` tags across Markdown text, including formatted links
- iPad sidebar conversation search with results in the main area, empty-query guidance, and direct chat navigation that dismisses search focus while preserving the query

### Changed

- Reduced spacing between user and assistant messages and brought timestamps closer to message content
- Consolidated assistant message metadata and Listen and Regenerate Response actions into a compact, adaptive row

### Fixed

- Markdown tables now support optional outer pipe delimiters in headers and rows
- Escaped pipes in Markdown tables now remain inside their cells, including within inline code
- Markdown tables no longer consume following headings, lists, quotes, images, code blocks, or footnote definitions containing pipes
- **Minor bug fixes**

## [1.7.0-build-105] - 2026-09-11

### Added

- Image generation models with vision now accept one or more image attachments through LiteLLM's image editing endpoint on iOS, iPadOS, and macOS
- Image and Vision section with independent optional default models, including shared selections for compatible dual-capability models
- `analyze_images` tool lets function-calling chat models without native vision ask a selected specialist about current or earlier image attachments
- `generate_image` tool lets function-calling chat models without native image generation create images through a selected specialist without switching models or conversations
- Image tool progress now identifies the operation and specialist model in the chat composer
- Tools section in Settings lists OpenClient's built-in tools alphabetically by localized name, with technical names, clear descriptions, and individual enable switches that remember your choices

### Changed

- Native vision and image generation take priority over delegation, while unavailable specialist selections remain saved without automatic replacement
- Model discovery now recognizes image generation from LiteLLM's optional output-modality metadata without changing the model's chat transport
- Models without native vision receive image references instead of image bytes throughout conversation history and context compaction
- Generated tool images are attached and saved in the current conversation as soon as they arrive, while private chats keep them only in memory
- Delegated generation permits one attempted request per turn, with longer image-generation timeouts to accommodate slower models

### Fixed

- The Models screen now automatically selects and saves the first available text-to-speech model when no valid selection exists, including when only one model is available
- The Models screen now automatically selects and saves Apple speech recognition when no valid speech-to-text selection exists, including when Apple is the only available option
- Regenerating an image now reuses the original prompt and reference images
- Native chat image responses now preserve the decoded image format and support image-only agent answers
- Native agent images are published before paced text so stopping the response does not discard an image already received

### Security

- Image analysis resolves only attachment IDs from the captured conversation and treats analysis and OCR output as untrusted data
- Specialist requests capture their server configuration and revalidate model selection, conversation identity, and availability before returning results

## [1.6.50-build-102] - 2026-09-09

### Changed

- Redesigned onboarding on iOS, iPadOS, and macOS with a clearer server setup form, progress feedback, and improved accessibility
- Adaptive chat composer now places attachment and tool controls above the text field when horizontal space is limited
- Chat messages and composer now share a centered, width-limited column on larger iPad and Mac windows
- Refined chat message spacing and metadata contrast with a compact layout for Listen and Regenerate Response actions
- Chat error notices now use a rounded secondary surface with clearer text and a red warning icon
- Pending attachments now use clearer filename truncation and larger accessible removal controls on iOS
- Message attachments now wrap onto multiple rows while preserving their order and alignment
- Code blocks now use refined header styling and more horizontal padding
- Conversation history and search results now use two-line titles, secondary metadata below previews, and platform-specific row spacing
- Conversation model and tag badges now wrap onto multiple rows when horizontal space is limited
- History, search, and model lists now use centered, width-limited layouts on larger iPad windows
- Model rows now feature clearer name and provider hierarchy, compact capability badges, and accessible selection indicators
- Model information buttons and voice controls now use platform-specific sizing and refined visual spacing
- Model details now provide clearer long-name presentation, monospaced numeric values, and an aligned macOS sheet header
- Server settings now use persistent field labels and native macOS connection and save buttons with clearer visual hierarchy
- Personalization destinations now have visual chevrons, while notification and reset actions use native macOS buttons
- Personal Context fields now have stable accessibility labels, a more compact name field, and clearer character counters
- Memory entries now use more legible metadata and compact native macOS editing controls, with more initial space in the memory editor
- Prompt template editors now use clearer field headings and make better use of the available vertical editing space
- iCloud data management now uses clearer action styling and a full-width macOS form that keeps its scrollbar at the content edge
- Manage iCloud Data now opens in a sheet with a Done button on iOS, iPadOS, and macOS
- Settings destination rows now use consistent chevrons for internal content and external-link indicators for actions that leave the app
- macOS Settings sheets and their nested editors now use a fixed 700-by-500-point size
- macOS web sheets now use a fixed 700-by-500-point size instead of minimum dimensions
- Help feature tips now group the explanation and a shorter reset button in a single block without a separator between them
- Improved VoiceOver labels, state descriptions, and accessible actions across chat, settings, models, image previews, and widgets on iOS, iPadOS, and macOS

### Fixed

- Help now provides an explicit Done button on iOS, iPadOS, and macOS
- Markdown table headers and rows now share column widths to keep cells aligned
- Attachment-only user messages no longer display an empty tinted text bubble
- Blockquote accent bars now follow the text height instead of stretching the quote and leaving excessive blank space
- Voice selection controls are no longer nested inside the model selection button, keeping them independently accessible

## [1.6.45-build-97] - 2026-09-07

### Fixed

- Memory list items now place their enable switch below the content so longer text can use the full row width
- Message text can now be partially selected and copied without the message actions menu intercepting the gesture
- macOS onboarding now fully covers the Home screen and its navigation toolbar

## [1.6.40-build-94] - 2026-08-30

### Added

- Ten new themed app icons for Halloween and Christmas on iOS and iPadOS

### Changed

- macOS menu bar chat now appears only with a valid saved server configuration and uses a native brain SF Symbol
- New Chat and Private Chat shortcuts now consistently use Command-N and Shift-Command-N without conflicting with standard macOS actions

### Fixed

- Open in App from the macOS menu bar now persists and opens the current conversation, recreating or restoring the main window when needed
- Menu bar chat handoff now prevents unsent drafts, pending attachments, recordings, and empty streaming placeholders from being lost

## [1.6.35-build-90] - 2026-08-28

### Added

- App icon selector in Settings with 20 designs on iOS and iPadOS
- Native continued-processing Live Activity for model responses on iOS and iPadOS, with progress for reasoning, tool use, image generation, and saving

### Fixed

- Chat context usage now retains LiteLLM's reported prompt-token count and estimates only the newly generated response, falling back to local estimation when usage is unavailable
- Automatic chat context compaction now persists summaries before the first overflowing request and rolls back pending summaries when saving, cancellation, or background expiration interrupts the operation
- Agent-mode context estimates now include the actual agent system instructions
- Long-chat scrolling no longer refreshes the full chat scene as visible messages change, improving manual navigation responsiveness
- Manual scrolling during response streaming now keeps message presentation stable until scrolling ends, then displays buffered updates together

### Security

- Compacted conversation summaries are now size-bounded and isolated as untrusted data before being reused in model prompts

## [1.6.30-build-85] - 2026-08-23

### Added

- Native macOS WidgetKit extension with the same seven conversation and action widgets available on iOS and iPadOS
- New Chat system control and widget search navigation on macOS

### Changed

- Chat streaming now batches text and reasoning display updates to reduce redundant Markdown rendering while preserving response content and event order

### Fixed

- Chat auto-scroll now uses a stable bottom edge without geometry feedback, preserving responsive streaming and manual history navigation
- Agent-mode final responses now emit bounded cooperative chunks without blocking the interface
- Assistant Markdown is now rendered once outside the main actor instead of being reparsed during every streamed frame
- The blinking streaming cursor no longer changes message geometry on each visibility cycle

## [1.6.25-build-76] - 2026-08-19

### Added

- **Remote Tip Jar control** — Remote Config can now show or hide the Buy Me a Coffee option in Settings
- **Message timestamps** — chat messages now show their localized time outside the message surface
- **Floating chat date** — a centered date indicator appears while manually scrolling through conversation history

### Fixed

- **Minor bug fixes**

## [1.6.20-build-74] - 2026-08-15

### Added

- **MCP permissions and approval** — users can set permissions per tool or for an entire server and review requested MCP calls together before execution
- **Project support options** — Settings now offers optional monthly and annual subscriptions alongside one-time coffee purchases, without locking any features

### Changed

- Agent workflows now allow up to 300 seconds of active processing and 15 rounds for longer multi-tool tasks

### Fixed

- GitHub MCP tools using standard JSON Schema constraints are now available to the model and executable through the approval flow
- Conversation widgets now use more compact typography and balanced header spacing to prevent compressed or crowded layouts

## [1.6.15-build-71] - 2026-08-13

### Added

- **iCloud data management** — Settings now shows a privacy-safe inventory and supports durable deletion of individual synchronized records or all cloud data
- **iCloud runtime status** — Settings now reports checking, synchronizing, pending-download, unavailable, failed, and last-successful synchronization states
- **iCloud account-change protection** — synchronization requires explicit approval before associating local data with a different iCloud account

### Changed

- **Complete iCloud reconciliation** — conversations, attachments, personal context, memory, and prompt templates now use consistent conflict, recovery, deletion-marker, and purge semantics
- **Cloud synchronization lifecycle** — automatic observation, foreground refresh, manual synchronization, and enablement preflight now share one authoritative runtime coordinator

### Removed

- Default system prompt restriction that discouraged structured response formats unless explicitly requested

### Fixed

- Stale devices can no longer resurrect records removed by individual deletion, delete-all markers, or global purge operations
- Equal-revision conflicts preserve losing representations for recovery and converge deterministically across devices
- iCloud serialization now preserves canonical date precision across local files, cloud files, deletion markers, and retries
- Pending iCloud downloads and partial category failures no longer overwrite valid local or cloud data

## [1.6.10-build-67] - 2026-08-09

### Added

- **Dedicated image-generation models in chat** — routes LiteLLM models with `image_generation` mode through `/images/generations` and persists generated images as assistant attachments
- **Static remote configuration** — loads and caches the Firebase Hosting configuration used by iOS and macOS at launch
- **Mandatory updates** — blocks access when Remote Config requires a newer app version and links to the configured update URL
- **Optional update notifications** — shows a native alert on Home with actions to postpone or open the configured update URL
- **Maintenance mode** — displays a blocking launch screen on iOS and macOS while remote maintenance mode is enabled
- **Remote Home banners** — shows localized, platform-targeted announcements with persistent dismissal and actions for links, feedback, and tips

### Fixed

- RAW images selected from the photo library are now converted to size-limited JPEG attachments instead of being silently omitted from requests
- Image-generation requests now allow LiteLLM's documented 10-minute timeout without extending the 60-second timeout used by regular API requests
- Conversation refresh and foreground activation now synchronize iCloud changes before reloading the local list
- External iCloud conversation changes now trigger a cloud merge instead of only reloading local storage
- Pending iCloud conversation downloads now receive one delayed synchronization retry
- The iCloud metadata observer now establishes its baseline after initial gathering without discarding the first subsequent change
- Delete-all markers are now included in iCloud conversation change observation
- Conversations created by earlier app versions now sync when message favourite metadata is absent

## [1.6.5-build-66] - 2026-08-01

### Fixed

- **Minor bug fixes**

## [1.6.2-build-65] - 2026-08-01

### Added

- **Pinned Conversations widget** — shows pinned conversations in medium and large widget sizes with direct links back to each chat
- **Continue Chat widget** — opens the most recently updated conversation from medium and large widget sizes
- **Tagged Conversations widget** — shows conversations filtered by a tag selected in the widget configuration, in medium and large sizes
- **Privacy-sensitive widget content** — marks conversation titles, previews, and timestamps for system redaction in protected contexts

## [1.6.1-build-64] - 2026-07-31

### Changed

- **LiteLLM MCP discovery** — fetches tool descriptions and recursive input schemas for each configured server instead of relying only on the server allow-list
- **MCP tool identity** — separates LiteLLM `server_id`, display name, raw tool name, and model-facing function name across discovery, settings, and agent execution
- **Conversation loading** — displays local conversations before synchronizing with iCloud and then applies any synchronized changes

### Fixed

- MCP calls now use the LiteLLM `server_id` and raw tool name, including when a server's technical ID differs from its display name
- Existing MCP tool selections migrate from display-name IDs to stable server-ID-based IDs
- Partial MCP discovery failures retain previously loaded tools from unavailable servers
- MCP discovery now keeps servers and tools available when LiteLLM returns an optional or provider-specific input schema
- MCP tool discovery now builds the LiteLLM `server_id` query URL correctly
- Initial conversation loading no longer performs redundant refreshes from SwiftUI lifecycle events or the first iCloud metadata update

### Security

- MCP arguments are limited and validated as JSON against discovered schemas before execution
- MCP error and HTTP response logging no longer includes response payload content

## [1.6.0-build-63] - 2026-07-29

### Added

- **Full markdown block rendering** — blockquotes (`>`), horizontal rules (`---`), task lists (`- [ ]` / `- [x]`), unordered and ordered lists with nesting, markdown images (`![alt](url)`), and tables (`| col |`) are now parsed and rendered natively in assistant messages, replacing the previous inline-only markdown support
- **`MarkdownParser` extended** — new `MessageBlock` cases for `.blockquote`, `.taskList`, `.unorderedList`, `.orderedList`, `.horizontalRule`, `.image`, and `.table`; each with dedicated SwiftUI views

### Fixed

- **Minor bug fixes**

## [1.5.0-build-62] - 2026-07-26

### Added

- **Steering messages while streaming** — send a follow-up message while the model is still generating; the current stream is cancelled, the partial response is preserved, and the new message is sent with full conversation context
- **MCP (Model Context Protocol) tools** — connect to MCP servers configured on your LiteLLM backend to give the model access to external tools like GitHub, filesystems, databases, and more
- **Server-first UI**: browse servers (name, description, enabled/total tools), then drill into each to enable or disable individual tools with a master toggle
- **Discovery**: servers and their tools are discovered automatically from the LiteLLM API; the same server and tool list is available in both the chat sheet and the Settings MCP section
- **Execution**: enabled tools are embedded in the agent tool-calling loop as standard `ChatToolProtocol` instances and executed through the LiteLLM MCP REST API
- **Collapsible actions bar** — attachment, web search, and MCP buttons now reside behind a single expandable `+` / `×` toggle; actions auto-collapse after use or when sending a message, and a subtle accent dot indicates an active action when collapsed
- **MCP servers TipKit tip** — a contextual popover introduces the MCP servers feature when it becomes available, following the same pattern as the existing feature tips

## [1.4.6-build-61] - 2026-07-24

### Fixed

- **Minor bug fixes**

## [1.4.5-build-59] - 2026-07-15

### Added

- **Conversation backup and restore** — export full, versioned JSON backups with portable attachments; restore them safely on another device as copies with preserved branch relationships, validation, rollback, and an import summary
- **Private Chat** — launch a private chat that retains messages, attachments, generated images, web-search results, and agent activity only in memory; it never saves or syncs conversations and never reads or modifies personal memory
- **Context usage indicator** — shows estimated input tokens, compacted and excluded messages, the model context limit, and usage percentage above the chat composer
- **Manual context window** — configure a per-conversation context limit for OpenAI-compatible servers that do not expose LiteLLM model metadata
- **Conversation compaction** — preserves long chats by incrementally summarizing older context while retaining the complete visible and exportable transcript
- **Contextual feature tips** — native TipKit popovers explain model selection, attachments, message actions, web search, chat options, Private Chat, context usage, memory, and conversation organization without adding actions inside the tips
- **Tip discovery controls** — tips appear only when their related feature is available, are invalidated after use, respect an hourly global frequency, and can be enabled again from Help

### Changed

- **Context-aware chat requests** — replaced the fixed 50-message limit with a budget based on available context, the effective system prompt, tools, a bounded safety margin, and recent complete conversation turns
- **Agent context safeguards** — cap iterations, tool calls, and tool-result size so agent workflows retain room for a final response
- **Reasoning disclosure behavior** — active reasoning opens automatically, collapses when the answer begins or streaming ends, respects manual changes during the current response, and starts closed when reopening a chat
- **Launch presentation** — keeps the launch state visible for a short minimum duration before presenting onboarding or the main interface

### Fixed

- Conversation compaction now advances an incremental cursor, safely invalidates summaries after edits and branches, and respects model output limits
- Context usage and agent tool rounds now budget the constructed request payload against known or manually configured context limits
- Context selection now preserves continuous complete turns and reports oversized current messages instead of silently sending older history
- Agent mode now supports multiple tool rounds, cumulative usage, a global timeout, and persisted assistant/tool transcripts
- Conversation imports and exports now reject invalid context windows and inconsistent summary cursors
- Completed responses are persisted before asynchronous compaction, preventing stale summaries from overwriting newer chat state

## [1.4.4-build-56] - 2026-07-12

### Changed

- **Chat reliability hardening** — synchronized visible and persisted conversation history; isolated streaming tasks per conversation; added cancellation safeguards for agent responses and tool loops; routed edit and regeneration through agent mode when applicable
- **Chat payload limits** — limits outgoing history to 50 messages, images to 5 MB, and PDFs to 20 pages or 100,000 extracted characters
- **Automatic memory policy** — agent memory storage now targets durable user preferences, constraints, and ongoing projects; excludes secrets, temporary details, inferences, and tool/web output
- **Private export and diagnostics** — export is generated by the ViewModel and shared as JSON text without temporary files; message content and web-search queries are excluded from diagnostic logs
- **Widget refresh efficiency** — conversation snapshots are reconciled when conversations load and WidgetKit refreshes only the Recent Conversations widget when its data actually changes; model colors are now stable across widget executions
- **Conversation iCloud synchronization** — conversations now reconcile local and iCloud Drive copies safely, restore cloud attachments, observe remote conversation changes, and provide a manual Sync Now action with visible status in Settings

### Fixed

- **Chat flow consistency** — allow messages with attachments and no text; prevent invalid regeneration from a trailing user message; require a configured search tool and function-calling model before enabling web search
- **Widget and Control Center reliability** — existing local conversations now populate the Recent Conversations widget after launch; New Chat Control Center requests expire after five minutes and are consumed only once
- **Conversation sync resilience** — sync activation no longer treats an empty cloud directory as a deletion, offline deletions persist as tombstones, and deleted conversations do not reappear after later reconciliation

## [1.4.3-build-55] - 2026-05-23

### Fixed

- **Minor bug fixes**

## [1.4.2-build-52] - 2026-05-04

### Fixed

- **Minor bug fixes**

## [1.4.1-build-50] - 2026-04-29

### Added

- **Buy Me a Coffee tip jar** — new in-app purchase sheet accessible from Settings; offers three one-time consumable options (Small, Medium, Big Coffee) via StoreKit 2; features a 3-card layout (large featured card + two smaller cards), confetti cannon on successful purchase, and a clear disclaimer that the purchase is voluntary and unlocks nothing — the app remains fully free and open source
- **Search tools discovery** — new `GET /v1/search/tools` integration; Settings → Web Search now includes a "Load Available Tools" button that fetches the list of search providers configured in the LiteLLM server and presents them in a `Picker`; previously required manual entry of the tool name; auto-selects the first tool if the saved name is no longer in the returned list
- **Globe button red when unconfigured** — the web search toggle in the chat input bar now turns red when no search tool is configured (in addition to when the model doesn't support it), providing clear visual feedback that web search needs to be set up first
- **Privacy screen (iOS)** — new toggle in Settings → Privacy: "Hide Content in App Switcher"; when enabled (default), app content is replaced by a blurred overlay with the app icon when the app moves to the background or the App Switcher is opened, mimicking the behaviour of banking apps; implemented via `PrivacyScreenView` overlay driven by `scenePhase` changes in `OpenClientApp`
- **Reasoning (thinking) streaming for agent mode** — `ChatCompletionResponse.Message` now carries an optional `reasoningContent` field; `AgentStreamUseCase` yields reasoning tokens as chunked `.reasoning` events alongside content tokens, enabling real-time display of model thinking in the UI
- **Empty assistant message handling** — when streaming completes with an empty assistant message, `ChatViewModel` removes the blank bubble and shows a localized error; `ChatRepository` decoder catches individual line errors without killing the SSE stream

### Changed

- **`ConversationsOverviewWidget` header buttons** — replaced the `plus` SF Symbol with `square.and.pencil` (matching the "New Chat" button in the Chats scene toolbar); added a new `magnifyingglass` search button to the left of it, deep-linking to `openclient://search`
- **Web search tool name default** — removed hardcoded `"brave-search"` default; the saved tool name now defaults to `""` so users without a search provider configured are not misled
- **Chat message area layout** — horizontal padding increased from 16 to 20 pt and max width set to infinity for a wider reading area
- **Stream decoding resilience** — `ChatRepository` streaming decoder catches and logs individual SSE line errors without terminating the entire stream

### Fixed

- **Empty assistant message removed** — streaming responses that finished with no content and no reasoning content were silently kept as blank bubbles; they are now removed and a localized error is shown to the user

## [1.4.0-build-45] - 2026-04-24

### Added

- **Control Center toggle (iOS 18+)** — new `NewChatControlWidget` (`ControlWidget`) in the `WidgetsExtension` target; adds a "New Chat" button with a `bubble.left.fill` SF Symbol to the iOS Control Center; powered by `NewChatControlIntent` (`AppIntent`, `openAppWhenRun = true`); the user adds it manually via Settings → Control Center → Customize Controls
- **WidgetKit widgets** — four home-screen widgets available in the widget gallery under "OpenClient":
  - `NewChatWidget` (small) — one-tap shortcut to open a new blank conversation; deep-links via `openclient://new-chat`
  - `SearchWidget` (small) — one-tap shortcut to open the search screen; deep-links via `openclient://search`
  - `QuickActionsWidget` (medium) — two-row widget with "New Chat" and "Search" actions side by side, each with icon, label, subtitle, and chevron
  - `ConversationsOverviewWidget` (medium / large) — shows the 2 (medium) or 6 (large) most recent conversations with title, relative timestamp, message preview, and a model-color dot; header includes a "New Chat" shortcut; data synced from the main app via App Group (`group.com.artcc.openclient-llm`)
- **App Group data sync** — `AppGroupStore` writes a `[WidgetConversation]` snapshot to the shared `UserDefaults` suite after every conversation save, delete, or delete-all; `WidgetCenter.shared.reloadAllTimelines()` is called automatically so widgets update without user action
- **vLLM provider support** — models served via `hosted_vllm/` or `vllm/` prefixes are now recognised as local providers; correctly classified as Local, displayed with the name "vLLM" and the vLLM logo, and their capabilities (including function calling) are read from the LiteLLM `/model/info` response

### Fixed

- **`ConversationsOverviewWidget` missing row** — `ConversationRepository.updateWidgetSnapshot()` was calling `.prefix(5)` while the large widget expected up to 6 entries; synced both sides to 6 so the systemLarge widget no longer shows an empty gap at the bottom

## [1.3.1-build-42] - 2026-04-20

### Fixed

- Minor bug fixes and improvements

## [1.3.0-build-36] - 2026-04-19

### Added

- **Drag & Drop into chat** — the chat content area now accepts content dragged from other apps (Split View, Stage Manager, Finder on macOS); no new UI elements — the drop zone is the whole chat area and the system provides the standard drag-over highlight automatically:
  - Plain text → pre-fills the message input field
  - Images (JPEG / PNG / HEIC / generic) → added as a pending image attachment
  - PDF files → added as a pending PDF attachment
  - File URLs (e.g. from Finder) → inspected by extension; images and PDFs are handled, other types are silently ignored
  - `ChatDropModifier` — `ViewModifier` applied to `loadedView` in `ChatView`; uses `.onDrop(of:)` with `NSItemProvider` async helpers wrapped in `withCheckedContinuation`; handles all four content families in a single modifier with no permanent layout changes
- **Apple Shortcuts integration** — three `AppIntent`s registered with `AppShortcutsProvider` so actions are available in the Shortcuts app, accessible via Siri, and composable in multi-step automations:
  - `NewConversationIntent` — opens the app and starts a new conversation; accepts an optional **Message** parameter that pre-fills the chat input (routes through the existing `URLSchemeManager.pendingAction = .chat(text:url:)` flow); without a message routes through `ShortcutManager.pendingAction = .newChat`
  - `SearchConversationsIntent` — opens the app with the conversation search field active (routes through `ShortcutManager.pendingAction = .search`)
  - `SendFileToChatIntent` — accepts an image or PDF file from Shortcuts, writes it to the App Group container via `ShareExtensionStore`, and triggers the existing Share Extension flow (`ShareManager.hasPendingShare = true`) so the file appears attached in a new conversation; unsupported file types throw a localized error
  - `OpenClientShortcutsProvider` — `AppShortcutsProvider` declaring the three shortcuts with Siri phrases containing `\(.applicationName)` as required; automatically discovered by the runtime, no explicit registration needed
  - `OpenClientIntentError` — `LocalizedError` enum with `.unsupportedFileType` and `.fileWriteFailed` cases used by `SendFileToChatIntent`
  - `ShareExtensionStore` (Shared target) extended with `save(_:)` and `writeAttachmentData(_:fileName:)` write methods, mirroring the existing write-side store in the ShareExtension target; required for `SendFileToChatIntent` to persist file payloads from within the main app process

### Changed

- **Terms of Service updated** (`docs/terms.html`, `docs/terms-app.html`) — rewritten to reflect the full feature set of the app: Vision, Speech-to-Text, Text-to-Speech, image generation, web search (via LiteLLM proxy), agent mode, iCloud sync, persistent memory, Share Extension, URL scheme, drag & drop, Apple Shortcuts, and Spotlight indexing; new dedicated sections for "Free App, Third-Party API Costs", "iCloud & Local Data", and "Estimated Costs"; "No Affiliation" expanded with Groq, Brave, and Tavily; "Limitation of Liability" extended to cover inaccurate search results and unintended agent actions
- **Privacy Policy updated** (`docs/privacy.html`, `docs/privacy-app.html`) — "Local-Only Architecture" replaced with a detailed "Local & iCloud Storage" section listing exactly what goes where (conversations to iCloud Drive, profile and memory to iCloud Key-Value Store, API keys to Keychain, Spotlight index local-only); "Server Communication" expanded with a full list of request types (chat, Vision, STT, TTS, image generation, web search, agent tool calls); new "Shared & Imported Content" section covering Share Extension, URL scheme, drag & drop, and Shortcuts; "Third-Party Services" section corrected — Votice SDK described accurately as an anonymous, opt-in feedback tool for bug reports and feature requests (not voice-related); Votice noted as an open-source project by the same author
- **Landing page redesign** (`docs/index.html`, `docs/css/style.css`) — full visual overhaul of the public website: sticky glass header with logo and Download CTA; hero section with radial glow, platform pill (iOS · iPadOS · macOS) below the app icon, and gradient title; feature grid updated to remove weak entries (Multi-platform, Liquid Glass Design, Multilingual) and replaced with Vision & Documents, Agent Mode, and Persistent Memory; sections with uppercase labels and wider container; footer simplified and centred

### Added

- **Custom URL scheme (`openclient://`)** — deep-link support for external apps, Apple Shortcuts, and browser links:
  - `openclient://chat?text=<text>` — opens the app and pre-fills the message input with the given text
  - `openclient://chat?url=<url>` — opens the app and pre-fills the message input with the given URL
  - `openclient://conversation?id=<UUID>` — navigates directly to an existing conversation by ID
  - `URLSchemeParser` — pure static parser that converts `openclient://` URLs into typed `URLSchemeAction` values
  - `URLSchemeManager` — `@Observable @MainActor` singleton holding the pending deep-link action until `HomeViewModel` can process it
  - `URLSchemeAction` — `Equatable & Sendable` enum with `.chat(text:url:)` and `.conversation(id:)` cases
- **Help screen** — new **Help** entry in Settings (Support section) presenting a `HelpView` sheet with three sections: Share Extension usage, URL Scheme with copiable example URLs, and Apple Shortcuts integration guide
- **Share Extension (iOS/iPadOS)** — system Share Extension (`openclient-llm-ShareExtension`) that receives text, URLs, images, and PDFs shared from any app (Safari, Telegram, Photos, Files…); creates a new conversation with the shared content already attached and opens the app directly via the `openclient://share` URL scheme

## [1.2.0-build-31] - 2026-04-18

### Added

- **Model detail sheet** — new `ModelDetailView` sheet accessible via an ⓘ button on each row in the Models screen; displays context window (max input / max output tokens), pricing (input / output cost per million tokens), provider, mode, and supported modalities; sections with no data are hidden automatically
- **Estimated conversation cost** — new section in the Chat Model Parameters sheet showing the accumulated estimated cost of the current conversation, calculated from token usage (`promptTokens × inputCostPerToken + completionTokens × outputCostPerToken`) across all messages; hidden when pricing data is unavailable
- `LLMModel` extended with four new optional fields: `maxInputTokens`, `maxOutputTokens`, `inputCostPerToken`, `outputCostPerToken`
- `ModelsRepository` and `FetchModelsUseCase` now propagate cost and context-window data from `GET /model/info` into every `LLMModel` instance
- Pinch-to-zoom gesture in `ImagePreviewView` (iOS/iPadOS): supports magnification up to 6×; double-tap resets zoom to 1×
- **Memory list** — new "Memory" section in Settings (Personalization) showing all saved memory items; each item displays its content, an enabled/disabled toggle, a source badge (You / Model), and creation date; users can add, edit, delete, and toggle individual items
- `MemoryItem` — new Codable + Sendable model with `id`, `content`, `isEnabled`, `createdAt`, and `source` (`.user` / `.model`) fields
- `MemoryManager` — new manager for memory CRUD; stores items in `Memory.json` synced to iCloud Documents via `CloudSyncManager`, falling back to `UserDefaults`; posts `memoryDidChangeExternallyNotification` on cloud updates
- `GetMemoryContextUseCase` — builds a `## Memory` block from all enabled items and injects it into every conversation's system prompt alongside the existing user profile context
- `save_memory` tool — new `ChatToolProtocol` tool registered in the agentic loop; when called by the model, creates a `MemoryItem` with `source: .model` and saves it to the memory store, making it visible immediately in the Memory settings screen
- `delete_memory` tool — new `ChatToolProtocol` tool registered in the agentic loop; when called by the model, finds the best-matching memory item by content (exact then substring, case-insensitive) and removes it; notifies the UI to refresh immediately
- `get_current_datetime` tool — new `ChatToolProtocol` tool registered in the agentic loop; returns the current date, time, weekday, and timezone from the user's device using `Locale.current` and `TimeZone.current`; no external APIs required
- `MemoryView` / `MemoryItemEditorView` — SwiftUI views for browsing and editing memory items (list, empty state, add/edit sheet, source badge, swipe-to-delete on iOS, inline buttons on macOS)
- `MemoryViewModel` — `@Observable @MainActor` ViewModel backing `MemoryView`; observes iCloud change notifications to keep the list in sync across devices

### Changed

- `UserProfileManager` migrated from `UserDefaults` blob to a `UserProfile.json` file in `DocumentDirectory`; one-time migration reads and removes the legacy `userProfile_data` key on first launch
- `MemoryManager` migrated from `UserDefaults` blob to a `Memory.json` file in `DocumentDirectory`; one-time migration reads and removes the legacy `memory_items` key on first launch
- Thinking disclosure in assistant messages now persists the user's open/close preference via `@AppStorage`; the block opens automatically during streaming and restores the saved preference once streaming ends
- "Rate the app" action in Settings now opens the App Store write-review sheet directly via `itms-apps://` URL on both iOS and macOS, replacing the unreliable `AppStore.requestReview` API
- `buildEffectiveSystemPrompt` now accepts a third `memoryContext` parameter; memory block is inserted between user profile context and the conversation system prompt
- `ToolRegistry.default()` now accepts a `webSearchEnabled` parameter; `save_memory`, `delete_memory`, and `get_current_datetime` are always registered; `web_search` is only included when the web search toggle is active
- The agentic loop is now entered whenever the selected model has `.functionCalling` capability, regardless of whether web search is enabled; previously it required web search to be active
- Agent system prompt updated to document the `save_memory`, `delete_memory`, and `get_current_datetime` tools; `web_search` instructions are only appended when the toggle is on
- `LLMModel.Capability` gains a new `.text` case used as a fallback badge when a model exposes no specific capabilities; shown in both the model row and the detail sheet
- `CloudSyncManager` protocol and implementation extended with `saveMemoryToCloud`, `loadMemoryFromCloud`, and `deleteMemoryFromCloud` backed by `Documents/Memory.json` in the iCloud container
- `ResetAppDataUseCase` now calls `memoryManager.deleteAll()` to wipe memory items on full data reset
- Agent system prompt updated to document the `save_memory` tool and when the model should use it

### Fixed

- Trailing padding in assistant chat messages reduced; `Spacer(minLength: 40)` replaced with `Spacer(minLength: 0)` so content extends to the 16 pt container margin
- Bottom padding added to the messages list so the last message breathes above the input bar

## [1.1.1-build-26] - 2026-04-16

### Added

- `AttachmentRepository` — new repository responsible for saving, loading, and deleting attachment files to/from disk (`Documents/Attachments/<conversationId>/<attachmentId>.<ext>`); large binary data is no longer stored inline in conversation JSON
- `AttachmentMigrationUseCase` — one-time migration that reads existing conversation JSON files, extracts base64-encoded attachment data, writes each payload to disk, and replaces the inline `data` field with a `fileRelativePath` reference; guarded by a `UserDefaults` flag so it only runs once
- `ExportConversationUseCase` re-embeds attachment binary data as base64 in exported JSON for portability across devices

### Changed

- `ChatMessage.Attachment` persists a `fileRelativePath` instead of raw `Data`; `init(from:)` is tolerant of legacy JSON (missing `fileRelativePath`) to support in-place migration
- `CloudSyncManager` copies attachment files to the iCloud Documents container alongside conversation JSON; deletion of a conversation or all data also removes the corresponding attachment folders from iCloud
- `LaunchViewModel` runs `AttachmentMigrationUseCase` at startup before onboarding check

### Fixed

- Chat scroll system rewritten: replaced dual-API conflict (`ScrollViewReader` + `.scrollPosition`) with a single `ScrollPosition` instance, eliminating white-screen flashes and erratic jumps caused by iOS reconciling two competing scroll authorities
- Auto-scroll during streaming now throttled to at most one update every 80 ms (down from ~50+ per second), preventing layout thrashing and mid-stream blank frames
- `onChange(of: messages.count)` no longer forces scroll-to-bottom when the user has scrolled up to read previous messages — scroll is only triggered when the user is already near the bottom
- Loading a conversation no longer produces a double-scroll bounce; a single `.task(id: conversation?.id)` trigger replaced the previous `scrollToBottomTrigger` toggle + `.task` race condition
- Keyboard-show handler migrated from `DispatchQueue.main.asyncAfter` to `Task { @MainActor in }`, making it safe within Swift Concurrency's structured task lifecycle
- `MarkdownParser.parse()` result cached in `@State` on `MessageBubbleView` and updated only when `message.content` changes, removing the repeated O(n²) re-parse on every SwiftUI render pass during streaming

## [1.1.1-build-25] - 2026-04-13

### Added

- **Rename conversation** — "Rename" option in the conversation list context menu (long-press on iOS/iPadOS, right-click on macOS) opens a native alert with a text field pre-filled with the current title; saving persists the new name immediately via `RenameConversationUseCase`
- `RenameConversationUseCase` — new use case that updates `Conversation.title` and `updatedAt`, then persists to `ConversationRepository`

### Infrastructure

- **macOS DMG workflow** (`macos-dmg.yml`) — new GitHub Actions workflow triggered on push to `main` that builds the macOS target, signs with a Developer ID Application certificate, notarizes via `xcrun notarytool`, staples the ticket, and publishes a signed `.dmg` as a GitHub Release under the tag `vX.Y.Z-macos`; all secrets (certificate, App Store Connect API key, provisioning profile, Votice credentials) handled via GitHub Actions secrets with no values exposed in logs

## [1.1.0-build-20] - 2026-04-10

### Added

- **Media & Files gallery** — "Media & Files" entry in the chat toolbar menu opens a sheet with two sections: images displayed in a `LazyVGrid` of square thumbnails (rendered from persisted `Data`, no network required) and documents listed by file name and date; tapping an image opens `ImagePreviewView`; tapping a document opens a `PDFPreviewView` powered by `PDFKitRepresentable` (iOS & macOS); both support a "Go to message" button that dismisses the sheet and scrolls to the originating message
- **Favourite messages** — long-pressing any message shows a context menu option to mark/unmark it as a favourite (`isFavourite: Bool` in `ChatMessage`, persisted via `Codable` + `FileManager`); "Favourites" entry in the chat toolbar menu opens `ChatFavouritesView`, a sheet listing all favourited messages with role icon, text preview, and date; tapping a row scrolls directly to the message
- **macOS menu bar companion** — persistent `NSStatusItem` (`message.circle.fill`) in the macOS menu bar that opens a 380×540 `NSPopover` containing a full `ChatView` with streaming; "Open in App" button activates the main window; state (model, API key, base URL) shared via existing managers; initialised through `AppDelegate` + `@NSApplicationDelegateAdaptor`

### Changed

- Chat toolbar unified: the three individual action buttons (`square.and.arrow.up`, `slider.horizontal.3`, `text.bubble`) replaced by a single `Menu` with `ellipsis.circle` label on both iOS and macOS — options listed alphabetically: Export, Favourites, Media & Files (conditional on attachments), Model Parameters, System Prompt
- `scrollToFavouriteId` renamed to `scrollToMessageId` in `ChatView` to serve both Favourites and Media & Files scroll-to-message navigation

## [1.0.1-build-19] - 2026-04-09

### Added

- Ollama model capability detection via `litellm_params.model` prefix fallback — when `model_info:` is absent in LiteLLM config, the provider is inferred from the `ollama/` or `ollama_chat/` prefix; capabilities are supplemented via Ollama's native `/api/show` using the `api_base` from `litellm_params`

### Changed

- Capability tags in the model list cell are now sorted alphabetically by label

### Fixed

- Ollama capability detection failed when `model_info:` block was omitted from LiteLLM `config.yaml` — the app now falls back to `litellm_params.model` prefix to identify Ollama-backed models
- Ollama `/api/show` requests used `host.docker.internal` (from `litellm_params.api_base`) which is unreachable from the client device — fixed by using the IP configured in `api_base`; `LiteLLM.md` updated to document this requirement

## [1.0.1-build-18] - 2026-04-08

### Added

- Background streaming continuation — when the app moves to background while a model is responding, the stream continues using `UIApplication.beginBackgroundTask` (up to ~30 s); the partial response is saved and a local notification is sent when the response completes or the time budget expires
- `BackgroundTaskManager` — iOS manager wrapping `UIBackgroundTaskIdentifier` lifecycle (`beginTask` / `endTask`) with a macOS no-op stub
- `LocalNotificationManager` — shared manager using `UNUserNotificationCenter` to schedule "Response ready" and "Response interrupted" local notifications
- `StreamingBackgroundUseCase` — use case that begins and ends the background task around streaming calls in `ChatViewModel`
- `NotifyStreamingCompletedUseCase` — use case that fires a local notification when streaming finishes while the app is in background, or unconditionally when the background time budget expires
- `NotificationPermissionUseCase` — use case that requests `UNUserNotificationCenter` authorization; called after the user completes or skips Onboarding (not at app launch)
- Non-blocking LiteLLM server detection via `GET /health/readiness` — shown after "Test Connection" or "Save" in Settings, and after "Test Connection" or advancing to the next step in Onboarding; displays an informational hint below the server field when the server is not identified as LiteLLM
- `CheckLiteLLMHealthUseCase` — fires a lightweight, non-blocking `GET /health/readiness` call and returns `true` only when the response contains the `litellm_version` field (exclusive to LiteLLM proxy)
- `showLiteLLMHint` flag in `SettingsViewModel.LoadedState` and `OnboardingViewModel.LoadedState` — set to `true` when the connected server is not identified as LiteLLM
- `checkLiteLLMHealth(serverURL:)` method on `OnboardingRepository` / `OnboardingRepositoryProtocol`
- Tool system prompt in agent mode — instructs the model about the `web_search` tool, when to use it, how to cite sources, and allows any response format (Markdown, lists, code blocks, etc.)
- `ToolExecutionResult` value type replacing the plain `String` return of tool execution — carries `text` and optional `searchResults: [LiteLLMSearchResult]?` so agent tool results can surface sources in the UI
- `AgentEvent.toolCallCompleted` now includes `searchResults: [LiteLLMSearchResult]?` so web search results from the agentic loop are propagated to `ChatMessage.webSearchResults` and displayed in the sources disclosure group

### Changed

- Web search simplified to a **single method**: agent loop with `web_search` tool via `/v1/search` — removed native `web_search_options` path entirely
- `WebSearchOptions` struct removed from `ChatCompletionRequest` along with the `webSearchOptions` field and its propagation through `ChatRepository`, `StreamMessageUseCase`, and `ChatViewModel+Streaming`
- `LLMModel.Capability.nativeWebSearch` removed — web search capability is now determined solely by `.functionCalling`
- `ModelsRepository` no longer maps `model_info.supports_web_search` to a capability
- Globe button in `ChatInputBarView` now checks only `.functionCalling` (accent = supported, red = unsupported)
- `streamWithWebSearch` reduced from 3 branches (agent / native / none) to 2 (agent / regular streaming)
- `SendMessageContext` no longer carries `providerName` — provider-specific routing eliminated

### Fixed

- Agent mode performed a redundant second LLM request after receiving a `finish_reason: "stop"` response — removed `streamFinalResponse()` and the final answer is now emitted directly from `choice.message.content` as a single token
- Web search sources were never shown after agent tool calls — `WebSearchTool` now returns results via `ToolExecutionResult`, which are merged into `ChatMessage.webSearchResults` by `applyAgentEvent`
- Regular OpenAI models (`gpt-5`, `gpt-4.1`, `gpt-5.4-mini`) no longer receive `web_search_options` that caused HTTP 400 — the native path was removed entirely
- Agent loop comment corrected from "responds in plain text" to "generates a natural response"
- Quick Action cold launch (app fully closed) never triggered navigation — `onChange(of: pendingAction)` does not fire on the initial value set by `SceneDelegate` before `HomeView` exists; added `.task` to `HomeView` that reads `pendingAction` on first appear and consumes it after a 300 ms stabilisation delay
- Quick Action "New Chat" navigation invisible when launched from a non-chats tab — `selectedTab = .chats` and `newChatShortcutTriggered` were dispatched in the same render frame; added a 350 ms async delay so the tab-switch animation completes before the navigation push fires

## [1.0.0-build-17] - 2026-04-06

### Added

- App icon quick actions on iOS and iPadOS: long-press the app icon to reveal "New Chat" (opens a blank conversation) and "Search" (navigates to the search tab) via `UIApplicationShortcutItem` declared statically in `Info.plist`
- `ShortcutManager` — `@Observable @MainActor` singleton tracking the pending `ShortcutAction` (`newChat`, `search`); consumed by `HomeView` via `@State`; wrapped in `#if os(iOS)`
- `AppDelegate` (iOS) — `UIApplicationDelegate` routing the system shortcut callback to `ShortcutManager.shared`; registered via `@UIApplicationDelegateAdaptor`; guarded with `#if canImport(UIKit)` as the macOS target also compiles `openclient-llm/App/`
- Spotlight search for iOS, iPadOS, and macOS: conversations indexed in CoreSpotlight on save and deindexed on delete; tapping a Spotlight result opens the app directly in that conversation via `NSUserActivity` continuation
- `SpotlightManager` — `nonisolated struct Sendable` using `CSSearchableIndex` to index/deindex conversations with title and a 160-character snippet of the last message; indexes run fire-and-forget on a background `Task.detached`
- `SaveConversationUseCase` calls `SpotlightManager.index` as a background side-effect after persisting
- `DeleteConversationUseCase` calls `SpotlightManager.deindex` after deleting
- `HomeView` handles `NSUserActivity` continuation from Spotlight via `.onContinueUserActivity(SpotlightManager.activityType)` on iOS, iPadOS, and macOS; handles `ShortcutManager.pendingAction` changes via `.onChange` on iOS

### Fixed

- Keyboard covering the bottom TextField in the Personal Context screen — removed `.ignoresSafeArea(.keyboard, edges: .bottom)` which suppressed SwiftUI's native keyboard avoidance in `Form`

### Changed

- Personal Context "Description" field character limit raised from 200 to 500

## [1.0.0-build-16] - 2026-04-05

### Added

- Apple on-device Speech Recognition as a built-in STT option — always available in the Speech to Text section of the Models screen without requiring a LiteLLM Whisper model
- `LLMModel.appleSpeechRecognition` sentinel (ID `apple-speech-recognition`, provider local, mode `.audioTranscription`) prepended to the STT model list at load and refresh
- `AppleSpeechRecognitionManager` wrapping `SFSpeechRecognizer` with on-device recognition and async permission request
- `AppleAudioTranscriptionRepository` implementing `AudioTranscriptionRepositoryProtocol` via `AppleSpeechRecognitionManager`
- `TranscribeAudioUseCase` now routes to Apple STT or LiteLLM based on the selected model ID
- Microphone button in the chat input bar is now always visible — Apple STT is used as fallback when no LiteLLM STT model is configured
- `NSSpeechRecognitionUsageDescription` permission key added to iOS and macOS targets
- `MockAppleSpeechRecognitionManager` test double
- 3 new unit tests covering Apple STT default selection and mic always-present behaviour
- Web browsing via LiteLLM Search API (≥ v1.78.7): globe button in the chat input bar triggers a `POST /v1/search/{tool_name}` call before each message and injects the top results as system context so the model can cite sources
- `WebSearchUseCase` (`WebSearchUseCaseProtocol`) and `SearchModels` (`LiteLLMSearchRequest`, `LiteLLMSearchResponse`, `LiteLLMSearchResult`) for the search pipeline
- `APIClient.searchRequest(toolName:body:)` method added to the protocol and implementation
- `ChatMessage.webSearchResults` field stores the search results associated with an assistant reply
- `ChatViewModel` extended with `isWebSearchEnabled` / `isSearchingWeb` state, `.webSearchToggled` event, and graceful fallback when search fails
- `ChatViewModel+WebSearch` extension with `toggleWebSearch()` and `buildWebSearchContext(results:)` (top-5 Markdown citations)
- `ChatInputBarView` globe button with active tint, "Searching the web…" `ProgressView` indicator above the input bar while the request is in flight
- `MessageBubbleView` shows a collapsible `DisclosureGroup` of sources (title + snippet + date) after the assistant reply when results are present
- Settings screen **Web Search** section: tool name field and max results stepper (1–20, default 10)
- `SettingsManager` extended with `webSearchToolName` / `webSearchMaxResults` keys
- `SettingsViewModel` extended with corresponding state, events, and persistence handlers
- `MockWebSearchUseCase` test double
- `WebSearchUseCaseTests` (5 tests) and `ChatViewModelTests+WebSearch` (6 tests)
- Agent mode (agentic loop) integrated transparently into the chat flow — automatically activated when web search is enabled and the selected model supports function calling (`finish_reason: "tool_calls"` → parallel tool execution → multi-turn loop); falls back to search-context injection for models without `.functionCalling` capability
- `AgentStreamUseCase` (`AgentStreamUseCaseProtocol`) with `AgentEvent` enum — drives the agentic loop (up to 10 iterations) using `withThrowingTaskGroup` for parallel tool execution and streaming the final answer via SSE
- `AgentLoopContext` internal value type grouping the loop's runtime parameters to keep function signatures within SwiftLint limits
- `ChatToolProtocol` — `Sendable` protocol defining a tool executable by the agent (`definition: ToolDefinition` + `execute(arguments:) async throws -> String`)
- `WebSearchTool` — implements `ChatToolProtocol`, executes `WebSearchUseCase` and formats the top results as a Markdown citation list
- `ToolRegistry` — dictionary-based tool registry with `execute(toolName:arguments:)` dispatch and a `static func default(webSearchUseCase:)` factory
- `ToolModels` — `ToolCall`, `ToolCallFunction`, `ToolDefinition`, `ToolFunctionDefinition`, `ToolParameters`, `ToolParameterProperty` Codable structs following the OpenAI tool-calling specification
- `ChatMessage` extended with `.tool` role, `toolCalls: [ToolCall]?`, and `toolCallId: String?` for agent tool-call messages
- `ChatCompletionRequest` extended with `tools: [ToolDefinition]?` and `toolChoice: String?`; `ChatCompletionMessage` extended with `toolCallId` and `toolCalls`; `ChatCompletionResponse.Message` extended with `toolCalls`
- `ChatRepository` extended with `agentCompletion(messages:model:parameters:tools:)` for non-streaming completions with tool definitions
- `ChatViewModel+Agent` extension — `performAgentStreaming` routes to the agentic loop; `applyAgentEvent` maps `AgentEvent` to `LoadedState` mutations
- `MockAgentStreamUseCase` test double and 11 new unit tests across `AgentStreamUseCaseTests` and `ChatViewModelTests+Agent`

## [1.0.0-build-15] - 2026-04-04

### Added

- Export conversations to JSON via share sheet — available from the chat toolbar (context menu in conversation list on macOS, share button in toolbar on iOS/macOS)
- Message editing — long-press any sent user message to edit its content and resend; all subsequent messages are removed and the conversation continues from the edited point
- Response regeneration — "Regenerate Response" button appears above the input bar after every complete assistant reply, allowing the user to request a new response to the same message
- Conversation branching — long-press any message (user or assistant) to fork the conversation from that point; the fork is a fully independent conversation with its own history up to the selected message; branch indicator (`arrow.branch`) shown on forked conversations in the list
- `ExportConversationUseCase` — encodes a `Conversation` to pretty-printed ISO 8601 JSON using `JSONEncoder`
- `BranchConversationUseCase` — forks a conversation at a given message, copying all preceding messages and saving the new conversation via `SaveConversationUseCase`
- `parentConversationId` and `branchedFromMessageId` fields on `Conversation` (optional, backward-compatible)
- `ChatView+ModelSelector.swift` and `ChatView+EditExport.swift` extensions to keep `ChatView.swift` under the 500-line SwiftLint limit
- `ChatViewModel+EditExport.swift` extension grouping all export, regenerate, edit, and branch logic
- `MockExportConversationUseCase` and `MockBranchConversationUseCase` test doubles
- 29 new ViewModel unit tests across `ChatViewModelTests+Export`, `+Regenerate`, `+Editing`, `+Branching`
- 14 new use-case unit tests across `ExportConversationUseCaseTests` and `BranchConversationUseCaseTests`
- Reload button in the chat list toolbar (macOS only), between the New Chat button and the search bar, matching the existing Models reload button design
- Pull-to-refresh in the Models screen (iOS/iPadOS), matching the existing pull-to-refresh in the chat list
- Provider logo images (OpenAI, Anthropic, Ollama, Gemini) shown on each model row in the Models list; models without a recognised logo fall back to a SF Symbol generic icon (`cpu.fill` for local, `sparkles` for cloud)
- `logoImageName` computed property on `LLMModel` mapping `providerName` to asset image names
- `genericLogoSystemName` property on `LLMModel.Provider` for fallback icons
- Poppins custom font family (9 weights) registered in iOS and macOS targets via `UIAppFonts` and `ATSApplicationFontsPath`
- `Font.poppins(_:size:relativeTo:)` extension wrapping `Font.custom(_:size:relativeTo:)` for Dynamic-Type-aware usage
- `PoppinsFont` enum with 9 cases matching font file names
- Poppins applied selectively to key UI elements: onboarding titles and primary action buttons, "How can I help you?" heading in chat empty state, conversation list section headers, model selector label in chat toolbar
- `CFBundleDisplayName = "OpenClient"` in macOS `Info.plist` so the app shows the correct name in Finder, Launchpad, and TestFlight installations
- `.xcodebuildmcp/config.yaml` project configuration for XcodeBuildMCP (simulator + macOS + ui-automation workflows, session defaults, telemetry disabled)
- Scroll-to-top and scroll-to-bottom Liquid Glass buttons in the chat messages view — each button only appears when its direction makes sense (scroll-up hidden when already at the top, scroll-down hidden when already at the bottom or during streaming auto-scroll)
- `"scroll-top"` anchor at the start of the messages `LazyVStack` to enable smooth animated scroll to the first message
- `isNearTop` state tracking in `ChatView` using `onScrollGeometryChange` with an 80 pt threshold
- Dedicated `SearchConversationsView` tab with `searchable(placement: .navigationBarDrawer(displayMode: .always))` — search bar is always visible when the tab is active; shows all conversations when no query is entered, filtered results otherwise
- `Tab(role: .search)` in `HomeView` iOS layout — the system automatically places the search icon at the trailing end of the tab bar, separated from the main tabs (same pattern as Telegram and Apple Music)
- `AppTab` enum (`chats`, `models`, `settings`) to track the selected tab and trigger SF Symbol animations
- SF Symbol animations on tab bar icons on iOS: `.bounce` on Chats (`bubble.left.and.bubble.right`), `.pulse` on Models (`brain.head.profile`), `.rotate` on Settings (`gearshape`) — each animation fires once on selection
- Speech-to-Text (STT) model selection in the Models screen — dedicated section listing STT-capable models; selection persisted via `selectedSTTModelId` in `SettingsManager`
- `selectedSTTModelId` property and related persistence methods added to `SettingsManager` and `SettingsManagerProtocol`
- `ChatViewModel` resolves the selected STT model ID alongside the TTS model ID when routing audio operations
- Regenerate response button shown inline on the last assistant message bubble in `MessageBubbleView`, in addition to the existing toolbar button
- `onForkCreated` callback on `ChatView` propagated through `HomeView` to navigate directly to the new conversation after branching
- Maximum tag limit of 3 enforced in `ConversationTagsView`; add button disabled once the limit is reached
- `Color.appAccent` extension returning `Color("AccentColor")` from the asset catalog — use instead of `Color.accentColor` for consistent branding on macOS regardless of the system accent setting
- `Notification.Name.appDataDidReset` constant centralised in `Core/Extensions/Foundation/Notification.Name.swift`

### Changed

- `WebContentView` macOS header redesigned: title is now centred using `ZStack`, Close button anchored to the trailing edge
- `WebContentView` iOS navigation bar uses `.navigationBarTitleDisplayMode(.inline)` so the title stays fixed alongside the close button rather than disappearing during page load
- `WebDestination.authorGitHub` title changed from the author's name to `"GitHub Profile"` (localized)
- Swipe-to-delete in the conversation list replaced `.onDelete` with `.swipeActions(edge: .trailing, allowsFullSwipe: false)` so the row does not animate away before the user confirms the delete alert
- `ConversationListViewModel.refresh()` now exposes an async `refreshAsync()` variant awaited by `.refreshable` to keep the spinner duration in sync with the actual reload
- `ModelsViewModel.refreshModels()` extracted shared network logic into `performRefresh() async`; `refreshAsync()` awaits it directly so the pull-to-refresh spinner lasts exactly as long as the network call
- Chat messages scroll view gains `.contentMargins(.top, 16, for: .scrollContent)` on macOS to avoid content starting flush against the toolbar
- Keychain queries updated to include `kSecUseDataProtectionKeychain: true` on all operations (get, set, delete) to use the modern Data Protection Keychain on macOS, which never prompts the user for a password
- `.gitignore` updated to exclude `.vscode/` directory
- `TabView` in `HomeView` switched from anonymous tabs to `Tab(value:)` with explicit selection binding to support per-tab symbol animations
- Models tab icon changed from `cpu` to `brain.head.profile` to better reflect AI model selection
- `ConversationListView` search bar removed; search is now handled exclusively by the dedicated search tab, fixing the bug where the search bar would disappear when editing conversation tags
- `ConversationListView` empty-filtered state for tag filter replaced with a dedicated `noTagResults` view (`tag.slash` icon) instead of reusing `ContentUnavailableView.search`
- Conversation tags sorted case-insensitively in `ConversationListViewModel`
- Tag filter bar repositioned above the conversation list rows in `ConversationListView`
- Resend button in the message edit sheet disabled when the edited text is empty
- Chat toolbar buttons apply glass effect and `contentShape` modifier for consistent appearance and hit area
- `ChatView` scrolls to the bottom automatically when a new message arrives
- Reset App Data button in Settings uses `.foregroundStyle(.red)` instead of a tinted button style
- Settings navigation buttons simplified to plain `Label` on macOS — chevron icon and explicit `.buttonStyle(.bordered)` modifiers removed
- Assistant message text blocks rendered using `interpretedSyntax: .inlineOnlyPreservingWhitespace` instead of `.full` — fixes all newlines and paragraph breaks being silently collapsed into spaces or removed, causing every response to appear as a single unformatted block of text regardless of model or provider
- Normalization regex (`\n` → `\n\n`) removed from `textBlockView` as it was redundant and broke adjacent list items with the new rendering option
- Prompt Library — a curated collection of built-in system prompt templates (Coding Assistant, Translator, Summarizer, Creative Writer, Data Analyst, Email Composer) accessible directly from the System Prompt editor in any conversation
- "Browse Library" button in `ChatSystemPromptView` — tapping it opens `PromptTemplatesView` as a sheet; selecting a template fills the system prompt field and closes the sheet automatically
- `PromptTemplatesView` — list with two sections (Built-in / Custom); tap a template to apply it; swipe-to-delete and Edit action on custom templates; toolbar `+` button to create new ones
- `PromptTemplateEditorView` — sheet for creating and editing custom templates with a title field and a full TextEditor for the prompt content; Save button disabled until both fields are non-empty
- `PromptTemplate` model — `Identifiable`, `Equatable`, `Codable`, `Sendable`; `isBuiltIn` flag distinguishes system templates from user-created ones
- `PromptTemplateRepository` — persists custom templates as individual JSON files in `DocumentDirectory/PromptTemplates/`; built-in templates are hardcoded with stable UUIDs and never written to disk
- `LoadPromptTemplatesUseCase`, `SavePromptTemplateUseCase`, `DeletePromptTemplateUseCase` — single-responsibility use cases for the prompt library feature
- `PromptTemplatesViewModel` — Event/State ViewModel coordinating load, save, and delete; built-in templates cannot be deleted (guard in `deleteTemplate`)
- `MockPromptTemplateRepository`, `MockLoadPromptTemplatesUseCase`, `MockSavePromptTemplateUseCase`, `MockDeletePromptTemplateUseCase` test doubles
- 11 unit tests in `PromptTemplatesViewModelTests` covering init state, load success/failure, create, edit (preserving id and createdAt), save failure, delete custom, guard against deleting built-ins, and delete failure

### Fixed

- macOS app name showing as the Xcode target name (`openclient-llm-macOS`) instead of `OpenClient` in Finder and TestFlight installations
- macOS Keychain access prompting for the user's login password on first launch; now uses Data Protection Keychain silently
- Chat responses from all models (cloud and local) appearing as a single unformatted text block with no line breaks — root cause was `AttributedString(markdown:options:)` with `.full` syntax discarding all newline characters from the character string

## [0.0.1-build-11] - 2026-04-02

### Added

- Initial project setup with Xcode and SwiftUI
- GitHub Copilot instructions for agent context
- Onboarding flow with server configuration wizard (URL, API key, connection test)
- Chat with real-time SSE streaming via LiteLLM API
- Model listing and selection from LiteLLM server
- Persistent model selection across sessions
- Settings screen with server configuration and connection testing
- Liquid Glass design language applied across the UI (iOS 26+)
- Glass effect on chat input bar, assistant message bubbles, onboarding elements
- Glass prominent buttons in onboarding flow
- macOS support with 3-column NavigationSplitView (sidebar → content → detail)
- macOS menu bar commands with `AppCommands` (⌘N New Chat)
- macOS minimum window size (800×600) with default size (1000×700)
- iPadOS adaptive split view layout in the Chats tab
- Keyboard shortcuts: ⌘N for new chat
- FocusedValues integration for menu bar ↔ view communication
- Local network access support (NSBonjourServices + NSLocalNetworkUsageDescription)
- Localization for 10 languages: English, Spanish, French, Italian, German, Portuguese (PT), Japanese, Dutch, Greek, Swedish
- Unit tests for all ViewModels, UseCases, and Repositories
- SwiftLint integration via SPM
- Dark Mode support with semantic colors and CodeBlockBackground asset
- ChatGPT-inspired visual redesign: assistant messages with sparkles avatar, user messages with glass accent bubbles, empty state with centered icon and suggestion chips
- ConversationStartersManager with 8 suggestion prompts, randomly showing 4 per session
- "Thinking..." indicator with pulse animation below assistant messages while waiting for first token
- Streaming cursor (█) inline at the end of the last text block during response generation
- Glass effect input bar with capsule shape and animated send/stop buttons
- KeychainManager for secure storage of server URL and API key using iOS/macOS Keychain Services
- ResetAppDataUseCase to clear all persisted data (Keychain + UserDefaults) on first launch
- Automatic migration from UserDefaults to Keychain for existing users
- `deleteAll()` method on SettingsManager for full data cleanup
- MarkdownParser utility that splits assistant message content into typed blocks (`.text`, `.codeBlock`)
- CodeBlockView with monospaced font, horizontal scroll, language label, and one-tap copy button (UIPasteboard / NSPasteboard)
- Full Markdown block rendering in assistant messages: headings (H1–H3), lists, blockquotes, bold, italic, inline code, and links via `AttributedString` with `.full` syntax
- `LLMModel.Provider` enum (`.local` / `.cloud`) with classification logic based on `litellm_provider` from `/model/info`
- Local vs Cloud sections in Models screen, each sorted alphabetically
- Dynamic model icon: `desktopcomputer` for local models, `cloud` for cloud models
- Smart auto-scroll in chat: follows new content only when the user is at the bottom; pauses when user scrolls up and resumes when they reach the bottom again
- Chat message area capped at 760pt max width, centered horizontally (better iPad/Mac layout)
- Conversation persistence: save/load conversations locally using Codable + FileManager (Documents/Conversations/)
- Conversation list screen with past conversations, swipe-to-delete, pull-to-refresh, and empty state
- New conversation creation from the conversation list, using the selected model from settings
- Configurable system prompt per conversation via toolbar sheet
- Copy/share messages: context menu on message bubbles with Copy and ShareLink actions
- Vision support: attach images from photo library; sent as base64 image_url content parts to the chat completions API
- Document understanding: attach PDFs; text extracted via PDFKit and sent as context to the chat completions API
- AttachmentPickerView with PhotosPicker (images) and fileImporter (PDFs) integration
- Multimodal content support in networking layer (text + image_url content parts in ChatCompletionMessage)
- ConversationRepository with FileManager-based CRUD (atomic writes, ISO8601 date encoding)
- ConversationListViewModel with Event/State pattern for conversation management
- Attachment model on ChatMessage (type, fileName, data) with Codable support
- Pending attachments bar in chat input area with remove capability
- Attachment thumbnails: image attachments shown as 120pt rounded previews inline in chat messages; PDF attachments shown as icon + filename cards with glass effect
- LogManager debug logging system with emoji-differentiated log levels — only active in DEBUG builds
- Auto-generated conversation titles from the first user message
- Auto-persistence of conversations after streaming completes
- Token usage display: prompt, completion, and total token counts shown below assistant messages after streaming completes
- `TokenUsage` model on `ChatMessage` with automatic accumulation from streamed chunks
- `totalTokens` property on `Conversation` for usage tracking across all messages
- Model parameters UI: `ChatModelParametersView` sheet with sliders for temperature (0–2), max tokens (100–32768), and top P (0–1)
- `ModelParameters` model persisted per conversation with sensible defaults (temperature 0.7, maxTokens 4096, topP 1.0)
- Model parameters passed to `ChatCompletionRequest` on every message send
- Search conversations: `.searchable()` modifier on `ConversationListView` with real-time filtering by title
- `filteredConversations` in `ConversationListViewModel` with case-insensitive search
- iCloud sync via `CloudSyncManager` using `NSUbiquitousKeyValueStore`-backed iCloud Documents container; newer-wins merge strategy on load
- iCloud sync toggle in Settings with `isCloudSyncEnabled` on `SettingsManager`
- Audio transcription (Speech-to-Text) as voice dictation in the chat input bar; microphone button appears automatically when a Whisper-compatible model is detected; tap to record, tap again to stop and transcribe; transcribed text populates the input field
- `AudioRecorderManager` for platform audio recording with `AVAudioRecorder`
- `AudioTranscriptionRepository`, `TranscribeAudioUseCase` for `POST /v1/audio/transcriptions`
- Multipart form data upload support in `APIClient` for audio file uploads
- Raw data request support in `APIClient` for binary audio responses
- Text-to-Speech: "Read Aloud" button on assistant messages with play/stop toggle
- `TextToSpeechRepository`, `SynthesizeSpeechUseCase` for `POST /v1/audio/speech`
- `AudioPlayerManager` for playback of TTS audio data with `AVAudioPlayer`
- Show Token Usage toggle: new "Chat" section in Settings to show or hide the token count below each assistant response; stored in `UserDefaults`
- Pinned conversations: pin/unpin via context menu; pinned conversations appear in a dedicated "Pinned" section at the top of the list; `isPinned: Bool` on `Conversation`; `PinConversationUseCase`; `ConversationSection` extended with `.pinned` period
- Conversation tags: free-text tags via `ConversationTagsView` sheet; `tags: [String]` on `Conversation`; `UpdateConversationTagsUseCase`; horizontal filter-chips bar above the list with one-tap tag filtering
- Personal Context (User Profile): name, description, and extra context configured in a "Personal Context" sheet in Settings; `UserProfile` model persisted by `UserProfileManager` via `NSUbiquitousKeyValueStore` with `UserDefaults` fallback; profile injected into every conversation's effective system prompt via `ChatViewModel.buildEffectiveSystemPrompt()`
- `ChatInputBarView`: dedicated file for the chat input bar (text field, attachment menu, send/stop/mic/recording buttons, `AudioRecorderManager`), extracted from `ChatView` to keep both files under the 500-line SwiftLint limit
- Mock test doubles for all UseCases, Repositories, and Managers (164 unit tests total)

### Changed

- Settings screen: merged Connection and Save sections into a single Server section
- SettingsManager now delegates server URL and API key storage to KeychainManager instead of UserDefaults
- LaunchViewModel resets all app data when onboarding has not been completed (first launch / reinstall)
- `FetchModelsUseCase` now propagates `provider` from `/model/info`, with `owned_by` as fallback
- `ModelsRepository.fetchModelInfo()` maps `litellm_provider` to `LLMModel.Provider`
- ChatViewModel rewritten to support conversation lifecycle (create, load, persist, auto-title)
- ChatView updated with system prompt sheet, attachment pickers, and conversation loading
- HomeView: iOS uses TabView with NavigationStack (iPhone) / NavigationSplitView (iPad); macOS uses 3-column NavigationSplitView; `ModelsView` and `SettingsView` render in the `detail` column with `columnVisibility` switching to `.doubleColumn`
- MessageBubbleView: replaced text badges with image thumbnails (120pt rounded) and document cards; added context menu actions and TTS speak/stop button on assistant messages
- ChatCompletionRequest.content now supports multimodal encoding (text string or array of content parts)
- ChatRepository builds multimodal messages with base64 image and PDF text extraction
- `ChatRepository` returns `StreamChunk` (text + optional `TokenUsage`) instead of plain `String` tokens
- `StreamMessageUseCase` accepts optional `ModelParameters` for per-request parameter customization
- `ConversationRepository` integrates `CloudSyncManager` for automatic upload/download on save/load
- `SettingsViewModel` handles `cloudSyncToggled` event; `SettingsView` includes iCloud Sync section
- `APIClient` protocol extended with `multipartRequest` and `rawDataRequest` methods
- Audio transcription redesigned from a standalone tab into voice dictation in the chat input bar
- Chat model selector excludes TTS and transcription models; only chat/completion models shown
- Image generation integrated into chat flow: generated images appear as assistant message attachments in the conversation
- `ChatViewModel` split into extension files (`+ImageGeneration`, `+Transcription`) to stay under 500 lines; uses `persistConversation()` and `scheduleErrorDismiss()` shared across extensions
- Conversation list redesign: grouped into time sections (Today, Yesterday, This Week, Earlier); each row shows a Liquid Glass avatar, title + date, last message preview, and model badge pill; selection highlighted with accent-tinted glass background
- Model selector name truncated at 200pt in the middle (preserves provider prefix and model suffix)
- macOS `ConversationListView` uses `.listStyle(.sidebar)`; `.refreshable {}` guarded to iOS/iPadOS only

### Removed

- `AudioTranscriptionView` and `AudioTranscriptionViewModel` standalone screen and tab
- `ImageGenerationView` and `ImageGenerationViewModel` standalone screen and tab
- Dedicated "Generate Image" button from the chat input `+` menu; along with `GenerateImageUseCase`, `ImageGenerationRepository`, `GeneratedImage`, `ImageGenerationRequest`, `ImageGenerationResponse`, and related tests/mocks

### Fixed

- Chat screen turning black during streaming due to cascading `.smooth` animations on every token; token updates now use no animation, only message count changes animate
- Message entry transition simplified to `.opacity` to prevent layout thrashing during streaming
- Keyboard opening on top of chat messages without scrolling to the last message
- `StreamOptions.includeUsage` serialized as `"includeUsage"` (camelCase) instead of `"include_usage"` (snake_case), causing some cloud providers to reject streaming requests
- `ContentPart` multimodal messages included `"text": null` and `"image_url": null` when not applicable; providers like Anthropic and Gemini rejected these with 400 errors; fields now omitted via `encodeIfPresent`
- Assistant message text rendered without line breaks; single `\n` now normalized to `\n\n` before `AttributedString` rendering so paragraph breaks display correctly
- Generated images from chat completions now display correctly as inline attachments; previously stored but never rendered due to missing `attachmentsView` in `assistantMessageLayout`
- macOS: removed nested `NavigationStack` from `ChatView`, `ModelsView`, and `SettingsView`; `.navigationTitle` and `.toolbar` now propagate correctly to the `NSWindow` title bar, eliminating text-overflow and column-compression artefacts
- macOS `WebContentView`: replaced `NavigationStack`-wrapped layout with a native VStack + `WKWebView` with `WKNavigationDelegate`; Privacy Policy, Terms of Use, and Author links now load correctly

### Security

- Server URL and API key are no longer stored in plain text in UserDefaults
- Keychain items use `kSecAttrAccessibleAfterFirstUnlock` protection level
