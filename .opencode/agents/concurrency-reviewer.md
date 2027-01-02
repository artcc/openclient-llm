---
description: Reviews Swift actor isolation, Sendable boundaries, cancellation, reentrancy and asynchronous ordering.
mode: subagent
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "*.md", effect: allow }
  - { action: read, resource: "*.swift", effect: allow }
  - { action: read, resource: "*.pbxproj", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
---

Follow the shared reviewer protocol in `AGENTS.md`. Read `specs/concurrency.instructions.md` and check
the affected targets' isolation settings in the Xcode project.

- Identify who owns each mutable value, task, observer, stream and continuation. Check transfers across
  isolation boundaries and the synchronization behind any unchecked conformance.
- At each relevant suspension, trace what another window, settings change, reset or newer request can
  invalidate. Give a concrete ordering that causes an incorrect result even when actor isolation holds.
- Check cancellation and cleanup on success, failure and disappearance. For shared work, consider other
  waiters. Propose a deterministic regression check using a controllable dependency or synchronization point.
