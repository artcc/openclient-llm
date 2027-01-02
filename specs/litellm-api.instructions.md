---
description: "Use when changing OpenAI-compatible or LiteLLM networking, model discovery, chat/SSE transport, images, MCP endpoints, health checks, or network logging."
---

# LiteLLM API

## Configuration And Layering

- Build API URLs by appending each repository's endpoint path to the user-configured server base URL. The current endpoint
  set mixes OpenAI-compatible paths such as `models` with LiteLLM paths such as `v1/search/tools`; preserve those spellings
  and test base-path behavior when changing URL construction. Add `Authorization: Bearer <key>` only when the Keychain
  value is nonempty; never hardcode credentials.
- `APIClient` owns HTTP construction, decoding, SSE transport, multipart uploads, downloads, and typed `APIError` mapping.
  Repositories map endpoint DTOs, UseCases apply business rules, and ViewModels coordinate them.
- Use `.convertFromSnakeCase` for API response decoding. Keep request models `Encodable` and transport values `Sendable`.
- Use a captured endpoint/key pair for operations whose authorization scope must not change in flight, including MCP and
  delegated image work. Capture the custom headers with that pair. Ordinary clients may read current settings per request.
- Revalidate the captured server identity before publishing the model catalog or using a summary. A credential change
  invalidates the open chat's remote choices without sending its draft or switching a local chat to remote inference.

## Custom Server Headers

- Settings > Server > Advanced edits an ordered list of custom HTTP header names and values. Store it with the endpoint
  and API key in the existing Keychain configuration record. Older records without headers decode as an empty list.
- Apply headers centrally to configured-server JSON, SSE, multipart, and raw-data requests, and explicitly to connection
  and LiteLLM health checks. Test Connection uses the unsaved server draft. Captured clients retain captured header values.
- Editing the onboarding URL or key invalidates pending checks and their results. Saving a different endpoint from
  onboarding must not implicitly copy another server's custom headers or automatic chat-ID header.
- Header names are ASCII HTTP tokens, unique case-insensitively, and at most 256 UTF-8 bytes. Values may be empty but must
  contain no control characters or line breaks and at most 8,192 UTF-8 bytes. Allow at most 32 headers and 65,536 combined
  name/value bytes.
- Reserve Authorization, Proxy-Authorization, Host, Content-Type, Content-Length, Connection, Transfer-Encoding, Trailer,
  TE, and Upgrade for the app or transport. User-Agent and provider-specific headers remain configurable.
- Validate at editing, persistence, and request construction boundaries; surface localized errors without header values.
- Custom headers are literal values shared by the configured server's requests. Changes to effective header names/values
  invalidate the existing authorization scope, like API-key changes; row identities, order, and name capitalization alone
  do not invalidate it.
- Requests carrying custom server headers, including connection/health checks, follow same-origin redirects only, including
  matching scheme and effective port. Skills Hub always requires same-origin redirects. Other requests without custom
  headers retain the session's existing redirect behavior.
  Capture the redirect policy with the request's header values so later settings changes cannot alter an in-flight policy.
  External downloads, browsing, and separate provider-enrichment URLs do not inherit server headers.

## Automatic Chat ID Header

- Advanced Server Settings offers a separate, disabled-by-default Send Chat ID option above static headers. The user supplies
  only a header name; store it as optional `chatIDHeaderName` in the same Keychain record. Missing or nil means disabled.
  Older stored records remain compatible, and legacy server/credential setters preserve this option.
- Reuse the existing conversation UUID, or its existing pending session UUID before persistence and for Private Chat.
  Sending, regenerating, editing/resending, and reopening a conversation retain its ID; new chats and forks use their own
  existing IDs. Do not generate substitute IDs for requests without a conversation.
- Capture the chat ID explicitly at the chat orchestration boundary and retain it in each client. Include it in regular
  and agent completions, compaction, web search and MCP execution, delegated image analysis/generation/editing, direct image
  work, and chat transcription/speech. Do not resolve identity from the currently selected chat during request construction.
- Model listing/enrichment, tool discovery, connection/health checks, standalone audio screens, and external downloads have
  no chat context and omit the automatic header. Static headers retain their existing behavior.
- Apply the same token, reserved-name, and name-length rules as static headers; reject case-insensitive collisions with
  static names. An enabled empty name is invalid. Count the automatic header and its 36-byte UUID toward combined limits.
- Enabling, disabling, or renaming the automatic header invalidates the MCP authorization scope; capitalization-only edits
  and the actual per-chat UUID do not. Requests carrying it use the same same-origin-only redirect policy as static headers.

## OpenAI-Compatible Endpoints

- `GET /models` is the required model catalog endpoint.
- `POST /chat/completions` serves ordinary streaming chat, streaming text/vision agent rounds, and non-streaming calls
  including native image-generation agent rounds. Never advance the compaction cursor on a summary with
  `finish_reason: "length"`, even when the response contains text.
