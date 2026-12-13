---
description: "Use when implementing on-device model discovery, installation, inference, chat selection, or server tool access from an on-device chat."
applyTo: "{openclient-llm/Shared/Features/{Models,Chat,Home,Launch}/**/*.swift,openclient-llm/Shared/Core/Managers/**/*.swift,openclient-llm-macOS/Views/MenuBar*.swift}"
---

# On-Device Models

## Scope

This is the implementation contract for adding on-device text chat to the iOS, iPadOS, and macOS apps. A user can
skip server setup, choose a ready model in Models, and chat offline using the existing conversation and agent flows.
Inference and context compaction stay on the selected device. A capable model may use existing server tools only
when the user explicitly enables them for that chat.

Use the existing Models screen, chat selector, and onboarding's set-up-later route. This scope excludes arbitrary
model imports, a Hub browser, native local vision or image generation, new speech engines, and automatic switching
between local and server inference.

## Catalog And Availability

Show **On Device** separately from **Local** (server-hosted Ollama, LM Studio, etc.) and **Cloud**. Use a bundled
catalog so listing models needs neither a server nor a Hub request.

| Model | Source | Availability |
|---|---|---|
| Apple Intelligence | Foundation Models `SystemLanguageModel.default` | Managed by the OS |
| Qwen3.5 0.8B | `mlx-community/Qwen3.5-0.8B-4bit` | Smallest download |
| Qwen3.5 2B | `mlx-community/Qwen3.5-2B-4bit` | Recommended where validated |
| Qwen3.5 4B | `mlx-community/Qwen3.5-4B-4bit` | Higher memory requirement |

- Keep on-device availability independent of `FetchModelsUseCase` server discovery. Publish local results without
  awaiting `/models`, enrichment, Keychain access, or MCP. Skip server discovery without a configured server.
  A slow, empty, failed, or stale server refresh must not hide local models or replace a local selection.
- Model details show source, actual supported capabilities, compatibility, effective limits, and for MLX the license,
  download size, and installed storage. Capabilities are read-only and specific to the engine and validated artifact.
  Do not apply server enrichment, manual server overrides, pricing, or server specialist selection to these entries.
- Check Apple availability on entry, foreground, and before use. Distinguish an ineligible device, disabled Apple
  Intelligence, and a model that is not ready. Offer applicable system guidance, never app download or delete controls.
  Use the on-device model directly, never Private Cloud Compute. Respect system guardrails and surface refusals,
  unsupported languages, context limits, and temporary unavailability without retrying on another provider.
- For MLX, gate download and execution on a supported runtime, hardware, and a tested memory/context budget.
  Recheck available storage before download and memory before loading. File size and total device RAM alone are not
  evidence of safe execution. Explain incompatibility or temporary resource pressure and keep server chat usable.

## Installation And Storage

- Downloads are explicit. Pin an immutable Hub revision and an allowlist of required files, byte counts, and SHA-256
  digests in the app catalog. Include weights, configuration, tokenizer, and chat template needed for a cold offline
  start. Review the upstream model and conversion licenses and include required notices before distribution.
- Use a dedicated HTTPS download path with bounded transfers, validated redirects and paths, and no configured-server
  credentials, custom headers, chat ID, or conversation data. Load only supported data formats; never run repository
  code. An imported model ID cannot supply a path, URL, revision, or download instruction.
- Show per-model download progress and pause, resume, cancel, retry, verification, ready, and removal states.
  Deduplicate transfers across windows. Navigation does not cancel a download. Reconcile interrupted transfers on
  launch; resume only against the same revision and validated byte range, otherwise offer a clean restart.
- Stage in app-private storage excluded from device backups. Reserve room for staging and installation. Verify the
  complete file set before atomic publication. Failed or cancelled installs cannot become selectable or destroy a
  working revision. Discard invalid partial files and show actionable errors. Never fetch missing files during chat.
- Report total app-managed storage, including partial downloads. Confirm removal, prevent removal while in use, unload
  idle weights, and remove owned files including caches. Preserve conversations. `ResetAppDataUseCase` cancels work,
  invalidates late callbacks, and clears all app-managed model data; it cannot remove Apple's system model.

