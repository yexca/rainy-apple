# Offline

What the app keeps on the device for an account beyond the
[queue](playback.md#queue-on-the-device), and the rules for it. `RainyStore`
has the database and the files. It knows neither the network nor the screens.

## The Directory

Everything lies in the account's directory in Application Support, under its
credential id:

```text
queue.json, place.json, searches.json   the queue and the recent searches
store.sqlite                            the database
downloads/<uuid>.<extension>            originals that are complete
downloads/<uuid>.part                   originals on their way
covers/<uuid>                           covers of what was downloaded
```

- File names are made on the device. The server's ids are any text and never
  become part of a path.
- The directory stays out of backups. Its credential belongs to this device
  alone, and an old backup would bring back plays that were sent long ago.
- Files can be read and written while the device is locked, once it was
  unlocked after its start.
- Signing out renames the directory to `<id>-<uuid>.removed` and then deletes
  it. When the app ends in between, it deletes the rest at its next start.

## The Database

| Table | Holds |
| --- | --- |
| `change` | What the server has to be told: the kind, the item, the value, when it happened, and when it was sent last |
| `download` | A song's original: its state, file, sizes, and `ETag`, the song's details, and why it failed |
| `collection` | An album, a playlist, the favorites, or a song that the listener wants on the device |
| `member` | Which songs a collection has, in their order |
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

The app fills `change`. The other tables have their rules and tests, and nothing
fills them.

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
| A position | When it is older than a minute, the server's own is asked for. If that was set later, another device went on, and this one is given up |

What an answer means:

| Answer | What happens |
| --- | --- |
| Taken | The change is removed. `AccountSession.progress` and `Stars.version` change, and the screens that depend on them load again |
| No answer, one that is not Rainy's, `429`, or `5xx` | Nothing more is sent until the next try |
| `401` | The session is over. The changes wait for the next one of the account |
| Any other refusal | The change is given up. A star is undone, and a notice says why |

A play that cannot be marked as being sent, because the disk is full, waits:
nobody could tell later that it arrived.

### What Screens Show

What the server told, with the changes that it does not have on top, also after
a restart. `Stars` asks the outbox for every star, the page of a show for the
position and the plays of its episodes, and the player for the place where an
episode goes on.

An answer that was asked for before a change arrived does not have it. The
outbox counts what the server took in `answers`; who remembers that number with
a request knows which changes still go on top of its answer.

Lists and numbers that the server makes do not have changes that wait: the
favorites, the listening report, and how many episodes of a show are in
progress.

### Signing Out

`AccountSession.unsentCount` is how many changes wait. Signing out sends them for
at most 10 seconds and deletes the rest with everything else.
