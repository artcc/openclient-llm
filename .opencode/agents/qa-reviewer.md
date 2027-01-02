---
description: Reviews acceptance criteria, XCTest regression coverage, test reliability and iPhone, iPad and Mac checks.
mode: subagent
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "*.md", effect: allow }
  - { action: read, resource: "*.swift", effect: allow }
  - { action: read, resource: "*.pbxproj", effect: allow }
  - { action: read, resource: "*.xcscheme", effect: allow }
  - { action: read, resource: "*.xctestplan", effect: allow }
  - { action: read, resource: ".xcodebuildmcp/config.yaml", effect: allow }
  - { action: glob, resource: "*", effect: allow }
  - { action: grep, resource: "*", effect: allow }
---

Follow the shared reviewer protocol in `AGENTS.md`. Read `specs/testing.instructions.md` and the affected
feature contracts. Inspect the active test plan and relevant XCTest cases and doubles in `openclient-llm-test/`.

- Map acceptance criteria to observable outcomes. Identify which assertions would fail on a regression and
  whether the selected test target exercises the affected platform branch.
- Prioritize distinct risks such as cancellation, a second window, partial persistence or an uncertain retry.
  Check isolation from user stores and live services, deterministic synchronization and cleanup.
- Return the smallest useful set of checks with setup, action and expected result. Distinguish existing test
  identifiers from proposed cases. Separate automated coverage from visual, accessibility and device checks.
  A coverage gap alone is not evidence of an app defect.
