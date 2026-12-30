---
description: "Use when changing OpenClient chat messages, attachments, composer, streaming presentation, Markdown, actions, or scrolling."
applyTo: "{openclient-llm/Shared/Features/Chat/**/*.swift,openclient-llm/Shared/Core/Utils/Markdown*.swift,openclient-llm/Shared/Core/Utils/RenderedMarkdown.swift,openclient-llm-macOS/Views/MenuBarChatView.swift}"
---

# OpenClient Chat Visual Style

## Scope

- This specification defines stable chat-specific behavior. A deliberate change to that behavior must update this file in
  the same change.
- Apply `design-ui.instructions.md`. Use the Chat implementation only for concrete controls, symbols, strings, spacing, and
  navigation details not specified by either contract.
- Keep the conversation content-first, readable, and visually stable during updates.

## History And Folders

- Chats starts in All Chats, which includes filed and unfiled conversations. On iPhone and on iPad without a visible
  tab sidebar, the history's leading toolbar button opens a folder drawer. Selecting a scope closes the drawer. Keep
  the button at the history root, including empty states; never replace Back or intercept its edge gesture inside a chat.
- When the iPad tab sidebar is visible, show folders and Unfiled directly there. Selecting Chats resets the folder
  scope to All Chats. Keep the separate All Chats row only in the compact drawer. Preserve the scope and open chat
  across placement changes; do not add a folder tab, duplicate histories, or scope global search.
- On macOS, Chats and the collapsible Folders section in the main sidebar select the scope of the existing detail pane.
  Opening a chat preserves its sidebar selection. Create folders from the section header, rename or delete them from
  their context menu, and move chats using the existing move menu or by dropping them onto a folder or Unfiled.
- On macOS, use the Models toolbar refresh button for Chats. Show progress in place and ignore repeated taps until
  the manual sync and history reload finish. Automatic sync and background retries do not activate the button spinner.
- In All Chats, show the folder icon and name after the date as secondary row metadata. Also identify filed chats in
  global search results. Omit this metadata for unfiled chats and when browsing a single folder.
- Empty All Chats, Unfiled and folder views share a vertical stack of large, full-width buttons. Keep New Chat
  prominent above New Private Chat in All Chats or Move Chats Here... in Unfiled and folders.
- The dedicated Search screen shows no results for a blank or whitespace-only query. Results use the same date and
  folder presentation as Chats, without model or tag badges. A single tap opens a result even when the iPad sidebar
  search field has focus.
- Folders have one level and one optional membership per saved chat. Scope the existing tag filter, pinned group and
  activity-date groups to the selected folder. Filing is not activity and must not reorder Recents or remove a pin.
- Preserve the history scope per scene when opening a conversation, returning from search, or adapting iPad layout.
  Global search results include the folder name when present; an in-list search on Mac can expand to all chats.
- The list supports moving one or several chats, creating a folder while choosing a destination, renaming folders, and
  deleting a folder with confirmation. Deletion leaves its conversations unfiled; it never deletes conversations.
- Only a new chat explicitly started within a folder inherits that destination on first save. Forks inherit their source
  folder at creation. External entries and Private Chat do not inherit the visible folder; opening a chat never moves it.
- Fork from visible messages, excluding provisional changes that can still roll back. Identify the active agent
  reply by ID and exclude it from forks until streaming ends, even when sync appends later messages.
  Before the source's first save, use its explicit initial folder.
- History reloads must preserve newer local changes and keep the selection consistent with the displayed revision.

## Conversation Layout

- Keep messages in an adaptable readable column: use available compact width without allowing lines to become excessively
  long in wide windows.
- Distinguish roles through stable composition rather than duplicated decoration.
- Present user messages on the trailing side with a tinted glass rim and the selected opaque bubble fill beneath text.
  Resolve the fill in the effective appearance. Automatic selects black or white by the higher WCAG contrast
  ratio (at least 4.5:1 for normal text). Honor explicit White or Black even when Settings warns of low contrast.
  Apply the foreground to Markdown on the bubble, including underlined links. Leave attachments, metadata and
  actions outside the bubble style.
- Present assistant messages on the leading side without a message bubble; rendered content sits directly in the
  conversation column.
