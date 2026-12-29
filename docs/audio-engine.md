# Audio Engine

`RainyAudio` makes the sound with `AVQueuePlayer` and connects the system:
audio session, lock screen, and remote commands. It implements `AudioEngine`
and `MediaControls` from `Sources/RainyPlayer/Ports` and decides nothing about
the queue. This page holds the platform behavior its code depends on.

## Sources

| Source | Behavior |
| --- | --- |
| Original (`format=raw`) | Answers byte ranges. AVFoundation reads, seeks, and resumes it by itself. |
| Transcode | A chunked answer without ranges or length. The item's duration is indefinite, it has no seekable range, and its asset loads no tracks, so an `audioMix` cannot be applied. A seek works inside `loadedTimeRanges`; anywhere else the engine requests the stream again from the new position. |
| Downloaded file | Like an original, from disk. |
| Radio | Live; pausing unloads it. |

- Requests are authorized with the session cookie, given to the asset through
  `AVURLAssetHTTPCookiesKey`. Custom header fields are not a public option of
  `AVURLAsset`.
- Both platforms decode MP3, AAC, ALAC, FLAC, WAV, AIFF, and Opus. Ogg Vorbis
  plays on macOS only, although `AVURLAsset.isPlayableExtendedMIMEType` claims
  it everywhere. APE, WavPack, TTA, and WMA are not supported. A file the
  table gets wrong fails as undecodable, and the player falls back to a
  transcode.
- The cookies go to the server only. A station's address is the user's own and
  is requested without them.
- A resource loader is no way to give a transcode a length: without one the
  item fails, and with an estimated one it hangs at the end.

## Signals

- `AVPlayer.isObservationEnabled` must be set before the process creates its
  first player object, or AVFoundation raises an exception. The engine sets it
  when it is made, so nothing else may create a player or an item earlier. It
  then observes `timeControlStatus` and each item's `status`.
- An event only makes the engine look at what the player does at that moment,
  since events arrive late and together. They arrive in turns of their own, so
  no signal is sent while a method of the engine runs.
- `timeControlStatus` says playing 40 to 150 ms before the position moves.
  `playing` is reported when it moves.
- Of the reasons for waiting only `toMinimizeStalls` means that data is
  missing. The player gives the others for a moment after every start.
- `loadedTimeRanges` changes about every half second while data arrives, and
  not otherwise: `received` comes from it. What arrives before the format is
  known is not seen, which is little.
- The queue player removes a failed item by itself, so watching
  `currentItem.status` misses failures. Each item is watched on its own.
- When the current load fails, the preload is dropped with it, because it
  would start by itself.
- A pause is only reported when nobody asked for it, and after nothing has
  moved for a second. The system's reason for a pause can follow it, and an
  interruption is reported as one. After quick pausing and playing the queue
  player goes through the changes once more, up to half a second later and
  longer on a busy machine.
- An item's clock runs on past the end of the sound while the machine stalls. So
  an end is reported no later than the duration, or than what has arrived when
  there is none.

## Broken Connections

- A transcode whose connection closes ends like a finished one:
  `didPlayToEndTime` without an error. The engine compares the position with
  the length the server gave and reports a stream that ends more than 3
  seconds early as unreachable. It compares the clock, because what has arrived
  is known up to half a second late.
- A transcode whose connection is reset stalls, and neither an end nor an error
  follows.
- An original whose connection breaks is requested again by the system, but
  after an error answer the next try can take half a minute, and no error is
  reported. The engine reports the stall at once; the player does the rest.
- HTTP errors arrive as `NSURLErrorDomain` codes: -1013 for 401, -1102 for
  403, -1100 for 404, and -1008 for 429 and 5xx. The underlying error
  tells those apart: it is -16849 for 503, the only one that means a busy
  server.
- Errors of `AVFoundationErrorDomain` mean the data cannot be decoded. A 403
  without a body arrives as one, too; the server always sends a body.

## Seeking

- A seek of an original to where nothing is buffered completes when the data
  arrives. Until then the item's clock can run without sound and end up
  seconds late, so the player is paused for that time. The wait is reported as
  a stall at the target.
