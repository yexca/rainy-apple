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

The tables have their rules and tests, and the app does not fill them.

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
