# Playback Rules

What the player does, independent of any screen. `RainyPlayer` implements
these rules without knowing AVFoundation or HTTP; it reaches both through the
interfaces in `Sources/RainyPlayer/Ports`.

The rules match Rainy's web player (`web/src/features/player` in the server
repository), so a listener gets the same result in both. Where the app
differs, this page says so.

## Times

- A **file time** counts from the start of the track's file. The engine, the
  streams, and the server's queue use it.
- An **entry time** counts from the start of the queue entry. Screens, the
  lock screen, and bookmarks use it.

They differ only for a song inside a longer file.

## Queue

- An entry is a track, a song that a CUE sheet marks inside a track (a
  *segment*), or a radio station. Every entry has its own identity, also when
  the same track is queued twice.
- A segment entry has the segment's title and artist, falling back to the
  track's, and the segment's length. It is never a program episode.
- **Playing a list** replaces the queue and starts at the song the listener
  tapped. Without one it starts at the first song, or at a random one when
  shuffling.
- **Play next** inserts after the current entry. **Add to queue** inserts
  before the first upcoming suggestion, else at the end. With an empty queue
  both start playing, from the first song also when shuffling.
- **Choosing an entry** of the queue plays it from its start, also when
  paused. The current entry goes on where it is.
- **Next** ignores repeat-one. After the last entry it wraps with repeat-all;
  otherwise playback stops on the last entry, rewound to its start.
- **Previous** restarts the entry when more than 3 seconds have played,
  otherwise it goes one entry back. On the first entry it wraps with
  repeat-all, otherwise it restarts. A radio station is left at once.
- *Next* and *previous* keep playing or paused.
- An entry that ends plays again with repeat-one, otherwise the queue moves on
  as with *next*.
- **Seeking** goes no further than 1 second before the end, because a stream
  that starts at the very end has no data. A station cannot be sought.
- **Skipping** moves 15 seconds back or 30 forward, with the limits of a seek. The
  app offers it for program episodes. It does nothing while the bookmark of the
  episode is not read yet, because the new position would win over it.
- **Removing** the current entry moves to the one that took its place, or to
  the new last one, and keeps playing or paused.
- **Shuffle** puts the current entry first and the others in random order.
  Turning it off restores the original order around the current entry. What is
  added or removed while shuffled is so in both orders; moving an entry changes
  only the shuffled one.

### Songs left out

Two settings, both on by default, leave songs out when a list is queued:

- **Long songs**: `longTrackMinutes` (10) or longer.
- **Instrumental versions**: the title marks one, as in `(Instrumental)`,
  `off vocal`, `カラオケ`, or `伴奏`.

A song the listener tapped always stays, and then the list's other songs of
that kind stay too. A list with nothing else is queued as it is. Radio and
program episodes never match, and a segment is judged by its own title. The
player tells how many songs were left out and can put them back: each goes
after the song it followed, but none before the current entry.

### Infinite mode

- With infinite mode on and repeat off, the player asks for 10 more songs when
  two or fewer entries follow the current one. The seeds are the 5 most recent
  songs up to and including those the listener queued; up to 500 queued songs
  are excluded.
- The songs are added as *suggestions*. The skip settings apply to them, and
  songs that are already queued are dropped.
- A radio station or a program episode neither seeds a request nor triggers
  one.
- A request that failed or found nothing is not repeated until the queue
  changes. An answer for a queue that was replaced is dropped.
- When the queue ends before the songs arrive, playback goes on with the first
  of them. A pause, a seek, an interruption, and a stop timer end that wait.
- A restored queue gets no suggestions until the listener does something.
- Turning infinite mode off cancels the request and removes the suggestions
  that have not played.

## Loading

- Nothing loads while paused. Choosing another entry, seeking in an entry that
  is not loaded, and restoring a queue change only the state; playback loads
  when it starts.
- **Source**: a downloaded original if there is one that the engine can play.
  Otherwise the original when the engine can play it and it fits the quality
  chosen for the network, else a transcode. A capped quality transcodes files that are
  lossless, of unknown bit rate, or above the cap. A file that cannot be played
  at the original quality is transcoded at 320 kbit/s. A download that turned
  out to be broken counts as none.
- There are two **qualities**, one for a metered network: a cellular one, a
  personal hotspot, or one in Low Data Mode. Without a network, the last one
  counts. The web player has one.
