# Security Policy

## Supported versions

| Version | Supported |
| --- | --- |
| 2.x | Yes |
| 1.x | No |

## Reporting a vulnerability

Please do **not** open a public issue for a security problem.

Use GitHub's private vulnerability reporting:

https://github.com/ardakaano/mandalina-zili/security/advisories/new

Include the app version, macOS version, reproduction steps, and the impact.
You will get an acknowledgement as soon as possible.

## Security model

Mandalina Zili is a local-only companion app:

- The bridge listens only on `127.0.0.1:8779`.
- It validates the `Host` header and rejects browser requests with an `Origin`.
- Request bodies are limited to 512 KB; requests time out after 3 seconds.
- It has no database, no API keys, and makes no outbound network calls.
- Prompts, source code, file contents, and credentials are never sent to the
  bridge. Only a session ID, project name, session title, agent name, state,
  and project path are used locally.
- OpenCode integration is a local plugin; Claude Code integration is a set of
  HTTP hooks in `~/.claude/settings.json`.

The app is ad-hoc signed and not notarized. Builds downloaded from GitHub may
require the standard macOS Gatekeeper confirmation. Verify the source and the
checksums published with a release before running a binary.
