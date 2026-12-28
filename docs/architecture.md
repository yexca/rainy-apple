# Architecture

Rainy for Apple platforms is a native client of a self-hosted
[Rainy](https://github.com/yexca/rainy) server, for iOS, iPadOS, and macOS 26
and later.

## Modules

`Packages/RainyKit` is a Swift package with everything except views and texts.
Those are in the app target, see [The App](app.md).

| Module | Holds | Builds on |
| --- | --- | --- |
| `RainyModel` | Value types with the server's JSON names; typed ids | Foundation |
| `RainyAPI` | Requests, sign-in, stored credentials, server events | `RainyModel` |
| `RainyPlayer` | Queue and [playback rules](playback.md), and the interfaces it needs from the outside (`Ports`) | `RainyModel` |
| `RainyAudio` | The [audio engine](audio-engine.md), audio session, and lock screen | `RainyModel`, the interfaces of `RainyPlayer` |
| `RainyStore` | What the device keeps for an account: [the database and its files](offline.md) | `RainyModel`, GRDB |
| `RainyKit` | Puts one signed-in account together from the modules above | all of them |
| `RainyScreens` | What screens know and decide: signing in, loading, long lists, places and pages, lyrics | all of them except `RainyAudio` and `RainyStore` |

- `RainyPlayer` imports neither AVFoundation nor a network API, and
  `RainyAPI`, `RainyAudio`, and `RainyStore` do not know each other. `RainyKit`
  is the only place where they meet.
- `RainyScreens` does not import SwiftUI, so it is tested without a screen.
- [GRDB](https://github.com/groue/GRDB.swift), a Swift library for SQLite, is
  the only third-party package, and only `RainyStore` uses it.

## The Player

`RainyPlayer` separates deciding from doing:

```text
listener, engine, timers, server answers
        │ event
        ▼
  player state  ──── effects ────▶  PlayerStore  ────▶  engine, server, timers
  (a value, no I/O)                 (main actor)
```

The state takes an event and the time it happened, changes itself, and
returns what is to be done. `PlayerStore` does it and feeds the answers back
as events. Every rule can therefore be tested without sound, a server, or
waiting.

Each load has a ticket, and signals carry the ticket of the load they are
about, so an answer that arrives after the player moved on is recognized.

The position is not published while it moves. The state holds where playback
was at one moment and whether it runs; screens compute the rest, so nothing
updates many times a second.

## One Account

`AccountSession` holds what belongs to a signed-in account: the API client, the
player with its engine and the lock screen, the stream of server events, the
changes that wait for the server, the downloads, and a watch on the network. The
player hears about every state of the network. When there is one, what waits is
sent and downloads go on; after a time without one, the stream of events begins
anew and the library counts as changed. Whoever gets an answer of the server
after a time without one tells the others (`Connection`).

When the library may have changed, `libraryVersion` goes up, screens load again,
and the downloads [catch up](offline.md#keeping-up). When the server took a
position in an episode or a play, `progress` changes, but not in the background,
where nobody sees it. Screens send their requests through the session: the
server's events only tell within half a minute that it is over, a refused
request tells at once. The session also keeps the answers that [pages show
without the server](offline.md#pages-without-the-server), and finds covers for
the pages and the lock screen.

There is one lock screen and one audio session, so the app has one
`AccountSession` at a time and ends it before it makes the next:

- `signOut()` saves, ends the session on the server, and removes the
  credential and everything the device keeps for the account, also what the
  server could not be told in 10 seconds. It works without a connection; the
  server's session then stays until it expires.
- `close()` saves and keeps everything. It comes before a change to another
  account, and before signing in again when `isSignedOut` says that the server
  ended the session. A sign-in with the same credential id finds the queue
  where it was, and downloads go on where they stopped. It also closes the
  database, which only one session can have open.

A credential id stands for one user. When the server has another user at the
next sign-in, the new account gets an id of its own, and the old one is [signed
out](app.md#signing-in).

What the device keeps for an account lies under its credential id: the queue,
recent searches, and the [database](offline.md) in Application Support, covers
in Caches, and the credential in the Keychain.

Plays, stars, and positions in episodes wait on the device until the server
takes them, also when the app ends in between
([changes for the server](offline.md#changes-for-the-server)). Downloaded music
plays from the device ([downloads](offline.md#downloads)).

### What the App Brings

| The app | Because |
| --- | --- |
| Calls `enterForeground()` whenever `scenePhase` becomes `active`, also after the start, and `enterBackground()` when it becomes `background`, with background time until that returns | Events only arrive in front, and the system stops an app that plays nothing |
| Stores `player.settings` when they change and passes them to the next session | They belong to the device, not to an account |
| Stores whether downloads may use a cellular network, passes it to each session, and sets `downloads.usesCellular` when it changes | Likewise |
| Calls `player.noteActivity()` when the listener does something | The timer "when you're away" measures the time since |
| Creates no `AVPlayer` before its first session | See [Signals](audio-engine.md#signals) |
| Has the background mode `audio` on iOS | Playback would stop with the app |
| Passes `AppModel` a `ContinuedTask` on iOS, and lists its name in `BGTaskSchedulerPermittedIdentifiers` | [Downloads go on](app.md#downloads-in-the-background) when the listener leaves the app. The package does not know the system's tasks, so that it is tested without them |
| Registers that name once, before its first request | The system ends an app that does it twice |
| Tells a Mac that it works while `Account.isDownloading` | The system slows down an app without a window and without sound |
| Has a Keychain access group on macOS | The Keychain that works as on iOS is only open to signed apps with one |
| Explains its use of the local network (`NSLocalNetworkUsageDescription`) | The system asks the user before the first connection to a server at home |
| Explains why it adds to the photo library (`NSPhotoLibraryAddUsageDescription`) | The share sheet offers to save a [picture](app.md#pictures-to-share), and the system ends an app that does not say why |
| Lists in `NSExceptionDomains` where plain HTTP is allowed, and never sets `NSAllowsArbitraryLoads` | See below |
| Sets `NSAllowsArbitraryLoadsForMedia` | Many radio stations have no HTTPS. It opens AVFoundation only, and App Store review asks for the reason |

Servers at home rarely have a certificate. On its own, the system lets plain
HTTP through to private addresses, `.local` names, and names without a dot. It
stops everything else before it is sent, and `NSAllowsLocalNetworking` does
not change that. `NSExceptionDomains` therefore needs `100.64.0.0/10`
(Tailscale) and the domains that home networks use, such as `lan`, `home.arpa`,
and `ts.net` with their subdomains. A request that was stopped fails with
`unreachable(.appTransportSecurityRequiresSecureConnection)`, which tells the
screen to ask for an `https` address.

## Concurrency

- The package uses the Swift 6 language mode.
- `PlayerStore`, the audio engine, and everything a screen observes live on
  the main actor. The API client is a value and runs anywhere.
- In the app target, everything is on the main actor unless it says otherwise.
- Work that can be abandoned is a task that is canceled: a request for a song
  that was skipped, a timer, a lookup, a download.
- A download is written to disk on the queue of its URL session, as it comes.
  The main actor hears a few times a second how far it is.

## Decisions

- **The native API, not Subsonic.** It has error codes, change events, stable
  paging of random lists, program episodes, songs inside a file, and measured
  loudness, and it is what the web player uses.
- **Tolerant models.** The app and the server are updated separately. A field
  the server does not send gets a default, an unknown code is kept, and only
  an entity's id is required.
- **The system's player, not a decoder of its own.** `AVQueuePlayer` brings
  buffering, AirPlay, and background playback. What it cannot decode is
  transcoded by the server.
- **Names follow the JSON.** `albumId` stays `albumId`, so a field can be
  searched for across both repositories.
- **SQLite with GRDB for what must not get lost.** A change that waits for the
  server is written in one piece or not at all, and is found by what it is
  about. GRDB brings upgrades of the schema and a safe use from many tasks, has
  no dependency of its own, and uses the system's SQLite.
- **Managing the library stays in the web app.** So do accounts, server
  settings, and first-run setup.
