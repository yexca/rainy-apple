# Rainy for Apple Platforms

A native client for [Rainy](https://github.com/yexca/rainy), the self-hosted
music server, for iPhone, iPad, and Mac.

- Albums, artists, songs, and favorites, sorted and filtered by the server, also
  by year and decade
- Playlists to create, rearrange, share, and delete
- A mix for every day and every week, and songs picked for the listener
- Songs like the one that plays, for as long as they last
- Programs that go on where the listener stopped, faster or slower, and radio
  stations
- The songs inside a file with a cue sheet, each to play on its own
- What was played: a report for any month, year, or the last days, and every play
- Search in the library and in the names of playlists
- A queue that continues where another device left off, shuffle, repeat, and a
  sleep timer
- Lyrics that follow the song, also in two languages
- Pictures of a song or of some lines of its lyrics, to share
- What the sound is made of, and a quality for each kind of network
- Albums, programs, playlists, favorites, and songs to download, as the original
  files. They play without a connection
- Pages that show what they had last time while the server is away, and plays,
  favorites, and positions that are sent once it is back
- Playback in the background, on the lock screen, and over AirPlay
- English, Simplified Chinese, and Japanese

The library, accounts, and the server are managed in Rainy's web app.

## Requirements

- Xcode 27
- iOS, iPadOS, or macOS 26 or later
- A Rainy server, v0.4.4 or later

## Build and Run

1. Open `Rainy.xcodeproj`.
2. For a device or the Mac, create `Config/Local.xcconfig` with your team. Git
   ignores this file. The simulator does not need it.

   ```text
   DEVELOPMENT_TEAM = ABCDE12345
   ```

3. Run the scheme `Rainy`.

`com.yexca.rainy` belongs to the maintainer's team. With another team, also set
`PRODUCT_BUNDLE_IDENTIFIER` in that file.

## Test

```bash
cd Packages/RainyKit
swift test
```

[Testing](docs/testing.md) covers the iOS simulator, the app, and a run against
a real server.

## Documentation

- [Architecture](docs/architecture.md)
- [The app](docs/app.md)
- [Playback rules](docs/playback.md)
- [Audio engine](docs/audio-engine.md)
- [Rainy server](docs/server.md)
- [Testing](docs/testing.md)
- [Commits and merges](docs/commits.md)
- [Releases](docs/release.md)

## License

Copyright (C) 2026 yexca. Rainy for Apple Platforms is free software licensed
under the [GNU Affero General Public License v3.0](LICENSE), as Rainy is, and
comes without warranty.
