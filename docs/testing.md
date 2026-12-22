# Testing

All commands run from `Packages/RainyKit`.

## On the Mac

```bash
swift test
```

These tests need no server and no network:

- `Tests/LoopbackServer` is a small HTTP server on the loopback interface. It
  answers as the test tells it to, also slowly, partly, or not at all.
- `RainyModelTests/Fixtures` holds answers recorded from Rainy v0.4.4 with a
  synthetic library.
- Audio is generated while the tests run and is played muted. Nothing is
  published to the system's Now Playing.
- The Keychain is replaced by a stand-in: a test process has no access to the
  real one without a prompt.

## On an iOS Simulator

```bash
xcodebuild test -scheme RainyKit \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

The platforms differ where it matters for `RainyAudio`: iOS has an audio
session and does not decode Ogg Vorbis.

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

## By Hand

No test covers the lock screen, calls, unplugged headphones, AirPlay, and
playback in the background. They need a device.