- While the player is [offline](#offline), only downloads and stations load.
- An episode whose bookmark cannot be read starts where this device last knew
  it to be, else at its start.
- **Preload**: 20 seconds of listening before the entry ends, what plays after it is
  buffered, so the engine moves on without a gap. With repeat-one that is the
  same entry again. Nothing is preloaded for or after a radio station, before a
  program episode, whose bookmark is read first, when the setting is off, or
  when playback stops at the end of the entry.
- A preload is only useful while it is still what plays next. When the queue,
  a mode, a timer, a setting, or the connection changes that, it is dropped and
  chosen again. One from the server stays when its download is complete before
  its turn, because a change that late could be heard.
- A preload that fails is not repeated. The entry loads when its turn comes.
- A new quality applies from the next load on, ReplayGain at once. A change of the
  setting drops a preload, a change of the network keeps it: what is buffered
  already costs nothing more.
- **Radio** plays the station's own stream at the live edge. Pausing unloads
  it.

## Speed

- Program episodes play at the speed the listener chose, from 0.75 to 2 times.
  Everything else plays as it was recorded. The speed is one setting for all
  episodes and changes at once.
- What is counted in the recording stays so: positions, bookmarks, and the half of an
  episode that makes a play. What the listener waits for is counted on the clock:
  the timers, the preload, and the end of an entry.
- The web player has no speed.

## Failures

The player asks the server before it blames a file: a dropped connection looks
the same from both sides, and a proxy may answer 404 or 503 for a server that
is down.

| What happens | What the player does |
| --- | --- |
| The session is over (401, or the server says so) | Stops and reports signed out; the position is kept |
| The file is forbidden or gone | Asks the server. If it answers, skips |
| An original cannot be decoded | Loads a transcode where it was, and from then on until the app ends |
| A download is gone or cannot be opened | Reports it once and does not use it again. Loads what the server has where it was, as if there had been no download |
| A download stops for another reason or gives no data | Loads it again, once after a stop and 3 times without data within 10 seconds of one position. Then it counts as broken. The server is not asked |
| A transcode or a station cannot be decoded, or an entry ends without any sound | Skips |
| Every transcode slot is taken (503) | Waits 5 seconds and loads again, up to 3 times in a row. Then asks the server and, if it answers, skips |
| No answer, or the stream broke off | Asks the server. If it answers, loads the entry again where it was, unless that was already done within 10 seconds of this position: then it skips. A station is skipped at once |
| No data for 3 seconds during a stall, or for 15 seconds after loading, a seek, or playing again | Asks the server. If it answers, loads the entry again where it was, at most 3 times within 10 seconds of one position, then skips |
| The server does not answer | Keeps the entry and its position, unless [another one can play](#offline), and asks again after 1, 2, 4, 8, and then every 15 seconds, each up to half shorter at random. When it answers, loads the entry where it was with a clean record |

- Data that arrives restarts the 3 or 15 seconds: a slow connection is waited
  for, only a silent one is given up.
- A station's own answers say nothing about the session or the server: a 401,
  403, 404, or 503 from it skips the station. As it has no position, its tries
  count within 10 seconds of listening.
- An entry whose download was completed while it played from the server goes on
  from the file when the stream fails.
- Skipping reports which song failed. The third failure in a row without any
  sound, and one without a next entry, pause playback on that entry instead.
- Pausing cancels a recovery and forgets its tries. A failure while paused is
  not acted on. In both cases playing again loads the entry where it was, while
  offline after the server has answered.
- Signals of an earlier load are ignored.

### Offline

The player is offline when the system has no network, and when the server does
not answer a question within 8 seconds. Only an answer of the server ends it.
The player asks when the network changes and when the app comes to the front,
also while paused, and while offline whenever an entry begins to play or
anything else in the app got an answer. Playback does not wait for these
answers, and a question from before a change of the network is asked again.

An entry *can play* when its file is downloaded, or when the player is not
offline. For a song inside a file, that is the file it is in. A station needs a
network, but not the server: it plays on when the server goes and when it comes
back.

- *Next*, *previous*, the end of an entry, and the preload choose among the
  entries that can play, in the order of the queue. The others stay queued. With
  repeat-one, an entry that cannot play again gives way to the next one that
  can. *Previous* starts the current entry over when none before it can play.
- When none of the entries that follow can play, the one whose turn it is waits
  as in the table above. It gives way as soon as one of them can, such as a
  download that is added to the queue.
- An entry the listener chose that cannot play gives way to the next one that
  can, at once.
- The current entry gives way with the first question that is not answered when
  it was not heard yet, and 10 seconds after it broke off when it was. What is
  buffered plays before that. An entry that is played again after a pause is
  asked about first, because the last answer may be old.
- The player tells which entry gave way or was passed over, once until the
  server answers again. This is no failure and does not count as one.
- While paused, nothing gives way and nothing is told.
- Once the server answers, everything is as usual. The player does not go back
  to what it passed over.
- Infinite mode asks for no songs while offline.
- A station that breaks off while the server does not answer is loaded again at
  once, at most 3 times within 10 seconds of listening, and after that with each
  question that is not answered. It gives way to a download, never to another
  station. When the network comes back, it loads without waiting for the server.

The web player has no downloads. It keeps the current entry and waits, also with
a station.

## Interruptions

- A call or another app that takes the audio pauses playback. When it ends and
  the system says so, playback goes on if it was running before and the
  listener has not paused or played anything since and no stop timer ran out.
- When the output goes away, such as unplugged headphones, playback pauses and
  stays paused.
- A pause that comes from the system without a reason is treated like the
  listener's, unless the reason arrives within a second.

## Reports to the Server

- **Now playing** when an entry's first sound is heard.
- **A play** after half of the track or 4 minutes of listening, whichever is
  less, or 4 minutes when the length is unknown, with the time it started. Only
  time with sound counts: a seek, a pause, and a stall do not. At another
  [speed](#speed), it is the time in the recording. Each repetition is a new play.
- Radio and segments report neither.
- Plays and bookmarks are written to the device first and sent from there. How
  they reach the server, also after a time without one, is in
  [Offline](offline.md#changes-for-the-server).
- **Program episodes** resume at their bookmark when it is more than 5 seconds
  in and more than 30 seconds before the end. The bookmark is read before the
  episode loads, for up to 4 seconds; one that could not be read is asked for
  again before the next load, and nothing is saved over it until more than its
  first 5 seconds have played. A position the listener chooses before that wins
  over the bookmark, and an episode that repeats starts over. The bookmark is
  saved every 15 seconds of playback, and on a pause, a seek, a change of
  entry, and when the app goes to the background. In the first 5 and the last
  30 seconds it is removed instead. A position within a second of the last one
  is not sent again. One that the server does not have yet goes before the
  server's own when the bookmark is read.
- Of a downloaded episode, the device
  [knows a position as well](offline.md#positions-in-downloaded-episodes). That
  one counts at once while offline, and when the server does not tell its own
  within 3 seconds.
- An episode with a bookmark counts as started, one without it as played once
  it has a play. A show goes on at its first episode that is not played, or at
  the first one when all are.

### Queue on the server

- Changes, also playing and pausing, are saved after 10 quiet seconds, the
  position at least every 30 seconds of playback, and what is unsaved when the
  app goes to the background or the player closes.
- Nothing is sent when the content is the same and the position is in the same
  5-second step, except after a seek.
- One request runs at a time. After a failure the next change or tick sends
  again.
- Radio stations are left out, and nothing is sent while one plays. A queue of
  more than 10,000 entries is not sent.
- The last writer wins on the server. The player never sends a restored queue
  back until the listener changes something.

### Queue on the device

- The queue is written when it changes; the current entry and its position on
  every change and every 5 seconds of playback.
- Signing out removes both. Closing the player, such as to sign in again or to
  change to another account, keeps them.

### Restoring

- The queue comes back paused, at its position, from this device; without one,
  from the server.
- When the server's queue is neither the last one it confirmed to this device
  nor the last one this device sent, another app changed it. The player keeps
  its own queue and offers the other one, unless both are the same up to the
  5-second step.
- A song of the server's queue that no longer exists is left out; the current
  entry is found by its index, else by its id.
- A position in the last second, or outside the segment, starts over.
- An unreadable saved queue counts as none.

## Loudness and Volume

- With ReplayGain on, a load's gain is `10^(gain / 20)`, at most `1 / peak`
  and at most 1. Album mode falls back to the track's tags and the other way
  around.
- A track without tags uses the loudness the server measures, which is kept with
  a download. The current and the next track are asked for one after the other,
  only while playing. A busy server is asked again after the time it gives,
  between 1 and 60 seconds. When the answer arrives, the gain moves to its value
  within 0.4 seconds.
- The volume slider is squared, so its steps sound even. Moving it unmutes.

## Stop Timers

Two timers stop playback, whichever is due first:

- **Sleep**: after a time, or at the end of the entry. It does not survive a
  restart. "At the end of this song" turns off when a radio station plays.
- **When you're away**: after a time without any activity. It stays on until
  it is turned off, and waits for the next activity after it stopped playback.
  Every command counts as activity, also one from the lock screen.

The volume fades out over the last 10 seconds. When an entry's end stops
playback, the queue moves on as usual without playing. A timer that runs out
while paused ends without a word.
