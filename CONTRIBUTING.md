# Contributing

Thanks for taking a look at Mandalina Zili. Contributions are welcome in
Turkish or English.

## Requirements

- macOS 13 or newer
- Xcode or Apple Command Line Tools (`xcode-select --install`)
- No Python or third-party runtime dependencies

## Build and test

```bash
./scripts/build.sh          # build to build/Mandalina Zili.app
./scripts/install.sh        # build and install to /Applications
```

Useful checks:

```bash
codesign --verify --deep --strict "build/Mandalina Zili.app"
"build/Mandalina Zili.app/Contents/MacOS/Mandalina" --status
"build/Mandalina Zili.app/Contents/MacOS/Mandalina" --notification-status
curl -s -H "Host: 127.0.0.1:8779" http://127.0.0.1:8779/state
```

To exercise terminal focus without clicking the UI:

```bash
"build/Mandalina Zili.app/Contents/MacOS/Mandalina" --locate-test "/path/to/project"
"build/Mandalina Zili.app/Contents/MacOS/Mandalina" --focus-test "/path/to/project"
```

## Pull request checklist

- [ ] The app builds with `./scripts/build.sh`.
- [ ] The code signature verifies.
- [ ] I tested the affected menu, notification, or settings flow on macOS 13+.
- [ ] I did not commit `build/`, `original/`, DMG/ZIP files, credentials, or
      personal machine paths.
- [ ] User-facing text is in Turkish unless the change is intentionally
      bilingual.
- [ ] The change respects local-only behavior: no outbound network calls and no
      prompt/code content sent to the bridge.

## Style

- Swift 5 language mode, AppKit + SwiftUI, no external packages.
- Keep the bridge dependency-free and on `127.0.0.1`.
- Prefer small, focused files in `Sources/`.
- Shell scripts use `#!/bin/bash` and `set -euo pipefail`.

## Issues

For bugs, include:

- macOS version
- App version (`--status` or the Settings window)
- OpenCode / Claude Code version
- Notification permission state
- Reproduction steps and expected/actual behavior

Redact credentials, tokens, prompts, and project contents from logs.
