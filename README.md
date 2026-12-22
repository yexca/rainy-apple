# Rainy for Apple Platforms

A native client for [Rainy](https://github.com/yexca/rainy), the self-hosted
music server, for iPhone, iPad, and Mac.

The repository holds the foundation of the app: models, API client, sign-in,
player, and audio engine. It has no screens.

## Requirements

- Xcode 27
- iOS, iPadOS, or macOS 26 or later
- A Rainy server, v0.4.4 or later

## Build and Test

```bash
cd Packages/RainyKit
swift test
```

[Testing](docs/testing.md) covers the iOS simulator and a run against a real
server.

## Documentation

- [Architecture](docs/architecture.md)
- [Playback rules](docs/playback.md)
- [Audio engine](docs/audio-engine.md)
- [Rainy server](docs/server.md)

## License

Copyright (C) 2026 yexca. Rainy for Apple Platforms is free software licensed
under the [GNU Affero General Public License v3.0](LICENSE), as Rainy is, and
comes without warranty.
