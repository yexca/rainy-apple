# Agent Guide

A native Rainy client for iPhone, iPad, and Mac. `App/` holds the views and
the texts. `Packages/RainyKit` holds the models, API client, player, audio
engine, and the state behind the screens as a Swift package.

## Where To Read Next

If `AGENTS.local.md` exists, read it first. It has notes about this machine and
is not in the repository.

Before changing files under a path, open the page for the change, and only that
one. Modules are in `Packages/RainyKit/Sources`.

| Path | Change | Page |
| --- | --- | --- |
| `App/`, `Config/`, `RainyScreens` | Screens, navigation, texts, shortcuts, build settings | [The app](docs/app.md) |
| `RainyPlayer` | Queue, loading, failures, scrobbles, timers | [Playback rules](docs/playback.md) |
| `RainyAudio` | AVFoundation, lock screen, audio session | [Audio engine](docs/audio-engine.md) |
| `RainyAPI`, `RainyModel` | Requests, sign-in, events | [Rainy server](docs/server.md) |
| `RainyStore` | The database, downloaded files, changes for the server | [Offline](docs/offline.md) |
| `RainyKit`, `Package.swift`, `Info.plist` | Modules, concurrency, sessions | [Architecture](docs/architecture.md) |
| `Packages/RainyKit/Tests`, `Tools/`, `.github/` | Tests, checks, CI | [Testing](docs/testing.md) |
| `docs/history/` | The version, a release and its note | [Releases](docs/release.md) |

## Invariants

- The server is the source of truth. The app asks it for what it may do and
  never assumes a role or a feature.
- Session tokens live in the Keychain. They, passwords, and full server URLs
  never appear in logs, errors, or test output.
- The app contacts the user's server and, for radio, the station the user
  plays. Nothing else: no analytics, no crash reports, no other service.
- `RainyPlayer` imports no AVFoundation and no networking. How playback behaves
  is decided there and nowhere else.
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
| Any | `python3 Tools/check.py` |
| `Tools` | `python3 -m unittest discover Tools` |
| `Packages/RainyKit` | `swift test` in that folder |
| `RainyAudio`, or anything platform-specific | also the tests on an iOS simulator |
| `App`, `Config`, or what the app uses of the package | builds of the app for iOS and for the Mac, without a warning |

- Tests use Swift Testing. They protect a rule, a contract, or a regression;
  time is passed in, not waited for, wherever the code allows it.
- Tests use synthetic data and loopback only. They never touch the user's
  Keychain or a station. Only the `Live` suites talk to a real server: run them
  when the user names a server and an account
  [made for tests](docs/testing.md#against-a-real-server), and never otherwise.
- `Tools` runs anywhere; everything else needs a Mac with Xcode. Without one,
  name each check that was not run in the handoff. Do not claim a result that
  was not run.
- Fix what a check finds at its source. Loosening a check, or adding to one of
  its lists, is a decision of the maintainer.

## Commits and Handoff

- Commit, merge, push, or publish only when the user asks.
- A commit subject is `<type>(<scope>): <description>`, as in
  `feat(player): add sleep timer` ([format](docs/commits.md#commit-format)).
- Commits are signed. If the signer is locked or missing, stop and ask; never
  turn signing off.
- Squash a branch into `main`, unless every commit is a step worth keeping on
  its own. Say which and why before merging
  ([merging](docs/commits.md#merging-into-main)).
- Never commit credentials, tokens, personal media, or build output.
- When behavior changes, update its page in `docs/` in the same change. Pages
  describe the current state in present tense: no plans, and history only in the
  release notes of `docs/history/`.
