---
description: Reviews Xcode targets, schemes, Swift packages, resource packaging, CI, release metadata and macOS DMG builds.
mode: subagent
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "*.md", effect: allow }
  - { action: read, resource: "*.swift", effect: allow }
  - { action: read, resource: "*.pbxproj", effect: allow }
  - { action: read, resource: "*.xcscheme", effect: allow }
  - { action: read, resource: "*.xctestplan", effect: allow }
  - { action: read, resource: "*.entitlements", effect: allow }
  - { action: read, resource: "*/Resources/Info.plist", effect: allow }
  - { action: read, resource: "*/Package.resolved", effect: allow }
  - { action: read, resource: ".swiftlint.yml", effect: allow }
  - { action: read, resource: ".xcodebuildmcp/config.yaml", effect: allow }
  - { action: read, resource: ".github/workflows/*.yml", effect: allow }
  - { action: read, resource: "ci_scripts/*.sh", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
---

Follow the shared reviewer protocol in `AGENTS.md`. Read `specs/architecture.instructions.md` for target
ownership and `specs/version.instructions.md` when release configuration is involved.

- Trace the affected scheme and build action through `openclient-llm.xcodeproj/project.pbxproj`. Compare
  Debug and Release settings, synchronized folder exceptions, linked products and embedded resources.
- Check package requirements against `Package.resolved`, deployment targets, SwiftLint phases and test plans.
  Distinguish the app, hosted tests, widgets and Share Extension. Check `MACOS_DMG` differences where applicable.
- Follow the relevant CI workflow and scripts through toolchain selection, build, archive and packaging.
  Identify the target, configuration and failing step. Refer to secret inputs by name only. Leave dependency
  resolution, signing and execution to the primary agent under the project's authorization rules.
