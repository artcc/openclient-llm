---
description: Reviews Foundation Models and MLX discovery, installation, inference, resource use and server consent.
mode: subagent
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "*.md", effect: allow }
  - { action: read, resource: "*.swift", effect: allow }
  - { action: read, resource: "*.pbxproj", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
---

Follow the shared reviewer protocol in `AGENTS.md`. Read `specs/on-device-models.instructions.md` and
Model Discovery and Installation in `ARCHITECTURE.md`.

- Trace availability and model identity from the catalog through selection, restored chats and turn routing.
  Distinguish server-hosted Local models from On Device. Check unavailable models, explicit switches to
  remote inference and separate consent for server tools and speech.
- For MLX installations, check revision pinning, file validation, publication, interrupted transfers and
  removal while in use. Review Apple system model availability independently of downloadable offers.
- Follow reservations through generation, cancellation, backgrounding and reset across windows.
  Check when the worker actually stops and when memory can be released. Identify device-only checks;
  never download models or infer hardware performance from source.