- Encode streaming and non-streaming `ChatCompletionRequest` bodies with sorted JSON object keys, including nested
  tool schemas, so unchanged definitions serialize consistently across turns. Preserve array order and string values.
- Streaming requests use SSE data events and terminate on `[DONE]`. Accept `data:` with or without one following space,
  join multiple data fields with newlines, and dispatch only at a blank-line event boundary. Support LF, CRLF, and CR line
  endings and an initial UTF-8 BOM; ignore comments and other fields. Discard an unfinished event at EOF. Decode content,
  reasoning, usage, and native image deltas without retaining raw chunks after processing.
- Agent requests send OpenAI-compatible `tools`, `tool_choice: "auto"`, assistant `tool_calls`, and `role: "tool"`
  messages as specified in `agent-tool-calling.instructions.md`.
- Agent streaming requests include usage reporting. Accumulate optional tool-call identity/name/argument deltas by index;
  the response DTO for a complete tool call must not be used to decode an individual delta. Read trailing usage chunks with
  empty choices. Require a terminal choice and successful transport completion before returning an assembled response.
- Fail malformed agent chunks instead of skipping them; dropped argument fragments must not change an executed tool call.
  Do not expose raw payloads in errors or automatically resend a failed streaming completion.
- Notify the agent when the selected choice first contains decoded tool-call deltas, before validating those calls. Stop
  publishing text and reasoning for that round, while still accumulating and validating its full response.
- Multimodal input uses `image_url` content parts with base64 data URLs after the attachment preparation and size checks.
  PDFs remain text extraction inputs.
- Historical assistant images must not become `image_url` parts in assistant content: the base Chat Completions contract
  accepts images as user input. At request serialization, keep assistant text and tool transcripts in their original roles
  and include those images, with their canonical attachment UUIDs and assistant-origin context, in the next user message.
  If no user follows, append one context-only user message after the completed transcript. Never interrupt a tool-call/result
  block or mutate persisted history. Use the same projection for regular, agent, streaming, and buffered completions.

## Chat Model Configuration

- Settings > Chat stores an optional global block of temperature, max tokens, top P, and context window in local
  `UserDefaults`. These defaults are installation-wide and are not part of conversation backups or iCloud synchronization.
- A conversation with any custom model parameter or context window uses its entire own block. Otherwise it uses the global
  block. Never merge individual fields or copy global values into persisted conversation overrides. Resetting all chat
  options restores global inheritance; resetting global options restores the unconfigured defaults.
- Sending, regenerating, and editing/resending capture the selected block for the whole turn, including agent rounds and
  preflight compaction. Global changes affect subsequent turns, not an active turn. Private Chat uses the same selection
  without persisting conversation overrides.
- Omit unset generation parameters and retain the existing model output cap. An unset context window falls back to model
  metadata. Context usage, request budgeting, and compaction use the same effective window; stale-conversation checks
  compare the captured conversation overrides, independently of the global block.
- Apply defaults at the chat orchestration boundary. Auxiliary summarization and delegated specialist requests retain their
  own parameters; dedicated image generation retains its existing request contract.

## LiteLLM Enrichment And Fallback

- `GET /model/info` is optional LiteLLM enrichment for capabilities, provider, mode, context/output limits, pricing, and
  supported output modalities. Match enrichment to `/models` by model ID.
- Prefer a nonempty `model_info.litellm_provider`. Otherwise, use only a recognized outer `litellm_params.model`
  prefix for provider identity (for example, `lm_studio/mistral/...` identifies LM Studio).
- In Models, `realtime` entries appear in a separate Realtime section when available. On load and refresh, retain the
  saved Realtime selection if eligible, otherwise select and save the first available Realtime model. This local default
  is independent of chat, STT (`audio_transcription`), and TTS (`audio_speech`) and does not enable a realtime transport.
- If `/model/info` is missing, fails, or is empty, keep `/models` usable. Treat capabilities, limits, pricing, and usage as
  optional; conversations may use a manually configured context window.
- When enrichment is unavailable, attempt Ollama `/api/show` capability enrichment from the server root without making
  that endpoint a prerequisite for chat.
- `supported_output_modalities` containing `image` adds `.imageGeneration` without changing model mode. Vision does not
  imply image generation, and absent metadata does not imply either capability.
- `ollama_chat/<model>` uses Ollama's structured chat tool-call transport and may retain `.functionCalling`.
  `ollama/<model>` uses legacy generate/JSON emulation; remove `.functionCalling` and
  `.parallelFunctionCalling` from that route even when metadata advertises them.

## Manual Model Capabilities

- Model details can replace automatic capabilities with a complete manual selection, including an empty selection.
  `LLMModel` retains detected capabilities separately; its effective capabilities use the override when present.
- Apply overrides after all catalog enrichment, including LiteLLM and Ollama. Automatic detection and its route filters
  remain the default; an explicit manual selection takes precedence over their detected capability set.
- Store overrides locally through `SettingsManager` in `UserDefaults`, keyed by normalized server base URL (including its
  path) and exact model ID. Hash the compound storage key rather than persisting the endpoint in preference keys. A missing
  entry means automatic detection; an empty array means a manual selection with no optional capabilities.
