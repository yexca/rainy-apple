# Agent Guide

A native Rainy client for iPhone, iPad, and Mac. `Packages/RainyKit` holds
the models, API client, player, and audio engine as a Swift package.

## Where To Read Next

| Change | Page |
| --- | --- |
| Modules, dependencies, concurrency | [Architecture](docs/architecture.md) |
| Queue, loading, failures, scrobbles, timers | [Playback rules](docs/playback.md) |
| AVFoundation, lock screen, audio session | [Audio engine](docs/audio-engine.md) |
| Requests, sign-in, events | [Rainy server](docs/server.md) |

## Invariants

- The server is the source of truth. The app asks it for what it may do and
  never assumes a role or a feature.
- Session tokens live in the Keychain. They, passwords, and full server URLs
  never appear in logs, errors, or test output.
- The app contacts the user's server and, for radio, the station the user
  plays. Nothing else: no analytics, no crash reports, no other service.
- `RainyPlayer` imports no AVFoundation and no networking. Behavior is decided
  there and nowhere else.
- Models stay tolerant: a missing field gets a default and an unknown code is
  kept. Requests and shapes follow the server's contract.
- Text for people is not in the package. It returns codes and values; screens
  word them. English is the base language.

## Code

- Swift 6 language mode, no warnings, and no `@unchecked Sendable` or
  `nonisolated(unsafe)` without a comment that says why it is safe.
- Current API only: Observation, async sequences, typed throws where callers
  tell errors apart. No Combine, no third-party package without a decision of
  the maintainer.
- Comments say what the code cannot: a reason, a unit, a platform quirk. The
  rules themselves live in `docs/`; do not restate them.
- Lines have at most 120 columns.

## Validation

Run from `Packages/RainyKit`:

| Change | Command |
| --- | --- |
| Anything | `swift test` |
| `RainyAudio`, or anything platform-specific | also the tests on an iOS simulator, see [Testing](docs/testing.md) |

- Tests use Swift Testing. They protect a rule, a contract, or a regression;
  time is passed in, not waited for, wherever the code allows it.
- Tests use synthetic data and loopback only. They never touch the user's
  Keychain, a real server, or a station.
- Do not claim a result that was not run.

## Commits and Handoff

- Commit, push, or publish only when the user asks. Use
  `<type>(scope): <description>`, as in `feat(player): add sleep timer`.
- Never commit credentials, tokens, personal media, or build output.
- When behavior changes, update its page in `docs/` in the same change. Pages
  describe the current state in present tense: no history, no plans.