- On iOS an item that waits for data after a seek does not answer
  `currentTime()`: the thread that asks is blocked until the data arrives, for
  seconds on a slow connection. The engine never asks during a seek; the
  position is the target.
- A seek of a transcode outside `loadedTimeRanges` is refused, and playback
  goes on where it was. The engine makes a new item that starts at the target;
  while paused it does so on `play()`.
- A seek past `forwardPlaybackEndTime` ends the item.

## Speed

- A transcode fails with -12640 of `CoreMediaErrorDomain` when it starts faster than
  it was recorded, because it has no length. Slower is fine, and so is any speed for
  a source with ranges. So a transcode starts at its own speed, and the engine raises
  it once sound is heard.
- Right after its start a transcode can still refuse to play faster: the player changes
  `rate` back to 1, with the reason `setRateFailed`, and says nothing else. The engine
  sets it again after 0.3 seconds.
- When the rate changes twice within about a tenth of a second, an item can stand still
  while the player says that it plays: the `rate` of the item's `timebase` is 0. It
  happens to transcodes, and less often to originals. The engine looks after 0.3 seconds,
  then pauses and plays. The position can jump ahead by the time it stood still.
- A transcode that is sought while it plays faster gets stuck. The engine pauses it
  before the seek and starts it as above.
- `AVPlayer.defaultRate` holds the speed for the next `play()`; `rate` changes what
  plays now.
- The speed belongs to the player and not to the item. A preload with another speed,
  such as a song after an episode, waits in a player of its own.

## Transitions

- A preloaded original sits in the queue player behind the current item. Two
  of them follow each other within about 15 ms.
- A queue player buffers nothing of a transcode before its turn: it only tries
  the address with two bytes. A paused player with the transcode as its only
  item does buffer it, so a preloaded transcode waits in a player of its own,
  which takes over when the current load ends. That takes about 100 ms, and
  the padding of the encoder comes on top. While it waits it can keep a
  transcoding slot of the server busy.
- When the queue player moves to the preloaded item, `timeControlStatus` does
  not change, and `currentItem` often changes only after the end of the last
  item was announced. The engine observes both and reports `playing` for the
  new load itself.
- After a pause and then a seek, the queue player can get stuck at the start
  of the next item while it says that it plays. Pausing and playing does not
  help, a new item does. The engine makes one after half a second.
- A segment ends through `forwardPlaybackEndTime`, and one that starts inside
  the file is sought to its start before it is queued.
- When the preload continues the current load in the same original or the same
  transcode, as the songs of a CUE sheet do, the item keeps playing and only
  the reports change: a live recording has no gap between its songs. A preload
  that comes in the last half second is loaded by itself, since the item may
  stop before its new end counts.
- A boundary time observer can fire early when it is set, so the position is
  checked.
- `AVPlayer.volume` holds the volume times the gain of the load that is heard,
  and is set when the next one takes over.

## System

- The audio session uses the `playback` category with the long-form audio
  policy, and is activated when playback starts. When that fails, as during a
  call, the load stays and `paused` is reported. macOS has no audio session.
- Interruptions and lost outputs are passed on as system events, and the load
  is paused without a `paused`. Headphones that disconnect can arrive as an
  interruption; they are reported as a lost output.
- When the media services were reset, every player object is made again. What
  was playing goes on where it was: `stalled`, then `playing`. What was paused
  waits for `play()`.
- What is published as now playing takes the place of any other app's, so
  tests put a fake in place of the system's center.
- A cover can arrive long after its song began. The elapsed time is brought up
  to date with it, because the system counts on from the last one it was given.
- A song without a cover, a station, and a cover that could not be loaded have
  the picture that a closure of the app gives for the entry; `RainyAudio` does not
  know what it shows. A cover on its way has none. One that failed is tried again
  with the next change of what is shown, and takes the picture's place when it
  arrives.
- The handlers that the media player framework calls for artwork and commands
  can run on any thread, so they must not inherit the main actor.
- The lock screen has room for one pair of commands and shows the skip intervals
  when both are offered. So a song offers only previous and next. An episode offers
  the intervals as well, and previous and next stay for headphones and cars. A live
  stream offers no seeking.
- The published speed is that of the entry. Without it, the system would count the
  elapsed time wrong.