## Identity And Selection

- Distinguish the execution source from the display label and server provider. Use stable namespaced on-device IDs
  in the existing `Conversation.modelId` and selected-model preference, independent of server URL, installation path,
  and artifact revision. Resolve only known local entries. Disambiguate colliding server IDs at the catalog boundary;
  never dispatch by display name, provider string, or an untrusted prefix alone. Preserve existing server IDs on wire.
- Show ready entries in the existing chat selector with a readable name and on-device indicator. Allow selection as
  the default through `SettingsManager`. Downloading or discovering a model does not change the default. Refresh
  availability across open windows after install, removal, reset, or system changes without retargeting a turn.
- Resolve a saved conversation before the new-chat default. If a referenced on-device model is missing, incompatible,
  or unavailable, keep history and drafts accessible, disable generation, and offer installation, system guidance,
  or explicit model selection. Never fall through to the first server model. Apply this to new chats, restored chats,
  forks, external entries, and macOS menu bar chat, including a removed default. A ready local model satisfies the
  menu bar's chat availability check without a server.
- Switching an existing on-device conversation to server inference must make clear that subsequent requests can send
  prior context to the server. Selection alone never sends or retries a message. Revalidate before clearing a draft,
  removing a prior answer, or truncating history for edit-and-resend.
- Keep Version 1 conversation backups and iCloud payloads compatible. The model ID travels with the conversation;
  weights, download state, runtime caches, and remote-tool consent do not. Import, sync, and opening history never
  download models or execute tools. On-device inference does not disable the user's existing iCloud sync settings.

## Chat And Runtime

- Keep shared code in the app targets. Models owns installation and availability; Chat adapts each engine behind
  `ChatRepositoryProtocol`. Use MLX Swift LM's text runtime with Hugging Face tokenization for the downloaded models
  and Apple's `FoundationModels` directly for the system model. Keep SDK types inside the adapters. Do not link
  inference into widgets or the share extension.
- Resolve the repository from the captured model in `SendMessageContext`, including the `makeChatRepository` and
  `makeCompactionUseCase` paths. Reuse `StreamMessageUseCase`, `CompactConversationUseCase`, `AgentStreamUseCase`,
  and `ToolRegistry`. Send, regenerate, retry, edit-and-resend, compaction, and all agent rounds use the same captured
  engine and model. A server tool does not change the principal. Never use a default HTTP repository for local inference.
- Map `streamMessage` to `StreamChunk` and use `sendMessage` for local summaries without tools. Implement
  `streamAgentCompletion` as a real stream for tool-capable models, including forced-final rounds. Emit one terminal
  `.completed` response on success. Never rely on the protocol's buffered `agentCompletion` fallback for streaming.
  Unsupported agent operations fail locally before generation.
- Project OpenClient's prepared messages into the engine's supported template or transcript exactly once. Preserve
  role boundaries, system instructions, summary, ordered tool calls and results, and extracted document text. Treat
  historical calls as data. Do not append a second SDK-maintained history or reuse session state across chats.
  Preserve Private Chat exclusions for profile, memory, compaction, drafts, and persistence.
- Apply the existing whole-block parameter precedence. Map supported temperature, top P, and output limits; disclose
  unsupported controls without overwriting preferences. Bound the effective context by the engine and device limits.
  Use the same budget for display, compaction, and agent rounds. Check the formatted prompt, tool schemas, and output
  reserve against the runtime token budget before generation. Reject an oversized latest turn without splitting it.
- Convert MLX generation events and Apple response snapshots into existing stream events. Emit only new text, never
  repeated prefixes; reconcile final output exactly once. Keep reasoning separate when supported, report only real
  usage, and do not invent token prices. Preserve grouped rendering, interruption markers, and manual retry behavior.
- Serialize MLX loading and generation across windows, with one resident model and one active generation. Report busy
  state rather than cancelling another chat. Keep loading, hashing, tokenization, and inference off the main actor.
  Release idle resources on memory pressure or model replacement. Stop underlying generation on cancellation or loss
  of execution time; discard stale results by chat, turn, and installation identity. No automatic replay.

