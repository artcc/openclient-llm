---
description: Reviews OpenClient conversation behavior, drafts, attachments, streaming replies, edits, retries and forks.
mode: subagent
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "*.md", effect: allow }
  - { action: read, resource: "*.swift", effect: allow }
  - { action: read, resource: "*.pbxproj", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
---

Follow the shared reviewer protocol in `AGENTS.md`. Start with Chat Execution in `ARCHITECTURE.md` and
the applicable chat, model and tool specifications listed in `AGENTS.md`.

- Trace a user action through `ChatViewModel`, turn preparation, dispatch, incremental updates and the
  saved conversation. Track conversation and message IDs, captured model, media and draft revision.
- Compare success with cancellation, rejection and retry. Check edits, regeneration, forks and compaction
  for duplicate messages, lost attachments, discarded input or updates applied to the wrong turn.
- Check the affected entry points, including restored history, Private Chat and macOS menu bar handoff.
  For speech or image flows, trace interruptions and late results back to the originating chat.
  Leave wire decoding to `network-reviewer` and tool execution policy to `agent-tools-reviewer`.
