# Agent Guide

A native Rainy client for iPhone, iPad, and Mac. `App/` holds the views and
the texts. `Packages/RainyKit` holds the models, API client, player, audio
engine, and the state behind the screens as a Swift package.

## Where To Read Next

| Change | Page |
| --- | --- |
| Modules, dependencies, concurrency | [Architecture](docs/architecture.md) |
| Screens, navigation, texts, shortcuts, build settings | [The app](docs/app.md) |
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
- Views only show and ask. What a screen knows and decides is in
  `RainyScreens`, which does not import SwiftUI.
- Text for people is not in the package. It returns codes and values; the app
  words them. English is the base language, and every text has its Simplified
  Chinese and Japanese translation.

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

The commands are in [Testing](docs/testing.md).

| Change | Check |
| --- | --- |
| `Packages/RainyKit` | `swift test` in that folder |
| `RainyAudio`, or anything platform-specific | also the tests on an iOS simulator |
| `App`, `Config`, or what the app uses of the package | builds of the app for iOS and for the Mac, without a warning |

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
