# Rainy Server

`RainyAPI` speaks the native API under `/api`. Rainy's
[contract](https://github.com/yexca/rainy/blob/main/docs/architecture/contract.md#7-native-api-api--json-contract)
defines every route and shape; this page holds what the app relies on beyond
the shapes.

## Address

- The server lives at the root of its origin. A path in an address the user
  types is an error, except a trailing slash.
- An address without a scheme uses `https` for a domain name. For an IP
  address, a `.local` name, or a name without a dot, such as `localhost`, it
  uses `http` and, unless a port is typed, Rainy's port 7650. An address with a
  scheme is taken as it is.
- `GET /api/auth/status` is public. It tells whether this is a Rainy server,
  its version, whether it has an account yet, and whether it is a demo. The
  first request may be redirected on the same host, such as from `http` to
  `https` but never back; the app then uses the final origin. A redirect to
  another path leads to something that is not Rainy. No other request follows
  a redirect, because it carries the password or the session.
- The app supports v0.4.4 and later. `dev` is a local build and is accepted.

## Session

- `POST /api/auth/login` takes the username, the password, and with two-factor
  sign-in the code. The answer's body is the user. The session token is only
  in the `rainy_session` cookie.
- API requests send the token as `Authorization: Bearer`. A cookie on the same
  request wins over it, so the URL session stores and sends no cookies.
- Media players cannot send that header. They get the same token as the
  `rainy_session` cookie, which must be a session: an API key does not work
  there. The app therefore signs in with a password and never creates an API
  key, which would replace the one the user's Subsonic apps use.
- A session lasts 30 days from its last use by default. Any `401` of Rainy
  outside sign-in means it is over.
- A demo server has no sign-in: every request is the read-only demo account.
- The token is stored in the Keychain and appears in no log, error, or URL. A
  `URLCache` writes the requests it sees to disk, headers included, so none is
  attached to a session that sends the token.

## Answers

- Errors are `{"error": {"code", "message"}}`. The message is English text for
  logs; screens word the code.
- An error without that body comes from something in front of Rainy. A `429` or
  5xx gets the code of its status. Any other says nothing about the request or
  the session, such as a proxy's 404 while the server's container restarts, and
  counts as no answer.
- A success whose body is not the expected JSON, such as a captive portal's
  page, counts as no answer. So does a redirect, and a body where the server
  sends none: it answers most writes with `204`.
- `Retry-After` is in seconds, with `503` for a busy transcoder or loudness
  measurement. `429` for too many sign-ins comes without it: the server locks
  the address and the username for 5 minutes, and wrong two-factor codes for
  15 minutes or longer.
- The first request for a file's loudness measures it, for up to 5 minutes
  without a sign of life. Other requests give up after 30 silent seconds.
- Lists take `offset` and `limit` (50 by default, at most 1,000) and answer
  `{"items", "total"}`. `sort=random` needs a `seed` from 1 to 4,294,967,295
  so that its pages fit together.
- `genre` is the name of a genre. `/api/genres` lists all of them with their
  number of songs and albums, either of which can be 0.
- Lists of ids in a query (`ids`, `trackIds`) take 1,000, but proxies limit the
  length of a URL: about 100 at a time are safe. An empty `ids` finds nothing; a
  missing one finds everything.
- `/api/recommend/daily` and `/api/recommend/weekly` answer for the day or the
  week of the time zone in `tz`, and say which. A week starts on Monday. The
  same day or week gets the same songs as long as most of them are still there.
- `/api/recommend/picks` picks other songs each time, except for `onRepeat`.
  `reasons` has a code for each song in `tryNew` and none for the others.
- `/api/listening/report` and `/api/listening/history` take `from` and `to` in
  milliseconds. `to` is no part of the period. Without them, the period begins
  with the first play and ends now. The history has the latest play first and
  gives at most 500 at once.
- The report counts days and hours in the time zone of `tz`. The bars of its
  `timeline` are hours for up to 3 days, days for up to 93, weeks from Monday for
  up to 731, and months beyond that. The first row of `clock` is Monday.
- `previous` has the totals of the same length of time before, and is missing for
  a report about everything. `firstPlayAt` is the first play of all, whatever the
  period.
- An entry that is gone from the library is there with its old name and
  `available: false`. Plays without the name of a player are not among `clients`.
- A write in demo mode answers `403 demo_read_only`. The app sends no plays,
  queue, or bookmarks there.

## Songs and Albums

- `/api/tracks/{id}` also has a song whose file is missing, with `missing`.
  Lists, the songs of an album, and `/api/tracks?ids=` leave it out.
- The id of an album is made from its name and its artist: an album with another
  name is another one. Its songs keep their ids. An album without songs is gone.

## Playlists

- The owner and administrators may change a playlist. `readonly` in
  `GET /api/playlists/{id}` tells whether the account may; the list of playlists
  does not have it. It is `false` in demo mode, where every write is refused.
- `PUT /api/playlists/{id}` changes only the fields it gets. The server trims the
  name and the comment and counts Unicode code points: 1 to 200 for the name, up
  to 2,000 for the comment.
- A song whose file is missing is not in the answer but stays in the playlist.
  The songs in the answer are the visible ones.
- `PUT /api/playlists/{id}/tracks` replaces the visible songs with the ones it
  gets, in their order. The server keeps the missing ones near the song they
  followed.
- `DELETE /api/playlists/{id}/tracks` takes positions in the visible songs, from
  0, because the same song can be there twice.
- The server does not check whether the playlist changed since the client loaded
  it, and announces no change.

## Media

- `/api/stream/{id}?format=raw` is the file, with byte ranges and an ETag.
  `format=mp3|opus|aac&bitrate&offset` is a live transcode: chunked, without
  ranges, starting at `offset` seconds. A slot is taken for as long as it is
  read.
- The server does not transcode a format on its own because a client cannot
  play it; the app asks for what it needs.
- `/api/cover/{coverArt}?size=` scales to 64, 128, 256, 512, 1024, or 2048
  pixels, whichever is next. The id changes with the picture, so an answer
  marked `immutable` can be cached for good.
- `/api/download/{id}` is the original as an attachment, with byte ranges and a
  strong ETag made from the size and the time of the file. `If-Range` with
  another one gets the whole file. It is only served while `mayDownload` is
  true. A file that is missing and a song that is gone both get `404`;
  `/api/tracks/{id}` tells them apart.
- `mayDownload` in `GET /api/auth/status` is about the session that asks.
  Without one it is false for everybody, so it only counts when the answer has a
  user.
- Radio streams come from the station, never through the server.

## Events

- `/api/events` is a server-sent event stream with `library`, `nowPlaying`,
  and, for administrators, `scan`. Nothing announces a changed queue. A
  comment arrives every 25 seconds; a silent minute means a dead connection.
- The first event after connecting lists who is listening now.
- A lost connection is made again after 1, 2, 4, and so on up to 30 seconds,
  each up to half shorter at random. A connection that is made starts the
  series over. When the session ends, the server closes the stream, and the
  next try is answered with `401`.
- `library` carries a `reason`. An unknown reason, and every reconnect, means
  that anything may have changed.
- `AsyncBytes.lines` drops the empty lines that end an event, so the parser
  works on bytes.

## Writes That May Repeat

- A play has no id of its own: sending it twice records it twice. When the
  answer to one is lost, `/api/listening/history` for the second it started in
  tells whether it arrived.
- Stars, ratings, bookmarks, and the queue are absolute values and can be sent
  again.
- `changedBy` of the queue is `web` for everything written through `/api/queue`,
  so it does not tell this app from the web player.
