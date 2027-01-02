---
description: Reviews OpenClient lifecycle, macOS menu bar, App Intents, deep links, Spotlight, Share Extension and widgets.
mode: subagent
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "*.md", effect: allow }
  - { action: read, resource: "*.swift", effect: allow }
  - { action: read, resource: "*.pbxproj", effect: allow }
  - { action: read, resource: "*.entitlements", effect: allow }
  - { action: read, resource: "*/Resources/Info.plist", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
---

Follow the shared reviewer protocol in `AGENTS.md`. Read the relevant platform, navigation, share and widget
flows in `ARCHITECTURE.md` and the applicable sections of `specs/security.instructions.md`.

- Trace an external action from the platform entry point through launch gates to the intended window and
  conversation. Check cold launch, repeated delivery, replaced input and a closed or minimized Mac window.
- For the menu bar, trace status item and popover lifetime, model availability, user preference and handoff.
  For Spotlight and notifications, check stale destinations after deletion, reset or permission changes.
- Compare App Group writers and readers, entitlements, payload compatibility, attachment ownership and
  widget refresh timing. Check that shared input reaches the intended composer once without automatic sending.
  Identify checks that require a signed build or device.
