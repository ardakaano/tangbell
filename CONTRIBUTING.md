# Contributing

Thanks for taking a look at Tangbell. Contributions are welcome in
Turkish or English.

## Requirements

- macOS 13 or newer
- Xcode or Apple Command Line Tools (`xcode-select --install`)
- No Python or third-party runtime dependencies

## Build and test

```bash
./scripts/build.sh          # build to build/Tangbell.app
./scripts/install.sh        # build and install to /Applications
```

Useful checks:

```bash
codesign --verify --deep --strict "build/Tangbell.app"
"build/Tangbell.app/Contents/MacOS/Tangbell" --status
"build/Tangbell.app/Contents/MacOS/Tangbell" --notification-status
curl -s -H "Host: 127.0.0.1:8779" http://127.0.0.1:8779/state
```

To exercise terminal focus without clicking the UI:

```bash
"build/Tangbell.app/Contents/MacOS/Tangbell" --locate-test "/path/to/project"
"build/Tangbell.app/Contents/MacOS/Tangbell" --focus-test "/path/to/project"
```

## Pull request checklist

- [ ] The app builds with `./scripts/build.sh`.
- [ ] The code signature verifies.
- [ ] I tested the affected menu, notification, or settings flow on macOS 13+.
- [ ] I did not commit `build/`, `original/`, DMG/ZIP files, credentials, or
      personal machine paths.
- [ ] User-facing text goes through `L("English string")` and has a Turkish
      entry in `Resources/tr.lproj/Localizable.strings`.
- [ ] The change respects local-only behavior: no outbound network calls and no
      prompt/code content sent to the bridge.

## Localization

Code carries English text; other languages live in `Resources/<lang>.lproj`.

```swift
Text(L("Local bridge is running"))                     // plain string
parts.append(String(format: L("%d running"), count))   // format string, %d / %@
```

- English needs no entry: the key is its own value.
- Add a language by adding `Resources/<lang>.lproj/Localizable.strings` (and
  `InfoPlist.strings` for permission prompts) and listing the code in
  `CFBundleLocalizations` in `Resources/Info.plist`.
- Never hardcode a second language at the call site.
- `plutil -lint` must pass on every `.strings` and plist file.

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
