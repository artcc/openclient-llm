# AGENTS.md

Project-wide orchestration guide. Read this file before changing the repository, then read every specification relevant to the task. Focused specifications are living project contracts and must remain aligned with the implementation.

## Source Of Truth

Use this precedence according to the kind of information involved:

1. The user's explicit request and constraints for the current task.
2. Repository configuration and manifests for configured facts, including `openclient-llm.xcodeproj/project.pbxproj`,
   `.swiftlint.yml`, plists, entitlements, schemes, and CI workflows.
3. The focused specification for intended behavior, invariants, compatibility, and implementation constraints; a more
   specific spec takes precedence over this overview.
4. Compiled source code and tests as evidence of the current implementation and established local conventions.
5. This file for project-wide orchestration.
6. Descriptive documentation and examples, which must not override configuration, specifications, or implementation.

Repository instructions take precedence over generic agent guidance. A disagreement between a spec and the code is project
drift, not permission to ignore the spec. Determine whether the task changes the contract or restores the implementation;
then update both in the same change. If intent remains unclear, stop and ask for clarification.

## Operating Rules

- Work only inside this repository. The only exception is an artifact outside it that the user explicitly provides.
- Do not inspect installed SDKs, `DerivedData`, caches, system libraries, package caches, or other external paths to infer
  implementation details. Prefer official online documentation for external APIs, especially Apple frameworks.
- Read directly related files and all applicable specs before editing.
- Preserve the architecture, conventions, and nearby implementation patterns unless the task explicitly changes them.
- Keep applicable specs synchronized whenever behavior, compatibility, architecture, or a documented invariant changes.
  Do not leave a known mismatch for a later documentation pass.
- Keep specifications focused on current contracts and guidance. Exclude pending improvements and technical debt.
- Do not discard, overwrite, or reformat unrelated user changes. Limit edits to the requested scope.
- Do not add or update dependencies without explicit permission. Read package declarations from the Xcode project rather
  than duplicating their inventory here.
- Requests to implement features, fixes, or other code changes include local review and verification by default unless
  the user limits them. See Change Completion. Ask before unrelated validation, formatting, launching the app outside
  tests, or checks requiring external services, accounts, credentials, or destructive operations.
- Use the project `xcode-verify` skill for Xcode validation; it owns setup and fallback details, while
  `.xcodebuildmcp/config.yaml` owns the default project, scheme, and simulator selection.
- Do not commit, push, amend, or perform destructive Git operations unless explicitly requested.
- Write all GitHub issue and Pull Request titles and descriptions in English. Apply relevant existing labels whenever
  permissions allow, using issue forms and the Pull Request template when available.
- Run `git diff --check` before reporting implementation work complete, unless the user forbids Git commands.

## GitHub Projects

