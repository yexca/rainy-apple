# Offline

What the app keeps on the device for an account beyond the
[queue](playback.md#queue-on-the-device), and the rules for it. `RainyStore`
has the database and the files. It knows neither the network nor the screens.

## The Directory

Everything lies in the account's directory in Application Support, under its
credential id:

```text
queue.json, place.json, searches.json   the queue and the recent searches
signed-out                              only there while the account signs out
store.sqlite                            the database
downloads/<uuid>.<extension>            originals that are complete
downloads/<uuid>.part                   originals on their way
covers/<uuid>                           covers of what is downloaded
```

- File names are made on the device. The server's ids are any text and never
  become part of a path.
- The directory stays out of backups. Its credential belongs to this device
  alone, and an old backup would bring back plays that were sent long ago.
- Files can be read and written while the device is locked, once it was
  unlocked after its start.
- Signing out puts `signed-out` into the directory as soon as the credential is
  gone. At the end it renames the directory to `<id>-<uuid>.removed` and deletes
  it. When the app ends in between, it deletes what has the file or the name at
  its next start.

## The Database

| Table | Holds |
| --- | --- |
| `change` | What the server has to be told: the kind, the item, the value, when it happened, and when it was sent last |
| `download` | A song's original: its state, file, sizes, and `ETag`, the file it replaces, the song's details, and why it failed |
| `collection` | An album, a playlist, the favorites, or a song that the listener wants on the device, with its details, when it was looked at last, and whether it is stopped or gone |
| `member` | Which songs a collection has, in their order |
| `position` | Where the listener was last in a downloaded episode |
| `snapshot` | An answer of the server as it came, by the path and the parameters of the request |
| `cover` | The file of a cover |

- It holds no token and no address of the server.
- A song is there once, whatever number of collections have it.
- A file and its row change in an order that a crash cannot confuse. A download
  is written to disk, renamed, and then marked as complete; it is removed from
  the database first and from the disk after that. At the start, a complete
  download without its file waits again, and a file without a row is deleted.
- Of the answers that are not pinned, 500 or 50 MB stay, whichever is less.
  Those that nobody looked at for the longest time go first.
- `AccountStore.file(of:)` tells at once where a downloaded original is, from
  memory.

Pinned answers are what goes with downloads, the pages of what is downloaded,
and what the server said last about the account's permission. The others are the
[pages that were open](#pages-without-the-server).

### Versions

The schema is a list of steps in `SchemaStep.all`. An older database gets the
steps it does not have. A step that was released never changes; a new version
of the schema is a new step.

### When It Cannot Be Opened

| The database | What the app does |
| --- | --- |
| Is damaged | Renames it to `store.broken.sqlite`, in the place of an earlier one, and makes a new one |
| Is from a newer version of the app | Leaves it alone |
| Cannot be reached: a full disk, no permission, or another process has it open | Leaves it alone |

Where it is left alone, and when the new one cannot be made either, the
database is in memory until the app ends: `isLasting` is false, there are no
downloads, and files on the disk are not touched.

One process at a time has the database, and in it one `AccountSession`: it is
locked from opening to `close()`. The next session of the same account opens it
after that. When two had it, both would send the same changes.

## Pages Without the Server

A page that was open before shows what it had last time while the server does
not answer. `LastAnswers` in `RainyKit` has the answers, `Loader` and
`PagedList` in `RainyScreens` have the rules.

### What Is Kept

An answer is only kept when its request says so
(`AccountSession.send(_:keptAs:)`):

- The shelves of the home page, and the daily and the weekly mix.
- The first page of the albums, the artists, and the songs, in any order and
  with any filter but a text. The artists by letter have no pages, so all of
  them are kept.
- The favorites, the list of playlists, the shows, and the stations.
- Each album, artist, and playlist that was open, and the lyrics and the songs
  inside a file.

Search, the listening report and the history, the picks of the home page, the
look back at a month, and the genres are not kept. Nothing is when the [database
is in memory](#when-it-cannot-be-opened).

An answer is kept under a request that means the same, where the two differ: a
random order of albums without its seed, and other albums for "Discover" as the
home page.

### When It Is Shown

- A page without content asks the device and the server at the same time. The
  request does not wait for the database. What is there first is shown, and the
  server's answer replaces it; an old answer that comes after it is dropped.
- A page that has content does not look back. For a long list, another order or
  filter is another list.
- An answer that this version cannot read is deleted and counts as none.

| Then the server | What the page does |
| --- | --- |
| Answers | Shows that |
| Does not answer, or not as Rainy, or with `429` or `5xx` | Keeps the old content and says that it is from last time |
| Says `403` or `404` | Shows the error. The old content goes, and what was kept is deleted |
| Says `401` | Ends the session, as always |

- A long list ends with its first page. When the listener wants more and the
  server is back, the first page is loaded again before the next one, because
  the library may have changed. So nothing is missing or there twice.
- As soon as there is a network again, all pages load again. When only the
  server was away, they do when the stream of events is back, within half a
  minute.

### Old Content Is No News

`AccountSession.lastAnswer(to:)` tells nobody else: not the stars, the outbox,
or the downloads, and it does not count as an answer of the server. The page of
a playlist stays open when the playlist is missing in the list from last time,
and a mix from a day or week that is over is no suggestion.

What waits for the server goes on top of it, and so does everything that the
server took in this run of the app ([what screens show](#what-screens-show)).

### Downloaded Pages

The answers for a downloaded album or playlist, and for the favorites, are
pinned, also when no page of them was ever open. They are no longer pinned when
the download is removed.

### Covers

Pages and the lock screen find a cover in the same order
(`AccountSession.cover(_:size:)`):

1. The cache, in the same size.
2. The file of a cover that was downloaded. It has 1,024 pixels, whatever size
   is asked for.
3. The server.

## Downloads

The listener can have an album, a show, a playlist, the favorites, or a single
song on the device. `Downloads` in `RainyKit` has these rules; it belongs to an
`AccountSession`. It keeps everything in memory, changes that first, and then
the database, so it answers at once for every row of a long list.

- What is downloaded is the original, byte for byte. A song inside a file comes
  with the whole file. Stations cannot be downloaded.
- A format the device cannot play is not downloaded, because the server does not
  tell when a converted file is complete.
- Only an account that may download does. The server is asked at the start, when
  the library changes, and when it refuses a file; its last answer is kept for a
  start without it (`mayDownload`). The demo server lets nobody.

### One File

- Two files come at a time, in the order the songs were added, on connections of
  their own. A song that failed twice in a row lets the others go first.
- A file grows as `.part`. When it broke off, or the app ended, the next request
  asks for the rest. Without an `ETag` that tells one version from any other, as
  behind some proxies, it starts over.
- A file is taken when it has the length the server told and its first bytes are
  those of music. They also decide its extension: the system does not play a
  file with the wrong one.
- 1 GB stays free on the device.
- Cellular networks, personal hotspots, and Low Data Mode are left alone unless
  `usesCellular` is on. It is off unless the app says otherwise.

| Answer | What happens |
| --- | --- |
| `206` with the piece that was asked for | It is added to what is there |
| `200` | The file starts over: this is the first try, or the server has another version by now |
| `416`, or another piece | The file starts over, once |
| `401` | The session is over. Everything stops and waits for the next one of the account |
| `403` | The server is asked whether the account may download. If not, everything stops, and the files that are here still play. If it may, the song is tried once more and then fails |
| `404` | The server is asked about the song. If it only misses the file, the song fails until the library changes; if it does not know the song, the song is marked as gone |
| Any other refusal | The song fails |
| No answer, one that is not Rainy's, a redirect, something that is not an attachment, a file that breaks off, `429`, or `5xx` | What is there stays, and it [waits](#waiting-for-the-next-try) |

### Waiting for the Next Try

- Nothing new begins for 2 seconds, then 8, 30, 120, and from then on 300. A
  file that arrives, or a piece of one, starts the pauses over. Any other answer
  only does when no file is on its way or waits. That a file begins to arrive
  is no answer yet: it may break off.
- The wait ends early when the network changes, the app comes to the front, the
  listener downloads or removes something, or a file arrives.
- When nobody answered at all, any answer of the server ends it, whoever asked.
  A picture does not count, because it may come from the cache.
- After a `429` or `5xx` an answer to another request does not end it: that was
  about one request, and the other says nothing about it.
- A server may say that about one request for ever. What goes with a song, a
  cover, or a look at an album or a list goes behind the others then, and after
  three times it is left out until everything is looked at again. The first look
  at a new download is never left out.
- As long as songs wait and no other reason is in the way, a file is on its way
  or the next try is set. Whatever ends a wait goes on at once.

### In the Background

Downloads are ordinary requests of the app. They go on as long as the system lets
it run: while it plays music, or with a [task for
them](app.md#downloads-in-the-background). Otherwise it is suspended, and the
connections break. In front again, each file goes on where it ends.

When the task is taken away, `Downloads.rest()` stops everything where it is. It
returns when all that came is written, so that the app can be suspended.

- After that nothing begins, neither files nor small requests. The app may still
  play music and hear of the network, the server, and the library. None of that
  ends the rest.
- It ends when the app comes to the front (`enterForeground()`), and when the
  listener downloads something, goes on with it, or tries again.
- It is not stored. The next start of the app downloads as always.

### When Nothing Is Downloaded

`Downloads.pause` says why nothing comes:

| Code | Ends |
| --- | --- |
| `noAnswer` | When the [wait](#waiting-for-the-next-try) is over and the server answers. A file that began before may still be on its way |
| `needsWiFi`, `lowDataMode` | When the network or the setting changes |
| `noSpace`, `noStorage` | When something is removed, the app comes to the front, or the network changes. `noStorage` stays until the next start when the [database is in memory](#when-it-cannot-be-opened) |
| `notAllowed` | When the server allows it |
| `signedOut` | With the next session |

### What Goes With a Song

After the file come its lyrics, the songs inside it, its cover at 1,024 pixels,
and, for an episode, the listener's position. They are kept as the server sent
them, and are no reason for a song to fail. They come again when the details of
the song change.

Its loudness is only asked for when ReplayGain is on and the file has no tags,
for one song at a time, and not again when the server is busy.

The player looks on the device first for the songs inside a file and for the
loudness. Covers have [an order of their own](#covers).

### Keeping Up

A download follows what it was made from. Everything is looked at after the
start and when the library changes, but at most every 15 minutes; an album or a
playlist also when a screen loads it, and the favorites when a star reaches the
server.

- New songs are downloaded, and the order is the server's.
- A song is removed when it is certain that it was taken out: the server has it
  in another album, or has the song and its file but does not list it. A song
  that is not in an answer is asked for before that, and a playlist is read once
  more, because its files may have come back in between.
- A song that moved to an album that is downloaded, too, becomes a part of that
  one at once, also when that one is stopped. Its file stays.
- **When in doubt, the file stays.** That goes for a song whose file is missing
  on the server and for one that the server does not have any more. The second
  one says so in `isGone`. It also goes for a song without a star, and for one
  that waits for a newer file: it has the one from before again.
- Songs that the server did not have are asked for again one by one, at most 100
  each time: a whole disk may be away.
- The favorites have the stars that wait in the
  [outbox](#changes-for-the-server) on top, and those that were sent after the
  list was asked for.
- A playlist is only read when its date or its number of songs changed.
- The id of an album is made from its name. When the server does not know it any
  more, its songs tell which album they are in now, and the download goes on
  under that one. Songs that went to other albums stay as single songs.
- An album or a playlist that is gone keeps its songs and says so in `isGone`.
  That goes for an album that the server hides because its files are missing,
  too. An album all of whose songs are gone becomes single songs.
- A song is downloaded again when its `codec`, `bitrate`, `sampleRate`,
  `bitDepth`, or `duration` changed, and not for other tags. The old file plays
  until the new one is complete. When that one is away at first, it comes once
  the server has it.

### Stopping and Removing

- A collection that is stopped keeps the songs it has and does not follow the
  server until the listener downloads it again.
- Removing a collection removes the songs that no other one has. A single song
  that an album or a list has as well is removed and stays away, until the
  listener downloads it or adds it to something else that is downloaded.
- A file that does not play is downloaded once more in a run of the app, under
  another name. When that does not play either, the song fails.

### What Screens Can Ask

`collections`, `running`, and `waitingCount` are what there is and what is on
its way, `byteCount` is what the complete files take, and `song(_:)` and
`collection(_:)` give the state of one. Each song and each collection is an
object of its own: progress is news only for who shows that song, and comes at
most four times a second.

- `progress` is about everything that is on its way, from the moment something
  was. It starts over when nothing is. A song that broke off counts with the part
  that is here.
- `tally` is the same in songs. `isUnderWay` also counts a collection whose songs
  the server did not tell yet, and the lyrics and covers of songs that are here.
- `progress(of:)` is about one collection. A song that cannot be had counts as
  done, because nobody waits for it.
- `retry(_:)` tries the songs of one collection again that failed, and
  `retry()` everything that waits for a reason.
- A song says in `isStopped` that it waits only because everything that has it
  was stopped.
- `onlyCopies` are the complete songs that the server could not send again: it
  does not have them any more, or misses their files. `hasOnlyCopies(_:)` says
  whether some of them would go with a download.

What the app makes of it is in [the app](app.md#downloads).

Reasons are codes, and the app words them. `DownloadFailure` is about a song,
`DownloadPause` about everything.

## Changes for the Server

Plays, stars, and positions in program episodes are written to the database
first and sent from there, so they survive a lost connection and the end of the
app. `Outbox` in `RainyKit` has these rules; it belongs to an `AccountSession`.
The demo server takes no changes, so none are kept for it.

- Plays are never merged. Of one item, only the last star counts, and of one
  episode the last position. That there is no position any more is a position
  too.
- One change is sent at a time, in the order they happened. That it is being
  sent is written down before the request.
- A change goes out as soon as it is made. The others go when the app starts or
  comes to the front, when the network or the stream of events is back, and
  after any request that worked. Without such a sign it is tried again after 2,
  8, 30, and 120 seconds, and then every 300.
- When the app goes to the background, everything is tried once. That takes at
  most 10 seconds, together with saving the queue.

What is checked before a change is sent:

| Change | Check |
| --- | --- |
| A play | When it was sent before and nobody knows how that ended, the listening history of the second it started in is asked. If it is there, it is done |
| A star | None |
| A position | When it is older than a minute, the server's own is asked for. If that was set later, another device went on, and this one is given up. A position that was sent from here in this run of the app is not another device's, whatever its date |

What an answer means:

| Answer | What happens |
| --- | --- |
| Taken | The change is removed. `AccountSession.progress` and `Stars.version` change, and the screens that depend on them load again |
| No answer, one that is not Rainy's, `429`, or `5xx` | Nothing more is sent until the next try |
| `401` | The session is over. The changes wait for the next one of the account |
| Any other refusal | The change is given up. A star is undone, and a notice says why |

With a full disk, all of this still goes on, from memory:

- A play that cannot be marked as being sent waits, because nobody could tell
  later that it arrived. What comes after it is sent.
- A change that has its answer is removed from the database when that can be
  written again, together with older ones of the same item that it could not
  replace there.

### What Screens Show

What the server told, with the changes that it does not have on top, also after
a restart. `Stars` asks the outbox for every star, the page of a show for the
position and the plays of its episodes, and the player for the place where an
episode goes on.

An answer that was asked for before a change arrived does not have it. The
outbox counts what the server took in `answers`; who remembers that number with
a request knows which changes still go on top of its answer. For an answer
[from last time](#pages-without-the-server) that number is 0.

Lists and numbers that the server makes do not have changes that wait: the
favorites, the listening report, and how many episodes of a show are in
progress.

### Positions in Downloaded Episodes

The device remembers the last position it knows of every downloaded episode: one
the listener reached here, also after it was sent, and one the server told. The
server's comes with the download, with each look at the library, and whenever
the player or a screen asks for it. Without the server, the episode goes on
there.

An answer never replaces a position that is newer here.

## Signing In Again and Signing Out

- A session that ends stops its downloads first and then closes the database.
  Nobody waits for a file. The next session of the account goes on where each
  file ends, with its own token.
- Signing in waits until signing out is done: the same account has the same
  directory.
- `AccountSession.unsentCount` is how many changes wait. Signing out sends them
  for at most 10 seconds and deletes the rest with the downloads and everything
  else. The app [says so before](app.md#signing-in), also when the server could
  not send some of the songs again.
