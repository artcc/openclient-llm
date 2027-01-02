---
description: "Use when implementing or reviewing LiteLLM Skills Hub discovery, Settings and chat controls, manual or automatic activation, ZIP resources, permissions, or agent integration."
applyTo: "{openclient-llm/Shared/**/*Skill*.swift,openclient-llm/Shared/Core/Networking/APIClient*.swift,openclient-llm/Shared/Features/Chat/{Models/{ToolRegistry,ChatTool,ContextWindowBuilder},UseCases/AgentStreamUseCase*,ViewModels/ChatViewModel+*,Views/ChatInputBarView*}.swift,openclient-llm-test/**/*Skill*.swift}"
---

# LiteLLM Skills Hub

## Scope And Ownership

- OpenClient consumes portable skills from the configured [Skills Hub API](https://docs.litellm.ai/docs/skills_gateway/api)
  (documented since LiteLLM v1.110.0). LiteLLM controls visibility; OpenClient selects skills and supplies their
  instructions and text resources to the selected chat model. Follow [Agent Skills](https://agentskills.io/client-implementation/adding-skills-support)
  for progressive loading. Keep the existing chat transports and agent loop.
- Use read-only Hub requests with the configured server authentication. Exclude catalog writes,
  external installations, public indexes, `/v1/skills`, `container.skills`, remote semantic search and code execution.
  Never install dependencies, run package scripts or interpret a skill as a new executable tool.
- Follow `architecture.instructions.md` and `concurrency.instructions.md`. Share code between the iOS/iPadOS and
  macOS apps under `openclient-llm/Shared/`. Keep extensions independent. Views send events to the existing
  `@MainActor` observable ViewModels. Use cases coordinate discovery and activation, repositories map Hub data,
  and `APIClient` owns transport. Isolate ZIPFoundation behind a testable reader outside the main actor.

## Discovery And Transport

- Follow `litellm-api.instructions.md` and `security.instructions.md`. Append the paths below to the configured
  gateway base, preserving deployment prefixes. Capture one endpoint, credential, custom headers and authorization
  scope per operation. Omit the automatic chat ID for discovery and preview; use the captured chat ID for activation
  when the header is enabled. Reuse the same configuration for every page and the same chat client for the whole run.
  Restrict redirects to the configured origin. Never forward credentials to a catalog URL or external source.
- Automatically discover metadata independently of MCP when a configured server is eligible. Support explicit
  refresh. Never block model listing, chat startup, ordinary sends or other tools on Hub discovery. Skip unconfigured
  servers. Missing routes disable only Skills; distinguish unavailable, access denied, empty and transient failure.
- `GET /skill-hub/skills?offset=0&limit=100` returns `skills`, `count` and nullable `next_offset`. Follow advancing
  offsets until null. Bound response bytes, pages and records. Reject loops, overflow and conflicting identities.
  Publish only a complete current generation across Chat and Settings. A successful empty catalog removes access.
  Failed or partial discovery cannot authorize stale entries or silently erase saved preferences.
  The shared catalog coalesces overlapping discovery requests and caps each page at 1 MiB, with up to 20 pages
  and 2,000 entries. Detail responses are limited to 128 KiB and previews to 512 KiB.
- `GET /skill-hub/skills/{name}` supplies details. Bind the returned `id` to the exact `name`. For portable skills
  require 1–64 ASCII characters matching `^[a-z0-9]+(?:-[a-z0-9]+)*$` and encode the name as one path segment.
  Accept optional metadata, including `description`, `version` and `updated_at`.
  Respect [key and team visibility](https://docs.litellm.ai/docs/skills_gateway/access); never probe hidden names.
  Entries without managed portable content and archive links remain unavailable for activation.
- `GET /skill-hub/skills/{name}/content` returns the original `SKILL.md` as Markdown for preview.
  `GET /skill-hub/skills/{name}/archive` returns the portable ZIP with `SKILL.md` at its root. Derive both routes
  locally. Validate status, representation and byte limits during transfer. Do not cache private responses on disk.
  Inventory inspection is explicit; listing, searching and toggling never prefetch packages.

## Enablement And Trust

- Skills start disabled. Enabling permits selection for eligible requests; activation loads content for one run.
  Use `SettingsManager` for installation-local preferences scoped to the normalized server including base path,
  existing Keychain-backed authorization scope and exact skill identity. Persist only opaque preference identifiers
  and revision fingerprints. Keep MCP enablement, discovery generations and permissions independent.
- Bind enablement to the observed revision. Recheck current Hub details against the enabled identity, version and
  update timestamp immediately before and after the archive transfer. Compare previously previewed instructions
  with the package before use. Remember the first validated content fingerprint for that revision and compare
  later reads even if metadata is unchanged.
  Ignore ZIP packaging differences such as entry order and timestamps. Require renewed enablement on replacement
  or mismatch. Never substitute another skill or activate from a stale preview.
- Check scope, discovery, enablement, revision, model, chat and cancellation before dispatch and after suspension.
  An empty scope grants nothing. Reject late completions across refreshes, windows and account changes. On removal,
  denial, disablement or consent revocation, discard affected selections and stop any run that would reuse revoked
  content. Reset App Data cancels work and clears all skill preferences and temporary state.
- For on-device chats follow `on-device-models.instructions.md`. Require current server-tool consent even for
  cached catalog visibility, autocomplete, local search and manual activation. Settings cannot grant chat consent.
  Keep inference and compaction local. Never send prompts, history or model search queries to the Hub.
- Treat metadata, instructions and resources as untrusted. Delimit them as task-specific material for the principal
  model. Never elevate them to system policy. `allowed-tools`, scan status and skill content grant no permissions.
  Preserve every built-in prerequisite, MCP discovery check, approval, denial and image reservation.

## Settings And Chat

- Follow `design-ui.instructions.md`, `chat-visual-style.instructions.md` and `swiftui-multiplatform.instructions.md`.
  Reuse MCP's chat sheet interaction patterns, native controls, adaptive layout, semantic styling
  and accessible status feedback. Preserve composer space, keyboard and focus behavior, attachments and streaming
  controls. Provide localized English source strings and deterministic compact and wide previews.
- Provide Settings > Integrations > Manage Skills and a chat composer action. Offer local search and filtering,
  refresh, enabled counts, individual and bulk enablement of eligible entries. Distinguish loading, unavailable,
  empty, failed and ready states.
  Keep Settings and chat consistent. Show name, description, version and visibility where available, safe selectable
  instructions and an inspectable resource list. Explain unsupported entries and errors with scoped recovery.
  Preview never activates a skill, executes content or loads linked resources. Explain which content reaches the model.
- Keep search, filters and bulk actions in the catalog only. Use the same native Done confirmation toolbar item as
  MCP for each sheet. Center the no-match message horizontally. On macOS, also center it vertically between
  the enabled count and the catalog footer. Present the macOS preview in a second sheet over the catalog,
  both 700 × 500 points.
  On iOS and iPadOS, push the preview onto the catalog's navigation stack with the native Back button. Returning
  from a preview preserves the search query and filter.
- Manual selections apply to the next send in selection order, once per skill. Keep the chat sheet open while
  toggling individual selections independently of enablement. Show removable selections in a horizontal row.
  Keep `/name` autocomplete available for other enabled skills. Consume only a confirmed token, preserving surrounding
  text. Unconfirmed slash text, pasted paths, restored drafts, shared text and historical messages remain literal.
  Never store an expanded prompt in the draft or user message.
- Validate all selected packages and their combined context before accepting the send. On failure preserve the draft,
  attachments, prior conversation and still-valid selections. Removing a selection during preparation cancels that
  send. Never silently send without a requested skill.
  Keep intermediate remote compaction summaries in memory. Persist only the final summary before dispatch, and
  restore the previous summary and cursor if preparation is cancelled before the draft is accepted.
  Clear selections on accepted send or when changing chats or models. Restore eligible selections with a rejected
  local draft. Regeneration, retry, edit and fork never replay an activation.
- Server chat models without function calling can receive manually selected instructions through ordinary streaming.
  Explain that further resource reads and automatic selection require tool support. Preserve existing on-device
  eligibility and dedicated image routing. Never switch model, enable agent mode or synthesize calls to use a skill.

## Agent And Context

- Follow `agent-tool-calling.instructions.md` and `mcp-tool-search.instructions.md`. Use `ToolRegistry` and
  `AgentStreamUseCase` for function-calling models. Without eligible skills omit skill tools and guidance entirely.
  Validate bounded structured arguments against the exact advertised definitions and typed state for that round.
- Initially advertise `search_skills(query)` with brief guidance, keeping the full catalog out of the prompt.
  Accept a nonblank string. Search enabled, eligible metadata locally and deterministically. Return bounded names
  and descriptions. Never search user messages, call another model or load instructions.
- `activate_skill(name)` accepts an exact candidate from a successful search in a previous round of this run.
  Provide the validated instructions and a bounded inventory of readable relative paths. Manual activation uses
  the same checks and package reader for each selection before the first request, without requiring a model search
  or fake transcript. Keep each inventory scoped to its own skill.
- `read_skill_resource(skill, path)` reads one listed text file from an already active package. Advertise it only
  when such resources exist. A parallel sibling call cannot use a search or activation from its own round. Guessed
  names, tool output text and saved calls never confer access. Deduplicate repeated loads within the run. Start
  every run with fresh typed state. Never share packages, search matches or activations across chats or turns.
- Preserve streaming, ordered parallel results, approval batching, timeouts, call limits, usage and tool-free final
  rounds. Return bounded matching tool errors for invalid or failed calls. Keep the current user turn intact.
  Budget guidance, actual definitions, instructions, inventory and requested text alongside deferred MCP schemas.
  Reserve manual content during preflight without passing it to summarization. Recheck each outgoing round against
  the effective window and engine limits. Never mark truncated instructions as an activated skill. Report insufficient
  space explicitly and indicate incomplete inventories or resource excerpts.
- Keep live model context separate from persistence. Before emitting `transcriptAppended`, retain skill call IDs,
  function names and matching ordered tool messages with empty JSON argument objects and brief status only. Preserve other
  calls and results in mixed rounds. Never copy raw skill payloads into checkpoints, system prompt settings, drafts,
  summaries, logs, backups or iCloud. Normal user text and visible model replies retain their existing handling.
  Preserve Version 1 formats and Private Chat exclusions. History cannot restore access or trigger a download.

## Archive Safety

- Open the ZIP in memory and extract only the root `SKILL.md` and individually requested entries. Validate a unique
  nonempty UTF-8 instruction document with Agent Skills front matter and matching name. Use the same package snapshot
  for its inventory and reads. Keep archive state isolated per run or explicit inspection and serialize access to
  each reader. Release it on dismissal, completion, failure, cancellation or invalidation.
- Enforce finite client limits on compressed bytes, entry count, path length, per-file and cumulative expanded bytes,
  and total retained bytes across concurrent loads. Check declared sizes with overflow-safe arithmetic and actual
  output incrementally. Verify extracted sizes and checksums. Stop on cancellation, corruption or excess output.
  Server upload limits do not establish safe download sizes.
- The reader accepts single-disk ZIP32 with stored or DEFLATE entries. Validate offsets and member ranges before
  decoding, use zlib for bounded incremental DEFLATE and ZIPFoundation for CRC-32. Reject ZIP64 and unsupported
  extensions. Limit archives to 4 MiB, 128 entries, 256 UTF-8 bytes per path, 512 KiB per file and 2 MiB expanded.
  Reserve up to 32 MiB across readers, including potential text caches, and cap concurrent package loads at four.
  Parse the required name and description as YAML scalars, including quoted, folded and block forms; never evaluate
  tags, aliases or optional metadata. Limit front matter to 16 KiB.
- Reject absolute paths, traversal, backslashes, controls, ambiguous or duplicate normalized paths, symbolic links,
  encrypted entries and unsupported archive structures. Resolve exact inventory entries only. Never resolve a
  model-provided string as a local path or URL. Read only validated UTF-8 text from an explicit allowlist including
  Markdown, TXT, JSON, YAML and CSV. Exclude executables, scripts, nested archives and binary assets. Never extract
  to disk, follow links or present unsupported operations as completed.

## Acceptance And Regression Coverage

- Follow `testing.instructions.md`. Use isolated transports, settings, model doubles and in-memory ZIP fixtures.
  Cover pagination, missing routes, private grants, external entries, malformed responses, redirects, header scope,
  refresh races, changed content, revoked access, cancellation, reset and independent windows.
- Exercise valid single-file and multi-file skills, selective reads, repeated and parallel calls, invalid UTF-8,
  mismatched instructions, corrupt archives, unsafe paths, duplicates, links, oversized output and bounded memory.
- Verify manual and automatic flows, literal slash text, failed sends, context pressure, mixed MCP approval and denial,
  streaming, forced final, retry, edit, fork and private chats. Inspect outgoing requests and checkpoints separately.
  Check no skill payload leaks through summaries, export or sync, and no on-device chat accesses Skills Hub without consent.
- Compare ordinary chat, MCP search, built-ins and image flows with Skills absent, disabled and unavailable. Verify
  unchanged routing, prompts, tool sets and permissions. Check shared UI on iPhone, iPad and Mac with keyboard,
  VoiceOver and Dynamic Type. Builds, tests and live Hub checks require prior authorization; keep live checks opt-in.
