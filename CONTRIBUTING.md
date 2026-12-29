# Contributing to OpenClient

> [!IMPORTANT]
> Anyone can [report bugs and request features](#feedback) on GitHub or in the app.
> **Pull requests are reserved for maintainers.** OpenClient is not currently accepting external code contributions.

## Getting Started

To build OpenClient locally, [clone the repository](README.md#usage) and open the project in Xcode 26+.

## Development Setup

### Requirements

- Xcode 26+ (for building and running)
- macOS 26+
- A LiteLLM server for testing (optional — see [LiteLLM docs](https://docs.litellm.ai/))

### Build

Create the gitignored configuration required by both app targets. Empty placeholders are sufficient to build; real
credentials are required to use the in-app Votice feedback screen:

```bash
cat > Secrets.xcconfig <<'EOF'
VOTICE_API_KEY =
VOTICE_API_SECRET =
VOTICE_APP_ID =
REVENUECAT_API_KEY =
EOF
```

Leave `REVENUECAT_API_KEY` empty for normal development. To test the Tip Jar, supply your own RevenueCat
Apple public SDK key (`appl_...`). Both app targets embed this value in `Info.plist`; never use a secret or developer key.

```bash
open openclient-llm.xcodeproj
# Or build from terminal:
xcodebuild build -project openclient-llm.xcodeproj -scheme openclient-llm \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max'
```

When using OpenCode with **XcodeBuildMCP**, the project skills under `.opencode/skills/` guide builds, launches, tests,
SwiftLint fixes, test coverage, and opt-in LiteLLM integration checks.

## Feedback

1. [Search open and closed issues](https://github.com/artcc/openclient-llm/issues?q=is%3Aissue) for your bug or idea.
   If you find a match, add any new details there.
2. Otherwise, [open a new issue](https://github.com/artcc/openclient-llm/issues/new/choose) and choose **Bug report**
   or **Feature request**.
3. Write the title and description in English and fill in the required fields.

Maintainers review reports and decide which proposals to accept and how to prioritize them.
You can also send feedback through Votice in the app under **Settings → Suggest Features** when available.

GitHub issues are public, and other users may see your Votice posts. Remove credentials, private URLs, chat content,
and personal data from your posts, screenshots, and logs before sharing them.

### Reporting Bugs

- Include the app version and build, platform and OS version, steps to reproduce, and expected vs. actual behavior
- Include the device, backend version, model, screenshots, or logs when relevant

### Suggesting Features

- Describe the use case and why it would be useful

## Maintainer Workflow

The project follows Git Flow. Create feature and bug-fix branches from `develop`, use the corresponding `feature/` or
`bugfix/` prefix, and open Pull Requests targeting `develop`. Release and hotfix branches are managed according to the
standard Git Flow lifecycle.

### Issues

- Write GitHub issue titles and descriptions in English
- Add the most appropriate label whenever possible when creating an issue
- If a branch has already been created for the work, link it to the issue in GitHub's Development section

### Code Style

- **Swift 6+** with strict concurrency
- **SwiftUI** for all UI code
- Use `@Observable` macro (not `ObservableObject`)
- Prefer `async/await` over Combine
- The iOS and macOS app targets default to `MainActor`; test and extension targets do not
- Follow [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)
- One public type per file, file named after the type
- Use `// MARK: -` for logical sections
- Provide preview coverage for primary screens and reusable visual components, either in the same file or a dedicated
  `Type+Previews.swift` file
- SwiftLint warning/error limits are 120/150 lines for line length, 50/80 for function bodies, 300/400 for type
  bodies, and 500/650 for files; force unwraps and force casts are errors

### Commit Messages

Use clear, imperative-style commit messages:

```
Add chat streaming support
Fix model list not refreshing on reconnect
Update settings view for macOS layout
```

### Pull Request Guidelines

- Complete the Pull Request template in English and add relevant existing labels whenever possible
- Keep PRs focused — one feature or fix per PR
- Provide a clear description of what changed and why
- Reference related issues (e.g., `Closes #12`)
- Ensure the project builds without warnings
- Run the smallest relevant unit-test set. The repository currently has no real-server integration-test suite
- Do not commit `Secrets.xcconfig`

## Code of Conduct

Be respectful and constructive. Please read and follow our [Code of Conduct](CODE_OF_CONDUCT.md).

## License and Contributor Agreement

OpenClient is not currently accepting external code contributions. The [Contributor License Agreement](CONTRIBUTOR_LICENSE_AGREEMENT.md)
describes the rights contributors retain and those they grant to the repository owner. Accepted contributions are
published under the [project's license](LICENSE).