## Tools And Network Boundaries

- Text streaming is the baseline. Enable `.functionCalling` only for an engine/model/template combination verified to
  produce structured calls and accept matching results through OpenClient's loop. Validate Qwen3.5 2B first. A model
  name, upstream claim, or SDK's automatic tool execution is insufficient. Apple sessions use text only unless they
  can satisfy the same round, authorization, cancellation, and checkpoint contract.
- Adapt `ToolDefinition` and structured events to the existing agent protocol. For MLX, signal `.toolCallsDetected`
  on first detection, suppress provisional output, and validate the completed round before execution. If the local
  format omits call IDs by design, assign a unique ID once at the adapter and preserve it through results and history.
  Reject duplicate IDs, malformed, rejected, incomplete, or truncated calls. Never parse ordinary assistant text as
  tool requests, let an SDK dispatch tools itself, or relax server stream validation.
- Apply `agent-tool-calling.instructions.md` for limits, checkpoints, tool ordering, approvals, and cancellation.
  Without server access, only eligible `get_current_datetime`, `save_memory`, and `delete_memory` are available.
  Keep built-in enablement checks and exclude memory tools in Private Chat. Local-only execution needs no server scope.
- **Server tools are off by default.** Offer an explicit control in the current on-device chat for capable models.
  Before enabling, identify the configured server and explain that tool arguments may contain conversation details,
  search queries, prompts, or selected images, and that external services may incur costs. Keep a visible indicator
  while enabled. Scope consent to this open chat, selected model, and server authorization scope. Clear it on close,
  switch, fork, reset, or scope change. Never inherit consent from global search, enabled MCP IDs, or saved approvals.
- Consent permits only otherwise eligible existing web search, MCP, and delegated image tools. Retain their normal
  enablement, discovery, permissions, attachment validation, image reservations, and payload limits. Use the existing
  server clients with the captured chat ID and credential scope. Send only the tool-specific payload, never the
  principal completion or compaction request. Return results to the on-device model. Tool failure cannot trigger
  remote inference for the principal or a silent retry.
- Apply image eligibility to every input path, including sharing, drops, and reattachment. Without an authorized,
  eligible image tool, explain why a new image cannot be used and preserve the draft. Project historical images as
  references only; never imply that the text model saw the pixels.
- Apply the same effective tool set to controls, instructions, token budgeting, registration, and execution. Gate
  chat-triggered MCP discovery and refresh, including settings notifications. Recheck consent and scope before dispatch
  and after suspension. Revocation cancels affected work and pending approvals; stale results cannot enter history.
- Local text chat must work offline after a cold launch. Do not automatically load remote Markdown images from a
  local response. Server speech actions are separate explicit actions, never authorized by the tool switch. Identify
  remote processing before sending text or audio. Do not describe the entire app as offline when sync or server
  features are enabled.

## Acceptance

- With server setup skipped, install a model, relaunch offline, and stream, stop, regenerate, edit, compact, and reopen
  a conversation. Repeat with an available Apple model without a Hub download. Verify no inference, tokenizer, tool
  discovery, or Markdown request leaves the device with server tools off, even with a configured server.
- Exercise unavailable Apple states, insufficient space, interrupted/resumed and corrupt downloads, concurrent windows,
  removal, reset, and restored history on a second device without weights. Verify no implicit fallback or lost draft.
- Use isolated engine and transport doubles for snapshot/delta mapping, context overflow, private chats, tool-call
  round trips, cancellation, consent revocation, stale server settings, and conflicting IDs. Confirm no remote action
  before opt-in and only the authorized tool traffic afterwards. Exercise existing server chat and agent regressions.
- Validate each offered MLX revision on representative physical iPhone, iPad, and Apple silicon Mac hardware. Record
  cold load, first-token latency, sustained generation, peak memory, thermal behavior, cancellation, and usable context.
  Verify tool selection, argument fidelity, no-tool answers, and follow-up responses in English and Spanish before
  advertising tool support. Unit tests and previews must not download weights or require Apple Intelligence.
