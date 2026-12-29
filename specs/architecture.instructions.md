---
description: "Use when creating Swift files or features, assigning target ownership, or changing View, ViewModel, UseCase, Repository, Manager, networking, or storage boundaries."
---

# Architecture

## Target Ownership

- Put code shared by the iOS/iPadOS and macOS apps in `openclient-llm/Shared/`.
- Put genuinely platform-specific app code in the corresponding app target directory. Use conditional compilation only
  for small platform differences inside otherwise shared code.
- Keep `ShareExtension` independent from the shared feature layer. Maintain compatible transfer types at its App Group
  boundary rather than coupling the extension to app-only code.
- Put widget code shared across platforms in `WidgetsShared/`. Widget extensions must not depend on the shared app feature
  layer.
- Treat files intentionally compiled into several apps or extensions as cross-target contracts. Verify target membership,
  platform availability, persistence compatibility, and extension-safe APIs when changing them.
- Read target membership, deployment settings, build settings, and package dependencies from the Xcode project. Do not
  infer them from folder names or duplicate inventories in guidance.

## Layering

All new app feature operations follow this dependency direction:

```text
View → ViewModel → UseCase
                      ├── Manager
                      ├── Repository → APIClient / local storage
                      └── UseCase
```

- Views render state and send events to ViewModels. Keep navigation, native presentation and focused UI adapters
  for file import, transfer or remote media at the presentation edge. Views must not invoke UseCases directly.
- ViewModels own presentation state, UI tasks, cancellation and error presentation. Use `@Observable`, keep explicit
  `@MainActor`, and prefer `send(_:)` while preserving established awaitable APIs. UseCases are the only operational
  dependencies of a ViewModel. Models, value types and pure helpers may be used directly.
- UseCases own business rules and operations. Reuse an existing UseCase or group closely related operations behind
  one protocol. A thin UseCase is valid when it isolates a service. Avoid a separate type for each getter or setter.
  UseCases may compose other UseCases without cycles.
- Repositories own data access, mapping and persistence. They may use infrastructure and services required for
  those responsibilities.
- Managers encapsulate shared settings, credentials, synchronization, routing, device and SDK services. Keep service
  lifetimes and shared instances behind the UseCase boundary. UseCases, Repositories and Managers must not depend
  on Views or ViewModels.
- `APIClient` is the primary boundary for the configured LiteLLM/OpenAI-compatible API and streaming transport.
  Specialized repositories may use focused `URLSession` clients for pre-configuration checks, provider enrichment, or
  external resources. Feature-specific mapping stays near the repository or feature that owns the contract.

### Dependency boundaries

- Views and ViewModels, including their extensions, must not construct, receive, call or expose Managers,
  Repositories, network clients, storage or equivalent services. This includes logging, `UserDefaults` and direct
  observation or publication of business events through `NotificationCenter`.
- A service protocol, `.shared`, a static method, an environment value, a factory or a closure that forwards a
  service call still counts as direct access. Do not expose a service through ViewModel state or a UseCase result.
- Inject UseCases by protocol through the ViewModel initializer. Give UseCases protocol-backed dependencies for
  replaceable services. Resolve services inside UseCases or during app composition. For per-request dependencies,
  pass the captured inputs to the UseCase and keep client and repository construction behind it. Keep SDK startup
  and platform entry points in the app integration layer.
- For live updates, expose typed values or events through a UseCase. The ViewModel owns the observation task and
  projects results into presentation state. Preserve the required process, window or operation lifetime.

For example, `SettingsViewModel` accepts `ManageAppIconUseCaseProtocol` and receives `AppIconSettings`.
`ManageAppIconUseCase` consumes `AppIconManagerProtocol`. Injecting `AppIconManagerProtocol` into the ViewModel
would still couple the screen to the service.

### Incremental migration

Apply these rules to new dependencies and changes to existing operations. Do not copy or extend legacy direct access.
Existing dependencies may remain untouched outside the approved scope. Migrate one Manager at a time with explicit
approval for that Manager. Preserve behavior and avoid unrelated refactoring. Check all affected ViewModels, extensions
and views for remaining access, follow [testing guidance](testing.instructions.md#validation), and update the
[migration tracker](../IMPROVEMENTS.md#manager-migration) after verification. Stop before the next Manager.

## Feature Structure

- Organize feature code by ownership, creating only the Models, Repositories, UseCases, ViewModels, and Views folders the
  feature actually needs.
- Follow the nearest feature when choosing between a single file and a cohesive `Type+Concern.swift` split.
- Avoid moving code into `Core` merely because it is reusable once; promote it only when it has stable cross-feature
  ownership.
- Preserve persisted formats, deep links, App Group identifiers, and extension contracts unless migration and compatibility
  are explicitly part of the task.

## Structural Changes

- New Swift files require the standard repository header and correct target inclusion.
- Check `ARCHITECTURE.md` before completing each change. Keep the overview current in the same change, following
  the scope and style in `readme.instructions.md`.
- Apply `concurrency.instructions.md`, `code-style.instructions.md`, and platform/UI specs in addition to this file when
  their scopes are involved.