- Use the `github` MCP for `artcc/openclient-llm` issues and the `github_projects` MCP for the public
  [OpenClient Kanban](https://github.com/users/artcc/projects/2/views/2) (user `artcc`, project 2). If an operation
  is unavailable, report it rather than falling back to the CLI or direct API calls.
- For tracked work, read the issue and its card before starting. Search for duplicates before creating an issue.
  Only make GitHub changes the user has authorized. Add selected issues to the board, not a second card for each PR.
- Check the current project fields before updating a card. Set `Platform` to the affected platforms and `Priority`
  to the agreed urgency. Preserve existing values unless the scope or priority changes.
- Let the project workflow assign `Ideas` on entry. Move accepted work to `Backlog` and use `Next Release` only
  when the maintainer selects it for the upcoming release.
- Move work to `In Progress` when implementation starts and `Testing` when a build is available for validation.
  After verification, close the issue as completed when authorized and let the workflow set `Done`.
- Verify project updates through MCP and report the issue link, resulting status, and any pending transition.

## Specifications

Specifications use the `.instructions.md` suffix and valid YAML front matter with a `description`; add `applyTo` when the
scope is expressible by path. Update this table when adding or removing a spec.

| File | Read when |
|---|---|
| `specs/agent-tool-calling.instructions.md` | Implementing tool calling, tool UI, or the agent loop. |
| `specs/architecture.instructions.md` | Creating Swift files, features or targets, changing dependencies or layer boundaries, or updating `ARCHITECTURE.md`. |
| `specs/changelog.instructions.md` | Updating `CHANGELOG.md`. |
| `specs/chat-visual-style.instructions.md` | Designing chat-specific SwiftUI. |
| `specs/code-style.instructions.md` | Writing or reviewing Swift style. |
| `specs/concurrency.instructions.md` | Working with async code, isolation, tasks, or `Sendable`. |
| `specs/conversation-backup-format.instructions.md` | Changing conversation backup export, import, validation, or versioning. |
| `specs/design-ui.instructions.md` | Designing general SwiftUI, accessibility, haptics, or animation. |
| `specs/icloud-sync.instructions.md` | Changing iCloud synchronization, storage, conflicts, or cloud data management. |
| `specs/litellm-api.instructions.md` | Changing LiteLLM/OpenAI-compatible API integration. |
| `specs/mcp-tool-search.instructions.md` | Changing MCP discovery in chat, deferred tool selection, round budgets, or authorization. |
| `specs/on-device-models.instructions.md` | Implementing downloadable MLX models, Apple on-device inference, chat routing, or optional server tools for on-device chats. |
| `specs/readme.instructions.md` | Updating `README.md` or `ARCHITECTURE.md`. |
| `specs/revenuecat.instructions.md` | Configuring RevenueCat or changing Tip Jar products, purchases, subscriptions, migration, or restoration. |
| `specs/security.instructions.md` | Handling sensitive data, input, credentials, networking, or security review. |
| `specs/skills.instructions.md` | Implementing LiteLLM Skills Hub discovery, controls, activation, ZIP resources, or agent integration. |
| `specs/swiftui-multiplatform.instructions.md` | Building shared iOS, iPadOS, or macOS SwiftUI. |
| `specs/testing.instructions.md` | Adding or changing tests, fixtures, or mocks. |
| `specs/version.instructions.md` | Changing release versions, build metadata, TestFlight and App Store notes, or localized Remote Config content. |
| `specs/web-browsing.instructions.md` | Implementing web search or browsing features. |

## Architecture At A Glance

- The app uses SwiftUI and connects to a user-configurable LiteLLM/OpenAI-compatible server.
- Shared app code belongs in `openclient-llm/Shared/` and is compiled by the iOS/iPadOS and macOS app targets.
- Platform-only app code belongs in `openclient-llm/` or `openclient-llm-macOS/` as appropriate.
- `ShareExtension` is standalone and does not link the shared feature layer. `WidgetsShared/` is compiled by both widget
  extensions; widget targets likewise do not link the shared feature layer.
- Cross-target App Group models and stores must retain intentional target membership and compatible persisted formats.
- Follow [Layering](specs/architecture.instructions.md#layering): View → ViewModel → UseCase. Views and ViewModels
  must not access Managers, Repositories or infrastructure directly. Inject protocol-backed UseCases into ViewModels.
- Follow [Incremental migration](specs/architecture.instructions.md#incremental-migration) for legacy dependencies.
  Keep migrations within the explicitly approved scope.
- ViewModels use `@Observable`, remain explicitly `@MainActor`, own asynchronous state mutation, and generally receive UI
  events through `send(_:)`. Do not introduce `ObservableObject` or `@Published`.
- `SettingsManager` is the app-facing settings facade: its credential and authorization-scope APIs delegate to
  `KeychainManager`, while non-sensitive preferences use `UserDefaults`. Preserve that storage boundary.

## Code Review

- Check the agreed scope for regressions, unintended behavior changes, and verifiable bugs, including pre-existing
  defects. Distinguish new defects from existing ones and intentional changes.
- For each finding, identify the trigger, expected behavior and actual impact. Verify it with a failing test,
  reproducible steps or a concrete code path that demonstrates the failure. Prioritize realistic user flows and
  high-impact risks such as data loss, privacy breaches or unintended charges.
- When fixes are authorized, correct confirmed defects in scope, rerun affected checks and review the result.
  Stop when a pass finds no further verifiable defects in scope. Speculative scenarios, optional improvements
  and unrelated issues do not justify another review cycle.

## Change Completion

- For implementation work, apply [Code Review](#code-review) to the complete change, including new files, against
  the request, applicable specs and affected platforms. Add or update focused regression tests for changed behavior.
- Run the smallest relevant local tests first, then the affected builds and required broader checks per `xcode-verify`.
  Inspect compiler and SwiftLint diagnostics. If blocked, report the blocker and remaining gaps. Keep unrelated
  findings separate.
- Keep user-facing source strings in English. Translate and verify every new or changed `Localizable.xcstrings`
  entry in all supported project languages in the same change, following
  [Accessibility And Localization](specs/design-ui.instructions.md#accessibility-and-localization).
- When editing localized text in `TestFlight/*.txt`, `config-dev.json` or `config.json`, cover all languages
  for that resource as defined in `specs/version.instructions.md`.
- Follow `.swiftlint.yml` rather than copying its numeric thresholds into guidance.
- Verify target membership when creating or moving source files.
- Before completing any change, check that `ARCHITECTURE.md` still matches the project. Update it in the same change
  whenever the structure, target or feature boundaries, layer responsibilities, platform strategy, or documented data
  flows change. Leave it untouched when the overview remains accurate.
- Report what changed, what was not validated, and any remaining risks.