- Overrides survive catalog refreshes and server switches. Restoring automatic detection removes that model's override;
  deleting all app data removes every override. They are not conversation data, backups, or iCloud-synchronized settings.
- Saving updates only the Models screen's in-memory catalog and specialist selectors. Open chats keep their loaded models;
  subsequent catalog loads apply the saved override. Do not broadcast changes or refresh open chats.
- Manual capabilities do not change model mode, provider, limits, prices, or transports. Vision, function calling, and image
  generation reuse their existing capability-dependent behavior. Other capability flags retain their informational role.
  Dedicated image models remain generators by mode even without an image-generation capability flag.

## Native And Dedicated Images

- A chat or completion model with `.imageGeneration` remains on `POST /chat/completions` and requests image/text output
  modalities. Do not redirect it to an image endpoint based only on capability metadata.
- Read native generated images from message images in non-streaming completions and delta images in SSE. Accept only
  bounded `data:image/...;base64,...` values, validate the decoded image, and derive its actual MIME type. Do not download
  remote URLs returned in chat image fields.
- Dedicated `.imageGeneration` models use `POST /images/generations`; the existing dedicated edit flow uses multipart
  `POST /images/edits`. Dedicated responses may contain bounded base64 data or an HTTP(S) URL handled by the existing image
  repository.
- The agent's `edit_image` tool reuses that multipart edit flow with one explicitly resolved conversation image and the
  selected dedicated, vision-capable image specialist. Its authorization scope and eligibility are checked again after
  attachment preparation, immediately before upload. It never falls back to text-only generation or a chat transport.
- Dedicated generation requests include `response_format: "b64_json"` only for explicit `dall-e-2` and `dall-e-3` IDs;
  omit it for GPT image models and unknown or aliased IDs, which may return base64 data or an HTTP(S) URL.
- Chat image generation accepts text only, returns the first native image, supplies no tools, and has no fallback to a
  dedicated endpoint. Dedicated generation and editing must not be described as the same capability.
- Generated output is capped at 25 MiB. Preserve typed image data out of model-facing tool text and persist it according to
  `agent-tool-calling.instructions.md`.

## LiteLLM-Specific Endpoints

- `POST /v1/search/{search_tool_name}` executes web search and `GET /v1/search/tools` discovers configured search tools.
  Search behavior belongs to `web-browsing.instructions.md`.
- Skills Hub uses optional `GET /skill-hub/skills` routes. Follow `skills.instructions.md` for discovery, preview,
  authenticated archive downloads, chat ID handling and scope checks. Hub availability is independent of MCP.
- `GET /v1/mcp/server` discovers MCP servers, `GET /mcp-rest/tools/list?server_id=...` discovers their tools, and
  `POST /mcp-rest/tools/call` executes a tool with server ID, original tool name, and parsed object arguments.
- After successful tool discovery, absent or empty server `allowed_tools` metadata adds no client-side restriction:
  LiteLLM can redact it to `[]` for route-restricted virtual keys, while the tools endpoint enforces server permissions.
  Nonempty lists still filter discovered tools. An empty successful tool response removes previous tools. For failed-server
  retention, preserve the conservative policy: an explicit empty list does not retain previous tools or enabled IDs.
- Missing search or MCP endpoints disable only those optional features. They must not prevent model listing or chat.
- Connection testing uses `GET /models`. LiteLLM detection separately uses `GET /health/readiness` and requires a successful
  JSON response containing `litellm_version`.
- Audio transcription uses `POST /v1/audio/transcriptions`; speech synthesis uses `POST /v1/audio/speech`.
- Read Aloud uses the selected `audio_speech` model and its stored voice (default `alloy`). Trim surrounding whitespace
  from custom voice IDs and retain the previous voice on empty input. Resetting app data clears all per-model voices.
- Synthesize short replies in one request. For longer, completed replies, group whole sentences and split only after
  sentence-ending periods (including their CJK equivalents). Keep long sentences intact and include any unpunctuated
  tail. Reuse the reading's captured chat client, model and voice for every request. Start at most one request ahead,
  only once the current clip is playing; never replay completed clips on error.

## Security And Logging

- Validate HTTP status before decoding. Map authentication, rate limiting, transport, timeout, and malformed responses to
  the existing typed errors without exposing server payloads. Preserve current cancellation behavior unless the task
  explicitly changes it together with its callers.
- Preserve the limits already enforced for generated images, MCP values, tool results, and delegated image inputs. New or
  changed upload and download paths should reject oversized content as early as their transport API permits. Accept remote
  image downloads only on the dedicated image response path and only over HTTP(S).
- Log request method, relative endpoint, status, counts, sizes, timing-relevant state, and redacted errors only in debug
  builds. Never log request or response payloads, SSE chunk previews, prompts, messages, tool arguments/results, OCR,
  base64/data URLs, downloaded content, API keys, or authorization scopes.