- Keep message metadata visually secondary but available on touch, keyboard, and pointer platforms. Do not make timestamps,
  usage, status, or other meaningful metadata hover-only.

## Message Content And Attachments

- Render sent user messages and completed assistant responses through the same `RenderedMarkdown` pipeline and block
  views, including the same remote image restrictions. Support headings, paragraphs, emphasis, links, lists and task
  lists, quotations, rules, code, tables, images, footnotes, and the supported inline subscript and superscript forms.
- Keep short user bubbles sized to their content. Apply Markdown only for display; composing, editing, copying the
  whole message, sharing, and sending to the model use the source text.
- During streaming, favor immediate stable text over repeatedly reparsing final Markdown. Switch to final Markdown when the
  response completes.
- Keep code and other horizontally constrained content readable and selectable without widening the conversation column.
- After streaming, render visible, closed `mermaid` fences locally in the current appearance. Show a native image,
  a Diagram/Code switch, zoom in a separate preview, and explicit image sharing. Copy always copies the source.
  Leave unclosed fences as code. On invalid, unsupported or oversized input, show the code with a short notice.
  Release offscreen images without collapsing their space. Never send or persist a rendered diagram with the message.
- Present attachments as part of their message or pending composer state. Preserve aspect ratio, recognizable previews,
  loading/failure feedback, and accessible descriptions.
- Do not invent attachment types, previews, or controls that the current capabilities do not support.
- Pending image attachments show actual thumbnails, previews, filenames, and removal controls. Photo Library selection
  accepts multiple images in selection order; load and prepare them sequentially, block sending until preparation finishes,
  report failed items while retaining successful ones, and discard completions for a different conversation.
- Scope the preparation queue and counter to a generation. Conversation changes, initial-data reloads, app-data resets,
  and view disappearance cancel and detach the old queue without waiting for an uncooperative loader. Stale completions
  cannot change the active counter or draft, and suspended loaders must not retain the ViewModel.
- Drag-and-drop registers provider loaders synchronously with that same queue before requesting bytes. Text, images, PDFs,
  and file URLs are loaded in order, scoped to the originating context, and block sending while pending. Drop loaders must
  not capture the view or its callbacks across suspension; only the active ViewModel applies their prepared results.
- Conversation images offer `Attach Again` through their context menu and an accessible visible control when image input
  is allowed and streaming is idle. Reattachment prepares a new pending attachment with a fresh UUID and leaves the source
  message and draft text intact. Resolve the action using both source message ID and attachment ID, so valid shared image
  UUIDs across messages remain reusable. Private Chat retains its existing in-memory storage behavior.

## Message Actions

- Expose actions only when they are valid for the message state, role, content, platform, and enabled capability.
- Preserve access to implemented actions through the interaction patterns already used by each platform; do not rely on
  hover or an undiscoverable gesture as the only route.
- Keep destructive message or conversation actions confirmed according to the general UI specification.
- Action feedback must not shift message content or obscure streaming state.
- Read Aloud allows one reading per chat. The message shows preparing or playing and offers Stop in both phases.
  Stopping, selecting another message, leaving the chat, or removing or changing the spoken text invalidates pending
  synthesis and playback; late results and errors cannot affect a newer reading. Sending a new turn keeps an unchanged
  message's reading active. A playback failure restores Listen and presents a localized error. On iOS, playback must
  not take over a session owned by microphone capture or deactivate a session another operation is using.
- Read only completed responses. A segmented reply remains one reading: play its clips in order, keep Stop available
  between clips, and show preparing if the previous clip finishes before the next audio is ready. A failure preparing
  the next clip does not cut short the one already playing.

## Composer

- Keep the composer anchored to the conversation and clear of the keyboard and safe areas.
- Adapt its arrangement as text, attachments, tools, speech, and available width change; do not force one fixed horizontal
  layout across iPhone, iPad, and macOS.
- Let text entry grow within the feature-defined bounds while keeping primary controls reachable.
- On macOS, Return sends the message. Shift-Return and Option-Return insert a newline at the current selection.
- Reflect action availability explicitly. Sending, stopping, attaching, speaking, and tool-related controls must match the
  current model selection, input, permission, capability, and streaming state.
