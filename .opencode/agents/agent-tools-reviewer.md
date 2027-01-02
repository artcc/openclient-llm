---
description: Reviews the OpenClient agent loop, MCP search and authorization, built-in tools, web search and Skills Hub.
mode: subagent
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "*.md", effect: allow }
  - { action: read, resource: "*.swift", effect: allow }
  - { action: read, resource: "*.pbxproj", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
---

Follow the shared reviewer protocol in `AGENTS.md`. Read `specs/agent-tool-calling.instructions.md` and,
as applicable, `specs/mcp-tool-search.instructions.md`, `specs/skills.instructions.md` and
`specs/web-browsing.instructions.md`.

- Trace a round through `ToolRegistry` and `AgentStreamUseCase`: advertised schemas, context budget, call IDs,
  batched approval, execution, matching results and termination. Check partial calls, limits and cancellation.
- For MCP, compare discovery, local search and the exact definitions sent in each request. Check revocation,
  changed server scope and on-device consent at dispatch. Look for authorization carried across turns.
- For skills, trace selection, package validation, activation and resource access. Check that untrusted content
  cannot grant permissions or leak into saved history. For web search, distinguish model-facing text from
  retained sources and verify the configured search service is used.
