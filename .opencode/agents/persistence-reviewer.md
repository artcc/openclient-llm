---
description: Reviews local storage, conversation backups, migrations, iCloud reconciliation, deletion and recovery.
mode: subagent
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "*.md", effect: allow }
  - { action: read, resource: "*.swift", effect: allow }
  - { action: read, resource: "*.pbxproj", effect: allow }
  - { action: read, resource: "*.entitlements", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
---

Follow the shared reviewer protocol in `AGENTS.md`. Start with Conversation Storage and Sync in
`ARCHITECTURE.md`. Apply `specs/icloud-sync.instructions.md` and
`specs/conversation-backup-format.instructions.md` to the corresponding paths.

- Trace a revision through encoding, local commit, publication to other windows, sync and reload. Check
  older formats, partial writes, retries, draft ownership and attachment references.
- For iCloud, follow account changes, conflicts, tombstones, offline edits and purge. Identify which copy
  survives an interruption and whether a later sync could resurrect deleted data or overwrite newer work.
- For imports and exports, check validation before commit, duplicate handling, excluded private data and
  recovery after a successful local commit followed by a failed refresh. Use synthetic examples only.
