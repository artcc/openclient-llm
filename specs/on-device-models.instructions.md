---
description: "Use when implementing on-device model discovery, installation, inference, chat selection, or server tool access from an on-device chat."
applyTo: "{openclient-llm/Shared/Features/{Models,Chat,Home,Launch}/**/*.swift,openclient-llm/Shared/Core/Managers/**/*.swift,openclient-llm/Shared/Core/UseCases/ManageDeviceModelsUseCase.swift,openclient-llm/Shared/Core/Models/RemoteConfig*.swift,openclient-llm-macOS/Views/MenuBar*.swift,config.json,config-dev.json}"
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

Show **On Device** separately from **Local** (server-hosted Ollama, LM Studio, etc.) and **Cloud**. Use Remote Config
for MLX download offers. Resolve Apple availability and installed models locally, independently of those offers.

| Model | Exact source | Selection criterion |
|---|---|---|
| Apple Intelligence | Foundation Models `SystemLanguageModel.default` | Managed by the OS |
| Qwen3 0.6B | `Qwen/Qwen3-0.6B-MLX-4bit` | First-party, smallest download |
| Qwen3 1.7B | `Qwen/Qwen3-1.7B-MLX-4bit` | First-party, compact chat |
| Qwen3.5 2B | `mlx-community/Qwen3.5-2B-4bit` | Third-party conversion with nested text configuration |
| Qwen3 4B | `Qwen/Qwen3-4B-MLX-4bit` | First-party, higher memory requirement |

These are initial candidates, not a hardcoded inventory. Only offer downloads that pass the provenance and runtime
checks below. Never substitute a different model, precision, or source.

- Use `ManageDeviceModelsUseCase` for inventory, transfer actions, model reservations and scene changes. Keep a
  single observable inventory in `DeviceModelManager` across windows. Pass the original `DeviceModelEntry` with
  each confirmed action so a stale sheet cannot target a replacement revision. Interrupt local turns synchronously
  before reset and wait for MLX generation to stop before releasing its reservation, even on cancellation.