- Present the server-tools control and unavailable on-device model notice on their own regular glass pill above
  the composer, with 8 pt of separation. Tint the enabled control with the accent color and let server names wrap.
- Preserve draft content and pending attachments across incidental layout or focus changes.
- For existing non-private chats, save unsent composer text verbatim after a short pause and flush pending edits when
  leaving the chat or moving into the background. Restore the draft for the opened chat, including after relaunch.
  Clear it on accepted send or explicit erasure; rejected sends retain it. Only text is persisted, separately from
  messages. New chats before their first message and Private Chat keep their composer in memory.
- Audio recording has a cancellable starting state while microphone authorization is pending. Show the recording
  indicator only after capture starts successfully, and measure duration from the recorder rather than wall-clock time.
- Starting, recording, and transcribing block duplicate starts, sending, and app handoff. Recording failures and
  interruptions restore the composer with a localized, actionable error; stopping or cancelling releases capture resources.
- Conversation changes, initial-data reloads, app-data resets, and view disappearance cancel the entire audio operation.
  Permission and transcription completions from an invalidated operation cannot affect the current conversation or draft.
  A transcription must not overwrite draft edits made while it was pending.
- Local Apple speech recognition waits for a final result or error, resumes its caller once, and cancels the underlying
  recognition task when its caller cancels.

## Streaming Stability

- Agent text/vision deltas use the shared grouped-update buffer. Flush before completion, failure, or transcript/image
  checkpoints. Discard buffered provisional text when the agent discards a round; preserve attachments and token usage.

- Show an immediate, localized waiting state until content arrives, then transition to the streaming presentation.
- Group streamed UI updates rather than publishing every token independently; the exact debounce interval is an
  implementation detail. Do not add per-token container animations, repeated Markdown layout, or lazy-row behavior that
  destabilizes scrolling.
- Keep message identity and row layout stable throughout reasoning, tool execution, answer generation, cancellation, error,
  and completion.
- Finalization must remove transient streaming presentation and render the final assistant Markdown without losing content.
- When a background task ends while generation is still active, retain the visible assistant message, including an empty
  placeholder, and mark it as interrupted. Present that status separately from model content and keep it when reopening a
  successfully saved conversation. Private Chat retains it only in memory. The system callback can also indicate user
  cancellation through the system activity; do not claim that a timeout caused it.
- Offer an explicit retry on the last interrupted response, including responses with no text. Revalidate the message ID,
  idle generation, selected model, composer availability, and handoff state when invoked. Reuse response regeneration and
  its rules for tool transcripts, image reservations, attachments, and current effective model configuration. Never retry
  automatically or describe a retry as resuming the original request.
- A background task ending during final persistence must not mark an already completed or failed generation as interrupted.
  Ordinary stop, navigation, and authorization/configuration cancellations do not imply a background-task interruption.
- Only record observed interruptions. Do not infer them from legacy empty messages or synchronize a device's live execution
  state as if it were a completed interruption. A process termination without a callback or before the final save may leave
  only the preceding checkpoint.

## Scroll Follow

- Follow the bottom for initial entry and active responses only while follow mode is attached.
- Detach immediately when the user deliberately reads history, preserve their position, and expose an explicit route back
  to the latest content.
- Resume follow when that route is used or a new response starts.
- Drive automatic positioning from semantic chat and scroll phases, not from message visibility or continuously changing
  geometry. Visibility may inform presentation such as date context, but not automatic scrolling.
- Preserve the main conversation's native scroll and keyboard-dismiss behavior. Horizontal code, table, and attachment
  scrollers may hide indicators when their content and interaction remain discoverable.

## Chat Accessibility

- For new or materially changed message presentation, maintain a logical reading order and expose the meaningful role,
  content, state, and available actions to assistive technologies without duplicating the full visual tree.
- Group any streamed accessibility announcements; do not announce every fragment.
- Ensure Dynamic Type can reflow messages, metadata, Markdown, attachments, and composer controls without clipping or
  hiding actions.
- Localize all chat labels, status, errors, metadata, and accessibility text; this specification does not define their copy.
