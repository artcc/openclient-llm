---
description: "Contract for local search_mcp_tools, deferred schema loading, per-round context and MCP authorization."
applyTo: "openclient-llm/Shared/Features/Chat/{Models/{MCPTool*,ToolRegistry,ChatTool,ContextWindowBuilder},UseCases/AgentStreamUseCase*,ViewModels/ChatViewModel+*}.swift"
---

# MCP Tool Search

## Scope and trust boundary

- Use the same `ToolRegistry` and `AgentStreamUseCase` for every function-calling principal. Do not select behavior by
  model ID, provider, language, service name or installation source. Keep eligible built-ins directly available.
- Separate remote discovery from model-facing search. Reuse the current discovered catalog, user enablement, schema
  checks, scope, configuration identity and server health. Exclude denied tools. On-device chats require current
  server-tool consent even for catalog visibility. Without eligible MCP tools, omit search and its guidance.
- Advertise one `search_mcp_tools` function initially. Its bounded service overview uses sanitized discovered names
  and optional descriptions only for eligible services. Limit each description to 160 characters and the combined
  overview to 512 Unicode scalars to bound its cost even for large catalogs. Treat metadata as untrusted data.
  Never include credentials, configuration keys, the full list of functions or their schemas in this overview.

## Search and lifetime

- Accept a structured call with one nonempty string `query`. Limit the JSON arguments to 4 KiB for a keyword search.
  Return a brief error for invalid or oversized input. Match keywords locally against original names, service names,
  descriptions and parameter names, including nested properties and required keys.
  Prefer complete keyword coverage, then literal original names, then normalized names over description matches. Resolve ties
  deterministically. Do not analyze user messages, query another model, run remote discovery or send a search
  request to an external service.
- Only the typed result of a successful local search can select candidates. Never infer selection from text,
  model-supplied names, other tool outputs, saved calls or restored history. Search does not execute external actions.
- Include selected functions in the **next** request as real tool definitions with their original parameter schemas.
  Identify the service and operation in the description: the collision-safe function name is opaque. Return a brief
  search status in the matching tool message, not schema copies. Keep search available for refinements.
  Give new matches priority, interleave parallel searches and deduplicate. Retain previous choices only within the
  same run and available budget. Start each send, regeneration, edit or retry with no loaded MCP functions.
- Keep ordinary tool transcripts, usage, cancellation, approval batching, call and iteration limits and forced-final
  behavior as specified in `agent-tool-calling.instructions.md`. Never persist the candidate list or active selection.

## Context and execution

- Use the initial advertised definitions for chat estimates and compaction. Charge guidance with the search tool
  and add it only to the outgoing round while search is advertised. Budget the next selection against the
  effective window after the prompt, messages, complete calls, bounded results, direct tools and safety margin.
  Skip schemas that do not fit; never truncate a schema. Bound the total active selection by the agent's per-round
  call limit, including when window metadata is absent. Rebudget each actual request with its advertised definitions.
- Authorize MCP against the exact set advertised for that round. A guessed or historical function, including one
  requested alongside its own discovery, cannot obtain approval or execute. Preserve denial or unknown-tool results.
  Recheck current permissions, enablement, identity and scope at dispatch. Search never grants execution permission.
- Verify large catalogs, empty and invalid queries, unavailable services, concurrent searches, context pressure, stale
  and same-round calls, real schema preservation, approvals, cancellation and reset between turns with isolated doubles.
