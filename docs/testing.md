# Testing

What the app decides is in the package and tested there. The app target has
views and texts only, and no tests.

## The Repository

From the root of the repository, on any system with Python 3.9 or later:

```bash
python3 Tools/check.py
```

It reads every file that is committed or could be, so a new file counts before
it is staged. Names after the command run only these checks:

| Check | Finds |
| --- | --- |
| `boundaries` | An import that a module may not have, Combine, requests outside `RainyAPI`, text for people in the package, `@unchecked Sendable` and `nonisolated(unsafe)` without a reason, third-party packages other than GRDB, build settings outside `Config`, plain HTTP to everywhere |
| `texts` | A text in the code that is not in the string catalog, one in the catalog that the code does not use, a missing translation, and placeholders that differ |
| `links` | A link between pages to a file or a heading that is not there |
| `sensitive` | Tokens, passwords, a developer's team, home folders, mail addresses, and servers other than the reserved example names |

- Each module's imports and the third-party packages are listed in
  `Tools/checks/boundaries.py`, and the hosts that may be named in
  `Tools/checks/sensitive.py`, with the reason.
- `texts` takes a string for a text when it starts with a capital letter or has
  several words. A single word in lower case is not noticed.
- `sensitive` knows common shapes of secrets, not every secret. It does not read
  pictures or earlier commits.

The tools have tests of their own:

```bash
python3 -m unittest discover Tools
```

## The Package on the Mac

From `Packages/RainyKit`:

```bash
swift test
```

These tests need no server and no network:

- `Tests/LoopbackServer` is a small HTTP server on the loopback interface. It
  answers as the test tells it to, also slowly, partly, or not at all.
- `Tests/KitSupport` has what the tests of `RainyKit` and `RainyScreens` share:
  a small Rainy server with one account, an engine that makes no sound,
  credentials in memory, and a clock that only moves when the test says so
  (`ManualTime`). The server's songs are short files that it generates. It sends
  them with ranges and `If-Range` as Rainy does, and breaks off where a test
  wants it to.
- `RainyModelTests/Fixtures` holds answers recorded from Rainy v0.4.4 with a
  synthetic library.
- Limits of tests are in real time, so only a few tests with a session, a
  database, or a player run at once: one for each processor, and at most 8
  (`Crowd`). The traits `.ownDirectory` and `.uncrowded` see to that. A new suite
  of that kind needs one of them, or it can fail on a slow machine such as the
  runner of the CI.
- The runner can stand still for longer than such a limit. A test that waits uses
  `Patience`, which counts the time between two looks only up to 0.1 seconds.
- The sound goes on while a report waits for a busy main actor. A test of
  `RainyAudio` says from where the sound goes on (`expect(_:from:)`), and any
  position counts that it can have reached since. What only a quick report can
  show is measured up to three times.
- With `ManualTime`, a request that fails late waits for a time that nobody lets
  pass. Before a test brings its server back, it waits until everything that was
  on its way has failed (`hasGivenUp`, or `flush()` of the outbox).
- A suite with `.ownDirectory` gives each test a directory (`TestDirectory`) and
  removes it afterwards. An archive that writes late cannot bring it back, and
  neither can a database that opens late.
- `RainyStoreTests` has the database as its first version wrote it. It opens in
  every later version, so the text of that test stays as it is.
- Audio is generated while the tests run and is played muted. Nothing is
  published to the system's Now Playing.
- The Keychain is replaced by a stand-in: a test process has no access to the
  real one without a prompt.

## The Package on an iOS Simulator

From `Packages/RainyKit`:

```bash
xcodebuild test -scheme RainyKit \
  -destination "$(python3 ../../Tools/simulator.py)"
```

`simulator.py` names an iPhone on the newest iOS that is installed.

The platforms differ where it matters for `RainyAudio`: iOS has an audio
session and does not decode Ogg Vorbis.

## The App

From the root of the repository, for iOS and for the Mac:

```bash
xcodebuild build -project Rainy.xcodeproj -scheme Rainy \
  -destination 'generic/platform=iOS Simulator'
```

```bash
xcodebuild build -project Rainy.xcodeproj -scheme Rainy \
  -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO
```

Views differ between the two in many places, so a change has to build for both.
A Mac app that is not signed cannot use the Keychain. To run it, build it in
Xcode with a [team](app.md#project-settings).

Look at a changed screen on an iPhone, an iPad, and a Mac, in the light and the
dark appearance, with a large text size, and in a narrow window.

## Against a Real Server

Suites whose name starts with `Live` are skipped unless these variables name a
server and an account:

| Variable | Value |
| --- | --- |
| `RAINY_TEST_URL` | The server's address, such as `https://rainy.example.com` |
| `RAINY_TEST_USERNAME` | An account without two-factor sign-in |
| `RAINY_TEST_PASSWORD` | Its password |

```bash
swift test --filter Live
```

Use a server and an account that can be thrown away. The tests play songs,
muted, record plays, and change the account's queue, stars, playlists, and
bookmarks. The library needs at least two songs.

`xcodebuild` passes a variable on to the simulator when its name starts with
`TEST_RUNNER_`, as in `TEST_RUNNER_RAINY_TEST_URL`.

## Continuous Integration

The workflow `CI` runs for every pull request, for every push to `main`, and by
hand from the Actions page. Its jobs run side by side:

| Job | Runs |
| --- | --- |
| Repository | The checks, the tests of the tools, and `actionlint` for the workflows |
| Package on the Mac | `swift test`, with warnings as errors |
| Package on iOS | The same tests on a simulator |
| App for iOS Simulator, App for macOS | A build without a signature |

- It uses Xcode 27.0. `DEVELOPER_DIR` in `ci.yml` and `release.yml` names it.
- The `Live` suites are skipped, because it knows no server.
- Actions are pinned to a commit. Dependabot proposes newer ones every week.

A [release](release.md) needs a run that passed for its commit.

## By Hand

No test covers the lock screen, calls, unplugged headphones, AirPlay, and
playback and [downloads in the background](app.md#downloads-in-the-background),
which need a device: a simulator gives no task for downloads. Nor does one cover
the Keychain of the signed Mac app, VoiceOver, and the shortcuts of the menu bar.
