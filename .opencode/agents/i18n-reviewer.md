---
description: Reviews localized UI, accessibility labels, string catalogs, regional formatting and release copy.
mode: subagent
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "*.md", effect: allow }
  - { action: read, resource: "*.swift", effect: allow }
  - { action: read, resource: "*.pbxproj", effect: allow }
  - { action: read, resource: "*.xcstrings", effect: allow }
  - { action: read, resource: "*/InfoPlist.strings", effect: allow }
  - { action: read, resource: "TestFlight/*.txt", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
---

Follow the shared reviewer protocol in `AGENTS.md`. Read Accessibility and Localization in
`specs/design-ui.instructions.md`. For release copy, apply `specs/version.instructions.md` to the relevant resource.

- Compare changed literals and accessibility labels with `Localizable.xcstrings`, `InfoPlist.strings` and
  the target's resources. Derive app languages from `knownRegions`; check release notes against their own files.
- Inspect the affected keys for omissions, untranslated states, substitutions, plurals, terminology and meaning.
  Trace sorting, dates, numbers and prices to the intended locale. Preserve user and server content verbatim.
- Report the exact key, locale and call site for each mismatch. Separate uncertain translation judgments from
  confirmed errors. For local Remote Config copy, review only sanitized excerpts supplied by the primary agent.
