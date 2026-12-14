<p align="center">
  <img src="Resources/tangbell-logo.png" width="120" alt="Tangbell logo">
</p>

<h1 align="center">Tangbell</h1>

<p align="center">
  <a href="https://github.com/ardakaano/tangbell/actions/workflows/build.yml"><img src="https://github.com/ardakaano/tangbell/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-yellow.svg" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Swift-5-orange" alt="Swift 5">
</p>

<p align="center"><a href="README.tr.md">Türkçe</a></p>

Tangbell is a native macOS menu bar companion for
[OpenCode](https://opencode.ai) and Claude Code. It shows running, waiting,
completed, and failed agent sessions, rings a small bell in the menu bar, sends
local notifications, and takes you back to the terminal tab that owns a session.

It is local-only: the bridge binds to `127.0.0.1:8779`, rejects browser origins,
and never sends prompts, source code, or credentials anywhere.

## What it does

- Bell icon and active session count in the menu bar.
- Four states: **Running / Waiting for approval / Reply ready / Error**.
- Shows the session's own title (`session.title`) in the menu and in
  notifications. Falls back to the project folder name when the title is empty.
- Sends a macOS notification when a reply is ready, approval is needed, or a run
  fails. The notification body also carries the project folder and the agent, so
  parallel sessions stay distinguishable.
- Clicking a notification or a menu row focuses the terminal that owns the
  session: exact tab in Terminal.app and iTerm2, window activation for
  Toros/Ghostty and similar apps.
- `⌥`-click a row to reveal the project folder in Finder.
- Bell animation: slow sway while working, a firmer ring while waiting for
  approval, a short celebratory swing when a session finishes, and a shake on
  error. Stops automatically when Reduce Motion is on.
- SwiftUI settings window: bridge status and restart, notification sound, menu
  bar animation, launch at login, integration install/remove, and a test
  notification.

> "Reply ready" only means the agent finished its turn. It does not mean tests
> passed or the work was verified.

## Install

### Prebuilt app

Download the `.dmg` from
[Releases](https://github.com/ardakaano/tangbell/releases), open it, and drag
**Tangbell.app** into Applications.

The app is ad-hoc signed and not notarized, so Gatekeeper may warn on first
launch:

- Right-click the app in Finder and choose **Open**, or
- In Terminal: `xattr -dr com.apple.quarantine "/Applications/Tangbell.app"`

Only run a build whose source and published `SHA256SUMS` you have verified.

### From source

Requirements: macOS 13+, Xcode or Apple Command Line Tools. No Python needed.

```bash
git clone https://github.com/ardakaano/tangbell.git
cd tangbell
./scripts/install.sh
```

Build only:

```bash
./scripts/build.sh
# output: build/Tangbell.app
```

## Notification permission

macOS asks for notification permission on first launch. If it was denied:

1. Click the bell in the menu bar.
2. Click **Notification permission is off - open Settings…**.
3. System Settings → Notifications → **Tangbell**: allow notifications and sound.
4. Check Focus mode and "Silence notifications".
5. For click-to-focus, allow the macOS prompt "Tangbell wants to control
   Terminal" when it appears. Without it the app still activates the terminal,
   but cannot select the exact tab in Terminal.app.

The menu bar state and animation keep working without notification permission.

## Integrations

### OpenCode V2

The local plugin is installed to:

```
~/.config/opencode/plugins/tangbell/index.js
```

The plugin only reports session state to `127.0.0.1:8779`. It sends no prompts
and no code. OpenCode loads the file automatically; restart it if the session
does not appear.

### Claude Code

Four HTTP hooks are added to `~/.claude/settings.json`: `UserPromptSubmit`,
`PermissionRequest`, `Stop`, `StopFailure`. The file is backed up first
(`settings.json.tangbell-*`) and other settings are preserved.

Both integrations can be installed, updated, or removed from
**Settings… → Integrations**, or from the CLI:

```bash
"/Applications/Tangbell.app/Contents/MacOS/Tangbell" --install-opencode
"/Applications/Tangbell.app/Contents/MacOS/Tangbell" --install-claude
```

## States

| State | Meaning |
|---|---|
| Running | The agent is producing a reply or running a tool. |
| Waiting for approval | A permission request is waiting for you. |
| Reply ready | The turn finished; you can review the answer. |
| Error | The session ended with an error. |

Finished entries drop out of the menu after 30 minutes; running and waiting
entries after 4 hours. The menu shows at most 8 rows.

## Privacy and security

- The bridge listens on `127.0.0.1:8779` only; it is never exposed to the network.
- `Host` is validated and browser requests carrying an `Origin` are rejected.
- Body limit is 512 KB, request timeout is 3 seconds.
- No prompts, code, file contents, or API keys are sent. Only the session id,
  project name, session title, agent name, state, and project path are used.
- No database and no outbound network calls. Data never leaves the Mac.

Details: [SECURITY.md](SECURITY.md).

## Settings

Menu → **Settings…**:

- Local bridge status and restart
- Notification sound
- Menu bar animation (stops automatically with Reduce Motion)
- Launch at login (`SMAppService`)
- Install / update / remove the OpenCode plugin
- Install / remove the Claude Code hooks
- Send a test notification

## Troubleshooting

**The menu says "Bridge could not start: port 8779 is in use".**

```bash
lsof -nP -iTCP:8779 -sTCP:LISTEN
```

Quit the stale instance on that port, or choose **Restart bridge** from the menu.

**An OpenCode session does not appear in the menu.**

`opencode plugin list` must show `tangbell`. If it does not, reinstall the
plugin from Settings and restart OpenCode.

**No Claude Code state arrives.**

Check that all four hooks are present in `~/.claude/settings.json`, then restart
Claude Code. The install backup stays in the same folder as
`settings.json.tangbell-*`.

**No notifications.**

System Settings → Notifications → Tangbell. Turn Focus off. Send a test
notification.

**Clicking does not focus the terminal.**

The app finds the terminal process that owns the session with `ps`/`lsof`. It
cannot find one when the session runs as another user, inside SSH, or after the
terminal process exited; in that case it reveals the folder instead.
Terminal.app and iTerm2 need automation permission: System Settings → Privacy &
Security → Automation → Tangbell → Terminal. Toros/Ghostty and similar apps are
only brought to the front; tab selection depends on the terminal's own support.

**Old Python bridge.**

This version uses no Python. `original/` (when present locally) is a copy of the
old prototype and is not part of this repository because its license is unclear.

## Uninstall

1. Menu → **Quit Tangbell**.
2. Delete `/Applications/Tangbell.app`.
3. Optional: delete `~/.config/opencode/plugins/tangbell/`.
4. Remove the Claude hooks from Settings, or delete the
   `http://127.0.0.1:8779/status` entries from `~/.claude/settings.json`.
5. If you enabled launch at login, remove it in System Settings → General →
   Login Items.

## Development

```
Sources/
  main.swift             App entry point and CLI helpers
  AppDelegate.swift      Menu, notifications, settings, integrations
  BridgeServer.swift     Lightweight HTTP server on 127.0.0.1:8779
  StatusStore.swift      Session states, ordering, notification queue
  StatusAnimator.swift   Menu bar bell animation
  SettingsModel.swift    Preferences and login item
  SettingsView.swift     SwiftUI settings window
  TerminalFocus.swift    Find and focus the session's terminal tab
  Integrations.swift     OpenCode plugin and Claude hook installation
Resources/
  Info.plist
  tangbell-logo.png      Tangbell brand logo (app icon)
  tangbell-plugin.js     OpenCode V2 plugin
scripts/
  build.sh               Build + icon + sign
  install.sh             Build + install into /Applications
  MakeIcon.swift         .icns generation
```

Useful commands:

```bash
"/Applications/Tangbell.app/Contents/MacOS/Tangbell" --status
"/Applications/Tangbell.app/Contents/MacOS/Tangbell" --notification-status
"/Applications/Tangbell.app/Contents/MacOS/Tangbell" --install-opencode
"/Applications/Tangbell.app/Contents/MacOS/Tangbell" --install-claude
"/Applications/Tangbell.app/Contents/MacOS/Tangbell" --locate-test "/path/to/project"
"/Applications/Tangbell.app/Contents/MacOS/Tangbell" --focus-test "/path/to/project"
curl -s -H "Host: 127.0.0.1:8779" http://127.0.0.1:8779/state
```

CI builds the app on macOS and verifies the signature on every push and pull
request. Details: [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Source code is [MIT](LICENSE) licensed. © 2026 Arda Kaan Özcan.

The Tangbell name and logo are brand assets; the MIT license grants no trademark
rights. Details: [NOTICE](NOTICE).

This is an independent community tool and is not affiliated with OpenCode or
Anthropic.

Contributions: [CONTRIBUTING.md](CONTRIBUTING.md). Security reports:
[SECURITY.md](SECURITY.md).