- Keep on-device availability independent of `FetchModelsUseCase` server discovery. Publish local results without
  awaiting `/models`, enrichment, Keychain access, or MCP. Skip server discovery without a configured server.
  Models may defer presentation for up to three seconds on initial load, as described in
  [Models Catalog](design-ui.instructions.md#models-catalog). Once visible, local models remain usable during
  server refreshes. A late server response must preserve the user's current selection.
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

## Remote Download Catalog

Use an optional top-level `on_device_models` array in Remote Config schema version 1. Declare the display name,
Hugging Face repository ID, pinned commit and capabilities together. No separately hosted per-model JSON is required.

```json
{
  "on_device_models": [
    {
      "name": "Qwen3 1.7B",
      "repo_id": "Qwen/Qwen3-1.7B-MLX-4bit",
      "revision": "21457c6f51ed54a7c16e988c0844db973815c137",
      "capabilities": ["text", "thinking", "functionCalling"]
    }
  ]
}
```

- Reuse `RemoteConfigManager` and its environment-specific refresh and cache behavior. Keep the development and
  production catalogs independent. Limit the input array to 256 entries before filtering. Require a nonblank `name`, a canonical
  `owner/repository` ID, and a full 40-hex commit SHA. Reject URLs, path traversal, branches, tags, and abbreviated
  revisions. Derive model identity from the namespaced repository ID, never the name, array position, or revision.
- `capabilities` uses `LLMModel.Capability` raw values. MLX supports `text` (baseline for older offers), `thinking`
  and `functionCalling`. Ignore unknown or unsupported capabilities. Limit the list to 16 identifiers, each 1–64 ASCII
  letters, digits or underscores. Do not infer native vision, image generation or web access from tool support.
- Show declared capabilities before download. For installed models, require both `functionCalling` in the current
  cached offer for that exact repository and commit and a compatible verified template. A withdrawal or replacement
  cannot restore tool access from an old receipt. Apply changes across windows between turns without reinstalling.
  Use the existing tool settings and chat consent, never a separate per-model preference.
- The array is the complete ordered offer list. Add, rename, reorder, or remove entries without an app release.
  Never maintain parallel model, revision, or size tables in Swift. Derive runtime limits from verified configuration,
  file sizes and device resources. Use the packaged tokenizer template and MLX reasoning strategy without injecting
  model-specific prompt fragments. Any future per-offer setting belongs in this remote contract, subject to local
  validation and the same hard safety ceilings.
  Only `[]` explicitly withdraws all new downloads. Keep the last valid catalog if the array is missing, malformed,
  oversized, or nonempty with no usable offers. Decode independently of maintenance, forced updates, and announcements.
- Skip malformed or invalid entries. Exclude every otherwise valid occurrence of a duplicate repository ID
  (case-insensitive) to avoid choosing permissions or revisions by order. Log only the index and a bounded reason.
  Replace the catalog atomically with the remaining offers in their original order.
  Use the cached list offline, or show installed models and Apple alone if none exists. Listing offers, launching,
  and chatting never query the Hub. An unsupported or unavailable offer must not hide other compatible entries.
- Remote changes never initiate downloads, overwrite or delete installed files, interrupt a turn, or change defaults.
  Keep the local installation record for offline use and removal even after delisting. Pin each user-initiated
  transfer to its repository and revision; never silently resume against a replacement.
- Remote Config selects Hugging Face repositories without a client-side publisher allowlist or a requirement for
  `LLMRegistry` membership. The app enforces supported runtime profiles, resource ceilings, and tool eligibility locally,
  including for cached offers. Remote data cannot add engine support, supply executable code, or override consent.
  New models within those limits can be added remotely; changes to the limits or engine support require an app release.

## Publisher And Artifact Verification

- Do not filter offers by variant keywords in repository names or require MLX or precision suffixes.
  Check quantization and `LLMTypeRegistry` architecture support using the verified configuration.
  For `mlx-community` conversions, `base_model` is optional attribution. Never match names against it or use
  it to select a download. Missing, ambiguous or invalid attribution does not block a release.
- Before publishing an offer, review the original checkpoint, publisher, conversion method and precision, license,
  and files at the pinned revision. Check that the weights, tokenizer, chat template, and configuration belong
  to the intended chat variant. Resolve missing or conflicting lineage (including Base versus chat) with independent
  evidence before inclusion. If provenance cannot be established, omit the download.
- Show the publisher and a link to the exact release in model details. For `mlx-community` conversions, show
  the original developer only when the Hub declares one valid, distinct repository. Derive publisher identity
  from the validated repository, not the remote name.
  These rules apply to app-provided downloads, not the user's configured server catalog.

## Installation And Storage

- When a user requests a download, fetch metadata, the file listing, and required configuration directly from
  Hugging Face at the pinned commit. Verify the returned repository and revision. Never fall back to `main`.
  Cache metadata by repository and revision. On failure, offer retry without disturbing a working installation.
- Derive architecture, quantization, and required files from the pinned metadata and locally supported runtime
  profiles. Check the pinned configuration against the MLX text type registry before transferring weights. Validate
  dimensions, group alignment, attention projections and cache bounds independently of repository names. Registry
  membership alone does not decode a model. Use MLX's public configuration decoders for Qwen3, Qwen3.5/3.8,
  Llama and Mistral to resolve defaults without instantiating the model. Guard hybrid schedule allocations,
  divisors and linear projections. For other registered text models, require sufficient metadata to budget KV
  memory. Infer an omitted head width only from an exact division and conservatively budget full attention
  when the KV head count is absent. Reject conflicting root and nested dimensions and unsupported RoPE settings.
  Require positive, representable tensor dimensions, coherent head ratios and applicable quantization alignment.
  Use the full layer count for KV memory and reject arithmetic overflow. Do not impose app ceilings on hidden or
  intermediate width, layers, attention heads, head width or projection size. Recheck architecture on resume and
  offline recovery; keep unsupported installations removable.
- Bound the Hub listing by bytes, not by sibling count. Select at most 128 files including 1–64 SafeTensors files.
  Ignore unused files and subdirectories. Accept safe top-level weight names, including custom shard names.
  Verify `model.safetensors.index.json` before selecting its exact files and check each shard's tensor names
  against the index. Without an index use MLX's top-level `model*`, then `weight*`, then all SafeTensors
  precedence. Reject incomplete numbered sets, duplicate tensor names, unsafe paths (including on recovery),
  case collisions, unsupported formats and oversized metadata. Keep per-asset size limits for auxiliary files.
  License metadata is informational: accept a string or list and display localized `Unknown` if unavailable.
  Gate weight and total download sizes on the device's memory budget and unreserved disk space, without a fixed
  byte cap. Reject overflowing totals, bound each transfer by its declared length and verify tensor shapes against
  their byte ranges. Show the total download size, license, and compatibility before the user confirms the transfer.
- Use MLX Swift LM's `BaseConfiguration` to read optional default and per-layer quantization. Validate the combinations
  supported by the [pinned MLX core](https://github.com/ml-explore/mlx/blob/cfc675e9e59cb6ee29a647cf8fe87ef844eff879/python/src/ops.cpp#L4886-L4889):
  `affine` (default) supports 1, 2, 3, 4, 5, 6 or 8 bits with groups of 32, 64 or 128; `mxfp4` and `mxfp8`
  use 4 and 8 bits respectively with groups of 32; `nvfp4` uses 4 bits with groups of 16. Require matching
  default mode, bits and group size in `quantization_config` when present. Accept `U8` for scale tensors only;
  packed weights still require `U32`. Allow floating-point weights without quantization and check the declared
  precision against the complete weight set, including on recovery. Reserve FP32 KV storage for unquantized
  models of unknown precision.
- Use swift-transformers' local folder configuration and strict tokenizer initializer after digest verification,
  before publication and during offline recovery. Do not gate on a BPE model type. Guard SDK traps including
  malformed merges, invalid Unigram indices, duplicate keys and unsupported tokenizer pipeline components.
  Require a resolved chat template. Support `chat_template.jinja`, `chat_template.json` and embedded strings or
  named templates with a `default`, in library precedence order. A sidecar can supply the template without
  `tokenizer_config.json` if the library resolves the tokenizer. Never fetch a missing tokenizer from the Hub.
- Verify file sizes and Hub-provided digests before installation. Require SHA-256 for weights. For regular Git files,
  verify the Git blob identifier using the correct object format; it is not a raw file SHA-256. Store local SHA-256
  digests with the installed revision for subsequent integrity checks. Hub metadata and files share a trust source.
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
- Use `LogManager` for download, verification, installation, recovery and inference diagnostics. Correlate downloads
  by a digest of the pinned release. Log bounded phase, asset category, counts, HTTP status and sanitized errors,
  never paths, signed URLs, credentials, response bodies, prompts or tool arguments.

## Identity And Selection

- Distinguish the execution source from the display label and server provider. Use stable namespaced on-device IDs
  in the existing `Conversation.modelId` and selected-model preference, independent of server URL, installation path,
  and artifact revision. Resolve only known local entries. Disambiguate colliding server IDs at the catalog boundary;
  never dispatch by display name, provider string, or an untrusted prefix alone. Preserve existing server IDs on wire.
  Keep server IDs literal in preferences, including capability and voice keys. Mark on-device preferences explicitly.
  Persist local identity inside `modelId` as specified in `conversation-backup-format.instructions.md` so older
  clients cannot strip the source when editing metadata.
- Show ready entries in the existing chat selector with a readable name and on-device indicator. Allow selection as
  the default through `SettingsManager`. Downloading or discovering a model does not change the default. Refresh
  availability across open windows after install, removal, reset, or system changes without retargeting a turn.
  Reflect default changes from other windows in Models. A new chat with a provisional ID is still a new chat.
- After successful explicit removal, clear the default only if it still identifies the removed model. Do not mark
  uninstalled downloads as selected. Persist this cleared state separately from first run: new chats must wait for
  explicit selection, even after reinstallation, without server fallback or tool discovery. A failed or blocked
  removal or temporary unavailability does not clear the preference. Keep saved conversations' model IDs intact.
- Resolve a saved conversation before the new-chat default. If a referenced on-device model is missing, incompatible,
  or unavailable, keep history and drafts accessible, disable generation, and offer installation, system guidance,
  or explicit model selection. Never fall through to the first server model. Apply this to new chats, restored chats,
  forks, external entries, and macOS menu bar chat, including a removed default. A ready local model satisfies the
  menu bar's chat availability check without a server.
- Switching an existing on-device conversation to server inference must make clear that subsequent requests can send
  prior context to the server. Selection alone never sends or retries a message. Revalidate before clearing a draft,
  removing a prior answer, or truncating history for edit-and-resend.
  Keep provisional local edits and compaction in memory until the engine accepts the turn. On rejection restore the
  transcript, preserve newer composer changes and make the rejected text available when reopening the editor.
  Keep an already submitted message with its attachments on cancellation or after a newer composer edit, including
  an explicit clear. Clear the stored draft revision only once its message is saved. Fork from accepted history.
  A concurrent server selection cannot retarget newly saved on-device content when the conversation reopens.
- Keep Version 1 conversation backups and iCloud payloads compatible. The model ID travels with the conversation;
  weights, download state, runtime caches, and remote-tool consent do not. Import, sync, and opening history never
  download models or execute tools. On-device inference does not disable the user's existing iCloud sync settings.

## Chat And Runtime

- Keep shared code in the app targets. Models owns installation and availability; Chat adapts each engine behind
  `ChatRepositoryProtocol`. Use MLX Swift LM's text runtime with Hugging Face tokenization for the downloaded models
  and Apple's `FoundationModels` directly for the system model. Keep SDK types inside the adapters. Do not link
  inference into widgets or the share extension.
- `PrepareChatTurnUseCase` resolves the repository from the model captured in `SendMessageContext` for streaming,
  summaries and agent turns. Reuse `StreamMessageUseCase`, `CompactConversationUseCase`, `AgentStreamUseCase`,
  and `ToolRegistry`. Send, regenerate, retry, edit-and-resend, compaction, and all agent rounds use the same captured
  engine and model. A server tool does not change the principal. Never use a default HTTP repository for local inference.
- Map `streamMessage` to `StreamChunk` and use `sendMessage` for local summaries without tools. Implement
  `streamAgentCompletion` as a real stream for tool-capable models, including forced-final rounds. Emit one terminal
  `.completed` response on success. Never rely on the protocol's buffered `agentCompletion` fallback for streaming.
  Unsupported agent operations fail locally before generation.
- Project OpenClient's prepared messages into the engine's supported template or transcript exactly once. Preserve
  role boundaries, system instructions, summary, ordered tool calls and results, and extracted document text. Treat
  historical calls as data. Do not append a second SDK-maintained history or reuse session state across chats.
  Represent rejected historical arguments as escaped data. Reject unreadable PDFs on the current turn; mark missing
  document text explicitly in older turns so an unreadable attachment cannot prevent further conversation.
  Preserve Private Chat exclusions for profile, memory, compaction, drafts, and persistence.
- Apply the existing whole-block parameter precedence. Map supported temperature, top P, and output limits; disclose
  unsupported controls without overwriting preferences. Bound the effective context by the engine and device limits.
  Use the same budget for display, compaction, and agent rounds. Check the formatted prompt, tool schemas, and output
  reserve against the runtime token budget before generation. Reject an oversized latest turn without splitting it.
  When only one live MLX turn remains, pass it intact to the tokenizer in both plain and agent requests. A byte
  estimate alone cannot establish that the formatted prompt exceeds the window. Use the measured MLX prompt to
  correct estimates in either direction when budgeting tool results and deferred schemas, then tokenize the next
  request again. Never advance the compaction cursor from a response reported as truncated.
- Use the system-reported window for Apple. For MLX, read `max_position_embeddings` from the verified text
  configuration, including on offline recovery of older installations. Accept positive declared windows without
  a fixed token ceiling. Require a positive `vocab_size` representable as an MLX `Int32` tensor dimension.
  Reserve one FP32 logits row for the vocabulary before sizing the KV cache and include it in the memory check
  for each turn. Show the declared window separately when the device budget requires a smaller window. Do not
  invent limits before metadata is available or infer a separate response limit from a fraction of the window.
- Apply explicit generation settings from the selected chat or global block over the checkpoint defaults, then the
  engine defaults. MLX `generation_config.json` takes precedence over legacy generation settings in `config.json`.
  Treat `max_new_tokens` (or `max_length` including input) as a default, not a hard output cap. Enforce any declared
  `max_output_tokens` and the space remaining after tokenization. Keep derived defaults out of saved preferences.
- Convert MLX generation events and Apple response snapshots into existing stream events. Emit only new text, never
  repeated prefixes; reconcile final output exactly once. Keep reasoning separate when supported, report only real
  usage, and do not invent token prices. Preserve grouped rendering, interruption markers, and manual retry behavior.
- Serialize MLX loading and generation across windows, with one resident model and one active generation. Report busy
  state rather than cancelling another chat. Keep loading, hashing, tokenization, and inference off the main actor.
  Reserve cache and generation memory on every turn, including when reusing resident weights.
  Release idle resources on memory pressure or model replacement. Stop underlying generation on cancellation or loss
  of execution time; discard stale results by chat, turn, and installation identity. No automatic replay.

## Tools And Network Boundaries

- Text streaming is the baseline. MLX requires a verified tool template and compatible SDK decoder. Resolve the
  tool-use template with swift-transformers precedence and use MLX's format inference and parser hints. Require
  evidence of tool definitions, historical calls and results. Accept only formats whose complete frames can be
  checked against structured SDK events. A verified template may supply a missing format hint. Conflicting
  evidence disables tools, not text chat. Escape reserved control markers in untrusted template inputs.
  Apple uses guided generation for one structured call or a direct answer per round, with ordinary streaming
  when no tools are supplied. A model name or Hub tag is insufficient. Neither SDK executes tools directly.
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
- Consent permits only otherwise eligible web search, MCP, Skills Hub and delegated image tools. Retain their normal
  enablement, discovery, permissions, attachment validation, image reservations, and payload limits. Use the existing
  server clients with the captured chat ID and credential scope. Send only the tool-specific payload, never the
  principal completion or compaction request. Return results to the on-device model. Tool failure cannot trigger
  remote inference for the principal or a silent retry.
- Apply `mcp-tool-search.instructions.md` exactly as for other tool-capable models. Local catalog search also requires
  current server-tool consent. It must not perform remote discovery or send the search query to an MCP server.
- Apply `skills.instructions.md` to Skills Hub. Gate chat discovery, cached metadata, manual selection, activation
  and resource reads on the same live consent. Skill enablement alone never enables server access.
- Apply image eligibility to every input path, including sharing, drops, and reattachment. Without an authorized,
  eligible image tool, explain why a new image cannot be used and preserve the draft. Project historical images as
  references only; never imply that the text model saw the pixels.
- Apply the same effective tool set to controls, instructions, token budgeting, registration, and execution. Gate
  chat-triggered MCP discovery and refresh, including settings notifications. Recheck consent and scope before dispatch
  and after suspension. Revocation cancels affected work and pending approvals; stale results cannot enter history.
- Local text chat must work offline after a cold launch. Do not automatically load remote Markdown images from a
  local response or in a local chat whose history may have lost per-message origin metadata. Server speech actions
  are separate explicit actions, never authorized by the tool switch. Identify
  remote processing before sending text or audio. Do not describe the entire app as offline when sync or server
  features are enabled.
- Bind a recording to its chat, model, transcription destination and applicable consent at recording start. Discard
  stale audio and late results. Apple Speech must not require a server scope or be cancelled solely by credential
  rotation. Revalidate each server speech synthesis request, including subsequent clips.

## Acceptance

- Exercise remote additions, renames, ordering, withdrawal, and empty lists. Verify offline startup, independent
  environment caches, older clients, unsupported profiles, and delisting during a transfer. An invalid catalog
  cannot suppress a forced update or block installed models.
- Verify no Hub traffic before a download request. Cover missing or mismatched revision metadata, incomplete
  listings, Git blob and weight digest mismatches, and retry without switching revisions.
- Accept eligible conversions absent from the SDK catalog or with a different name from their original checkpoint.
  Reject unsupported architectures, mismatched download repositories or revisions, and changed file hashes.
  Verify that an admitted conversion displays its actual publisher and never resolves to a moving branch.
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
