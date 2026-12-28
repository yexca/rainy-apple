# The App

One target, `Rainy`, for iPhone, iPad, and Mac. It holds views and the text
for people. What a screen knows and decides is in `RainyScreens`, a module of
the package, where it is tested without a screen.

## Where Things Are

| Place | Holds |
| --- | --- |
| `App/Shell` | The window, its places and pages, the menu bar, starting and ending |
| `App/SignIn`, `Home`, `Library`, `Listening`, `Radio`, `Playlists`, `Search`, `Settings` | One folder for each part of the app |
| `App/Segments` | The songs inside one file |
| `App/Downloads` | The page of what is on this device, the buttons, marks, and words of downloads, and the system's task for them |
| `App/Player` | The player at the bottom, Now Playing, queue, and lyrics |
| `App/Sharing` | The picture of a song or of its lyrics, and the sheet that makes it |
| `App/Mascot` | The pictures of the mascot, pages with nothing to show, and the companion in the corner |
| `App/Colors` | The colors of covers: reading the pixels, backgrounds, text and accent colors |
| `App/Shared` | What several parts use: covers, rows, headers, placeholders, error texts |
| `App/Localizable.xcstrings`, `App/InfoPlist.xcstrings` | All texts |
| `Config` | Every build setting; the project file has none of its own |
| `RainyScreens/App` | `AppModel` (is somebody signed in), `Account` (what screens see of the account), signing in |
| `RainyScreens/Content` | Loading, long lists, search, stars, days and months |
| `RainyScreens/Home`, `RainyScreens/Radio` | Mixes, picked songs, and the recap of the month before; shows and stations |
| `RainyScreens/Listening` | Periods, the listening report, and the history |
| `RainyScreens/Library`, `RainyScreens/Player` | Places and pages, sort orders and filters, songs inside a file, lyrics |
| `RainyScreens/Playlists` | Changing a playlist |
| `RainyScreens/Sharing` | What is on a picture to share |
| `RainyScreens/Downloads` | What can be done with a download, what can play now, the page of what is on this device, and when downloads go on in the background |
| `RainyScreens/Mascot` | Which picture stands for a missing cover, what the companion does and says, and the two switches |
| `RainyScreens/Colors` | Colors out of a cover, their contrast, and which cover counts |

## Signing In

`AppModel.stage` decides what the window shows, and `SignInModel` leads
through the steps:

1. The address. The app asks this server, and nobody else, whether it is Rainy
   and new enough. A demo server needs no account, so the library opens at once.
2. Username and password.
3. The two-factor code, where the server asks for one.

Errors are told apart by the server's code. While an answer is on its way, there
is no way back, because the answer belongs to the step that asked.

When the server ends the session, a sheet asks for the password and the pages
stay as they are. `Account` is the same object before and after; only its
`session` is another one. Screens therefore never hold on to a session.

The server may answer that sheet with another user, because it was set up anew.
What the device keeps for the old account is not for the new one. When there are
downloads, or changes that the server does not have, `AppModel.signIn` waits
until the listener says what becomes of them:

| The listener | The old account | The new session |
| --- | --- | --- |
| Goes on | Is removed with everything of it | Is kept under an id of its own |
| Cancels | Stays as it is, and the sheet asks for the password again | Is ended on the server |

Without anything to lose, the new account takes the place of the old one at once.

Signing out removes everything the device keeps for the account. It asks first,
also on the sheet for the password. The question says so when there are
downloads, and when the server could not send some of them again. It also says
how many changes the server does not have (`Account.loss`): what cannot be sent
then is lost. If the credential cannot be removed, the account stays signed in
and the app says so. As long as an account signs out, nobody can sign in.

## Places and Pages

`Navigator` knows the place (a tab, or an entry of the sidebar) and the pages
opened on top of it, for each place.

- A narrow window has the places Home, Library, Playlists, and Search. A wide
  one has the sections of the library and every playlist instead. When the
  width changes, the listener stays on the same page.
- The two sets are never there at once, not even hidden: two tabs of one place
  confuse the selection of `TabView`.
- A window without height for a sidebar, which is a large iPhone on its side,
  has the places of a narrow one. Its tab bar shows five at most and puts the
  rest into a list, whose back button stands next to the one of the page.
- With the tabs, the views of the page are new. So `Navigator`, one for each
  window, keeps what the listener did there: the songs being arranged, a change
  on its way, the filters, the column of the favorites and of the radio page, and
  the column, the period, and the chart of the listening page. It ends when the
  page closes, and the next time the page starts anew. What the home page shows
  stays as long as the window.
- Songs that are half arranged outlast their page. The listener may open another
  playlist, or press the tab once more, and find them as they were in the next
  page of the playlist, wherever it opens in the window. Only Done, Cancel, and
  the end of the playlist end that.
- The form with the details of a playlist, the list of genres, the name of a new
  playlist, and the question before deleting one belong to the window. As a part of
  the page, they would close with the views. The list of songs inside a file and
  the picture to share are two of them for the same reason.
- The window cannot show a second sheet. So each of its sheets asks for the
  password itself when the session ends, and the listener goes on there. Now
  Playing covers the window and has its own list of songs and of playlists, and its
  own picture to share. It closes instead, with the sheet above it. So do the
  settings, a sheet of the home page: if they asked, too, the question would close
  with them.
- On an iPad, a page in a window that became wider would take touches only where
  the smaller window was. `fillsTouchArea()` works around this error of UIKit.
- On a Mac, a place that the listener comes back to shows its first page, and
  from then on the system no longer tells `Navigator` which pages are open there.
  So the pages themselves tell `FrontPage` which one is in front.
- A playlist that is gone, wherever it was deleted, has no place any more, and
  its page closes in every window.
- The layout follows the size of the window, not the device.
- The pages with a bar that stays above them (favorites, listening, radio) have a
  small title, because the bar would blur a large one. When the tab bar is above
  the page, the system leaves no room for it, so the bar itself shows the title
  (`pinnedBar`). The tab bar only says "Library".

## Content

- `Loader` holds one answer and `PagedList` a long list. Both load again when
  `Account.version` changes, and what is on the screen stays until the new
  answer is there. An error never takes away what the server said while the app
  ran.
- A page without content shows [what was there last
  time](offline.md#pages-without-the-server) until the server answers. Each
  request says whether its answer is kept for that (`LastContent.swift`, or the
  model of the page).
- When the last request failed, `connectionBanner` says so above the content.
  Which words it has is decided by `ContentNote`: the reason of the failure, or
  that the content is from last time. Of the second one there is no word while
  the answer is on its way. `LoadedView` and `PagedView` have the banner
  already.
- All requests go through `Account.send(_:keptAs:)`. It also tells `Stars` what
  is starred in the answer. The server does not announce a star, so a screen
  asks `Stars` before it trusts its own copy.
- Stars, plays, and positions in episodes are no requests of a screen. They
  [wait for the server](offline.md#changes-for-the-server) on the device, and
  what a screen shows already has them.
- Playing one song of a list queues the list around it, up to 1000 songs.
  Without the server, those that are not downloaded are queued, too, and passed
  over.
- Songs may have to be loaded before they play. The listener's latest choice
  counts: what an earlier one asked for changes nothing when it arrives.
- "Play Similar Songs" plays a song and up to 50 others like it, which the server
  chooses. When the song plays already, or a song inside its file does, it goes on,
  and only what follows is replaced. When there are none, a notice says so. It is
  not offered without the server, nor for an episode. The app does not call it
  radio, because that is what stations are.
- What cannot be done is not offered: a demo server refuses changes, so there
  the app has no stars and no playlist menus. An artist without songs, who only
  presents programs, has nothing to play, to queue, or to add to a playlist: no
  buttons and no number of songs on the page, and no such entries in a menu. A
  menu without an entry is not there.

### Filters

- The server filters and sorts, because a list is loaded page by page.
  `ListFilter` holds the text, the genre, the years, and whether only favorites
  count, and each sort order turns it into a query.
- The text counts when the listener has not typed for 250 ms, everything else at
  once. The list from before stays until the next one is there, so an empty list
  is worded for the query it belongs to (`PagedList.query`).
- A filter ends when its page closes. The order of a list is remembered.
- The genres come from the server, only those with an album or a song for the
  list. When they cannot be loaded, the list works without them.
- Albums and songs can be narrowed down to a decade or to one of its years. The
  server has no list of years, so the app asks for the oldest and the newest and
  offers the decades from one to the other, some of which may be empty. Years
  before 1900 and after 2099 are mistakes in a tag and make no decade. What has no
  year is in none, and artists have no year.
- A list of favorites loads again after every star.
- Artists by name come at once, in groups with a letter index. In another order,
  or with a filter, they are a plain list with pages. `ArtistsModel` changes from
  one to the other when the answer is there.
- What a list is narrowed down to stands above it in words, and the symbol of
  the filter menu changes its shape.

### Home

- The daily and the weekly mix stand above everything else. A mix without songs,
  or one that cannot be loaded, is left out, and the rest of the page does not
  wait for it.
- A mix belongs to the listener's day, or to the week from Monday, in the time
  zone of the device. `KeepsCurrent` asks for the next ones at midnight, and looks
  at the clock again when the app comes back from the background.
- When the next mix cannot be loaded, or the server's clock is behind and it
  answers with the old one, the app asks again after 5 minutes. A mix from a day
  or week that is over is not shown while the next one fails to load or, after
  the start of the app, is on its way.
- In the first 7 days of a month, a card next to the mixes looks back at the month
  before, and opens its report. Without a play in that month, or when it cannot
  be loaded, there is no card, and the mixes do not wait for it.
- The server picks other songs each time it is asked. So the app asks when the
  window opens, when the listener comes back to the page after 30 minutes or
  more, and when the listener wants others. A star, another width, and the
  server's events change nothing.
- Of the picks, only the kinds with songs are offered. Tapping a song plays all
  songs of its kind from there.
- "Try New" says why a song was picked. A reason this version does not know is
  left out.

### Listening

- A period is the last 7, 30, or 90 days, the last 12 months, everything, or a
  month or year of the calendar. Months and years before the first play are not
  offered. The last 12 months begin with the first day of a month.
- Days begin at midnight in the time zone of the device. At midnight, a period
  that ends now moves on.
- What is there stays, dimmed, until the answer for another period arrives. An
  old period is not left standing when the new one cannot be loaded.
- The report and the history load again when the server took a play from this
  device (`AccountSession.progress`). How far the listener is in a song changes
  nothing. The server does not announce plays from elsewhere.
- Only the report knows the first play. So it loads for the history, too, and
  tells whether nothing was played in this period or never.
- A change compares with the period of the same length before. Without plays
  there, there is none to show. It is rounded to whole percents first, so a
  change of 0 has no direction.
- Plays per day count every day of the period until now, also the ones without
  music.
- Tapping one of the top songs plays all of them from there. In the history, it
  plays the one song.
- What is gone from the library keeps the name it had, is dimmed, and leads
  nowhere. A song whose file is missing counts as gone, unless it is downloaded.
- A month or year of the calendar begins with a recap of what the report says.
- In the grid of days and hours, an hour with more plays is darker and larger.
  The colors follow the root of the plays, because one busy hour would make all
  others look alike.
- A tap selects a bar of the chart or an hour of the grid. On the Mac, the
  pointer does it without a click.
- VoiceOver reads the chart, and each day of the grid, as one element that goes
  through its values. The chart can also be heard.
- Connecting Last.fm or ListenBrainz and exporting are in the web app.

### Programs

- The page lists the shows in the server's order, the latest activity first. The
  server leaves their episodes out of the albums and songs.
- A show is the page of its album, wherever it is opened from. Its episodes stand
  in the order of their dates, in groups when they are from several years, and
  the ones without a date come last. If no date tells a month, the album's order
  stays.
- The main button goes on at the first episode that is not played, and never
  shuffles. It waits until the positions are loaded, or could not be.
- Positions are asked for 100 episodes at a time. They load again when the server
  took a new one, and the album does when it took a play
  (`AccountSession.progress`), so the page follows the player.

### Stations

- The app plays the stations of the server. They are added, changed, and deleted
  in the web app.
- A station has a picture drawn from its name. The app does not ask the station,
  or anybody else, for one.
- A homepage opens in the browser, and only when its address is `http` or
  `https`.
- A station with the same id but another address is another stream, so tapping it
  plays it instead of pausing.

### Songs Inside a File

- A song whose file holds several has a button with their number, and an entry in
  its menus. With the accessibility sizes, only the menus have it.
- Tapping one plays all songs of the file from there. One without a title is
  called by its number.

### Search

- The server finds artists, albums, and songs. Playlists are found by name among
  the ones that are loaded, in any case and with or without accents.
- A search that found only a playlist did find something.
- Recent searches stay on the device, in the account's directory, and end with
  the account. A search that found nothing is not kept.

### Playlists

- A playlist can be changed where the account is not read-only and the server
  does not call the playlist `readonly`. Only its page knows that, so only the
  page offers it.
- `PlaylistRow` identifies a row by its song and by how often the song came
  before. The same song can be in a playlist twice.
- "Edit Songs" sends nothing before Done, and then the whole new order. Without
  a change, nothing is sent at all.
- A song removed from its menu disappears at once. Removals go to the server one
  after another, each with the position the song has by then.
- Before the songs change, `PlaylistModel` loads the playlist again. If it is
  not the one the listener saw, nothing is sent: the page shows the latest
  version and says so.
- The form sends only the fields that changed. It stays open when saving fails.
- The sheet that asks for a playlist closes when the server has the songs
  (`PlaylistChoice`). Until then it shows where they go and takes no other choice.
  When that fails, it stays, says that they were not added, and the listener can
  choose again. The name of a new playlist stays, too (`NewPlaylist`).
- That they were not added is also said when the session is over, because the
  sheet of Now Playing is gone then.
- Deleting asks first. The queue plays on.

### Downloads

What a button does is decided by `DownloadControl`, and `Account.perform` and
`Navigator.perform` do it:

| The download of an album, a playlist, or the favorites | The button in the bar | The menus have |
| --- | --- | --- |
| Is not there | Downloads | Download |
| Is on its way | Shows how far, and stops it | Stop, Remove |
| Was stopped | Shows how far, and goes on | Resume, Remove |
| Is complete | Removes it | Remove, and Try Again when a song could not be had |

- Removing asks first and says that the songs stay on the server. When it does not
  have them, or misses the files of some, the question says that they cannot be
  downloaded again (`Account.loss(with:)`). Songs that another download keeps do
  not count.
- A song from its own menu is removed without a question. When this is the last
  copy, the menu says so and has the button one level deeper. The menu is also
  in Now Playing, where the window could not ask.
- Downloading is offered where `canDownload` is true. Without it, what is here
  can still be stopped and removed. A demo server gives no downloads.
- An artist, a mix, a station, and a song inside a file have no download of
  their own.
- The download of the favorites holds the songs with a star, so its button is in
  the column of the songs only.
- A row has a mark for a song that is here, and a small circle for one that is
  coming. Each mark is a view of its own that reads the state of its song, so a
  long list does not draw its rows again while songs arrive.

The section "Downloaded" is there when the account may download, when there are
downloads, and as long as the listener is on it. The page needs no server:

- At the top, it says how far everything is, or why nothing moves. "Try Again"
  is there for the reasons that trying can change; waiting for another network
  is none of them.
- Albums, shows, playlists, and the favorites are one row each, the latest
  first, and open their usual page. Songs that were downloaded one by one stand
  below.
- What the server does not have any more is marked. The usual page of such an
  album or playlist would be empty, so `DownloadedCollectionView` shows it from
  what is on the device.
- When the server only lost some songs of an album or a list, its usual page does
  not have them. They stand on this page by themselves, under "Only on This
  Device" (`Account.songsOnlyHere`).

### Downloads in the Background

On an iPhone and an iPad, a download that the listener asked for goes on when they
leave the app. The system gives a task for that (`BGContinuedProcessingTask`),
shows on the lock screen how far it is, and has a button there to cancel it.
`ContinuedDownloads` decides, and `DownloadTask` in the app passes it on to the
system.

When there is a task:

- Only downloading, going on, and trying again ask for one, wherever the listener
  does it. A download that follows the server or goes on by itself does not: the
  system takes only what somebody started.
- There is one at a time. Another download gives it more to do.
- While they wait for another network, there is none: the listener is told on the
  screen.
- It runs at once or not at all, so the system never starts the app for it. When
  there is none, nothing is said: the app downloads while it is in front or plays
  music, and the next tap asks again. When the system does not answer at all, a
  tap after 10 seconds does.

What it shows:

- "Downloading Music", and which song of how many comes, or that it waits for a
  connection. Anybody can read a lock screen, so there is no name of a song and
  nothing about the server.
- The bar never goes back, and every piece of a file moves it: the system ends a
  task that does not get on. What comes is a part of what is left at that moment
  (`ContinuedProgress`), so songs that are added make the bar slower, not shorter.

| What happens | The task | The downloads |
| --- | --- | --- |
| Everything is here, with its lyrics and covers, or nothing is wanted any more | Ends as done | |
| They wait for room, for a permission, or for the password | Ends | Go on when that is over |
| Nothing came for 60 seconds, because the server or a network that may be used is away | Ends | Go on trying as long as the app runs |
| The account signs out or changes, or gets a new session | Ends | End, or go on with the new session |
| The listener cancels it, or the system takes it back, in the background | Ends as soon as everything is written | [Rest](offline.md#in-the-background) until the listener is back in the app |
| The same while the app is in front | Ends | Go on, because they need no task there |

The system does not tell whether it was the listener who canceled. So the downloads
go on in both cases when the listener opens the app. To stop one for longer, there
is its own button.

A Mac has no such task, and an app without a window goes on there. The system
would slow it down when it makes no sound, so `Wakefulness` tells it about the
work while something is downloaded, and no longer when that waits. The Mac still
goes to sleep.

### Without the Server

- While the player is [offline](playback.md#offline), a song that is not
  downloaded is dimmed in its row and cannot be tapped. Its menu still puts it
  into the queue. `Account.canPlay` decides that, and not whether the content is
  from last time.
- In the queue, what cannot play now is dimmed and can still be tapped.
- A station is dimmed only without a network.
- A play button is disabled when no song of its page can play.
- A song whose file is missing on the server plays when it is downloaded.
- A menu that plays or queues an album, an artist, or a playlist without its
  page asks the server for the songs. When the player is offline or the server
  does not answer, it takes those that are downloaded, or else what the server
  said last time. A refusal is an error, as always. Adding to a playlist needs
  the server.

## Settings

On an iPhone and an iPad, the settings are a sheet of the home page; on a Mac,
they are a window of their own. What the listener chooses stays on the device
and is for every account (`SettingsStore`).

The quality of streams is chosen twice, for Wi-Fi and for cellular networks. As
with [downloads](#downloads), personal hotspots and Low Data Mode count as
cellular, and a Mac asks about hotspots. A device that knows only one choice, from
before there were two, uses it for both. Downloads have the original quality
whatever is chosen.

The section "Downloads" has:

- How much the complete files take.
- Whether downloads may use a cellular network, which is off at first. The
  switch also stands for personal hotspots and for networks in Low Data Mode. A
  Mac has no cellular network of its own, so there it is about hotspots.
- "Remove All Downloads", which asks first. It says when there is music that the
  server could not send again.
- Why nothing can be downloaded, whatever the network is
  (`Account.downloadObstacle`): a demo server, an account without permission, a
  full disk, or a database that cannot be opened. An account without permission
  has no switch, and nothing to remove unless something is here.

"Acknowledgements" shows the licenses of what is part of the app, word for word
and in no other language. A window of settings has no pages, so on a Mac they
are a sheet.

## The Player

| | iPhone and iPad | Mac |
| --- | --- | --- |
| At the bottom | The system's accessory above the tab bar | `PlayerBar`, on every page |
| Now Playing | Covers the screen | Covers the window; Escape closes it |
| Queue and lyrics | In Now Playing | In Now Playing, or in a panel next to the page |

- On the Mac, the bar and the panel belong to each page and not to the stack.
  Around the stack, a page opened on top would be without them.
- A `TabView` does not shrink its pages when a panel needs room, so the window
  gets wider when the panel opens. The bar leaves out the volume, then the
  title and progress, when a page is narrow.
- Now Playing has a dark background in the [colors of the
  cover](#colors-from-covers), so it always uses the dark appearance. The colors
  flow while the music plays and rest where they are in a pause, when the cover
  is a little smaller, too.
- A label under the progress says what is heard, such as "Lossless", and opens
  the details: the format, the bit rate, and what the file has when the server
  converts it. It is about what was loaded, so a new choice in the settings shows
  with the next load. A station has none.
- A program episode has buttons that go back 15 seconds and forward 30, around the
  one that plays, and a menu with the speed. The menu also has shuffle and repeat,
  whose buttons give way to it. Where there is room for one button only, as in the
  accessory, it goes forward 30 seconds.
- The Mac app plays on without a window, and saves before it ends.

### Lyrics

- Every entry of the queue has a view of its own, so the words of one song never
  show up under another.
- Lines with two languages are split by the web app's rules. Chinese characters
  look different in Chinese and Japanese, so each line is marked with its
  language.
- Lyrics and progress stand still in the background. Music plays for hours
  behind a locked screen, and nobody sees them there.

### Pictures to Share

- "Share…" in the menu of a song, and the button in the lyrics, open a sheet that
  makes a picture: the cover with title and artist, or up to six lines of the
  lyrics, with or without their translation. From the lyrics, it starts with the
  line that is sung.
- The app draws the picture itself, in the [colors of the cover](#colors-from-covers)
  and always 1,080 pixels wide, whatever the text size and the appearance of the
  device are. It names neither the server nor the listener, and there is no link: only
  somebody with an account could open one.
- The picture leaves the app only through the system's share sheet, by dragging it,
  or on a Mac with "Copy Picture".
- A song inside a file is shared with its own title. Without lyrics, the sheet has
  only the cover to offer.

### Notices

`NoticeMessage` words what the player and the account have to say, the most
important first.

- What covers a page, such as Now Playing or a sheet, shows notices itself with
  `showsNotices()`.
- `dismissesNotices()` is there once for each window. It reads a notice out for
  VoiceOver and takes it away after a few seconds, which only count while the
  app is in front.
- With the accessibility sizes, a notice has no symbol, and its buttons are below
  the text. On an iPhone on its side they stay next to it: there is no height for
  another row.

### The Keyboard

| Keys | Do |
| --- | --- |
| Space on the Mac, Option-Command-P on an iPad | Play or pause |
| Command and the right or left arrow | The next or the previous song |
| Option-Command and the right or left arrow | 30 seconds forward or 15 back, in an episode |
| Command-F | Opens the search, ready to type |
| Escape on the Mac | Closes Now Playing |

What a Mac does by itself is not enough, so `MenuKeys` looks at a key first:

- A menu gets Command and an arrow before a text field does, where they move the
  cursor. The text field has them.
- SwiftUI brings a menu up to date only when it opens. A command that was not
  available when the app started would have no shortcut until then.
- The sidebar would keep a space to look for a name.

On an iPad, the system's own Find has Command-F in the menu, and a second command
with the same keys is left out there. So the window and Now Playing take these keys
themselves (`opensSearchWithKeys()`), and Search Library stands in the menu without
them.

Now Playing takes the keys when it covers the window. Otherwise they would still
go to the sidebar behind it.

## Text

- English is the base language; Simplified Chinese and Japanese are complete.
  Terms are the web app's.
- The package returns codes and values. `APIError+Text`, `SignInProblem+Text`,
  and `NoticeMessage` word them.
- A text is written in English in the code and gets its translations in the
  string catalog.

## Look

- System components and materials; the accent color is the web app's blue, unless
  a cover gives another one.
- `ProminentFill` is the fill of a prominent button. White text on the accent
  color is hard to read in the dark appearance.
- A section with a title in a `PageList` or in the queue is a `PageSection`. On an
  iPhone and an iPad, its title scrolls away with the rows, and so do the buttons
  next to it. The header of a `Section` would stay at the top without a background,
  on the covers of the rows below, and take their taps. On a Mac, the system gives
  it a background, so there it stays.
- Every size of text works. With the accessibility sizes, headers and rows
  stack, and Now Playing leaves out the title when it shows a panel.
- Every symbol button has a label, and a state is never shown by color alone.
- Motion stops when the listener reduces it.

### The Mascot

The pictures are the web app's and are not drawn over. They are decoration, so
VoiceOver passes them by. Two switches in the settings, kept on the device, turn
the illustrations and the companion off; an iPhone, which has no companion, shows
only the first. Without the illustrations, covers and pages have symbols and
colors.

A picture stands for a missing cover:

- `PlaceholderArt` picks one of three for a song or an album, from the name of
  the album or else the title, with the numbers of the web app's
  `placeholderArt`. Both apps show the same one, and the songs of an album look
  like their album.
- Artists, playlists, and stations have one picture each. A list of stations
  keeps the colors and symbols, which tell the stations apart.
- A cover on its way is a plain surface. The mascot appears when there is no
  cover or it cannot be loaded, and `CoverStore` remembers that, so scrolling
  does not make a cover flicker. It is asked for again when the row comes back
  to the screen and when `Account.version` changes, as it does after a time
  without the server.
- The lock screen shows the same picture as Now Playing. The app gives `AppModel`
  the pictures, and `AppModel` decides which one, if any.
- `CollectionHeader` takes the picture from `placeholderArt` in the environment.

`BlankPage` is the page with nothing to show:

| Page | Pose |
| --- | --- |
| Nothing there yet | `empty` |
| Nothing found, or gone | `lost` |
| No permission | `forbidden` |
| The server cannot be reached, and other errors | `offline` |
| A listening report without plays | `report` |

- The picture gets smaller, and then a symbol, where the page is low. The text
  matters more. With the accessibility sizes, there is only the symbol.
- `roomForMascot` in the environment says how much room there is. Panels and
  small sheets have none and keep their symbols.
- Signing in shows `welcome`, the recap of a month `happy`, and the settings
  `settings`.

The companion stands above the right end of the player, on an iPad and a Mac:

- She sways while something plays, waves when it stops, and falls asleep after 2
  minutes. `Companion` decides that, with the time passed in.
- A click makes her say a line for a few seconds. Her menu hides her, a notice
  says where to find her again, and VoiceOver has both as actions.
- She belongs to the page (`standsCompanion()`), so a panel moves her and sheets
  and Now Playing cover her. A window with the places of a narrow one has none,
  and she leaves while the keyboard is there.
- Only her outline takes clicks. What scrolls on a page ends with a
  `CompanionRoom`, so its end can move out from under her. It is content because
  a scroll view on the Mac passes no clicks on where it has a margin.

### Colors from Covers

With "Immersive Mode", which is on until the listener turns it off, a cover
colors the whole window: the background, the accent color, filled buttons, and
text that is less important. Without it, only Now Playing has the colors of its
cover.

Which cover counts, `WindowColors` decides:

- The album, artist, or playlist in front comes first. On every other page, and
  when that one has no cover, it is the song that plays. Without either, the app
  looks as usual. A placeholder gives no colors.
- While the page in front does not know its cover yet, the colors stay as they
  are, so they change once and not twice. A page that cannot be loaded counts as
  one without a cover of its own.
- Colors glide in 0.6 seconds. When the next cover comes earlier, they go on from
  where they are.

How the colors come about:

- `CoverSeeds` finds the main and the most vivid color in the pixels of a small
  copy of the cover, once for each cover (`CoverSeedsCache`), and not on the main
  thread. It takes a cover that is loaded already. Otherwise it asks for the
  smallest size the app uses, which the mini player needs, too.
- `CoverPalette` makes the colors for the light and the dark appearance. The
  appearance is always the listener's: a dark cover makes no dark app.
- Black or white text, `.quiet` text, and the accent color have a contrast of at
  least 4.5:1 on every part of the background, also where two colors meet and
  below the glow of a cover. Tests hold this for many random covers.
- A cover without color keeps the blue of the app.

In views:

- Text that is less important is `.quiet`, not `.secondary`: the system's gray is
  too faint on a color. Without colors, both are the same.
- What the system makes gray by itself is `.sectionTitle`: the title and the
  footer of a section, and the explanation of a switch. `.quiet` would make it
  gray twice, and too faint without colors.
- A page with a list is a `PageList`, so that the background shows through.
- What stands on glass is `onGlass()`, and symbols in a bar are `inBar()`. Glass
  changes with what lies below it, and the system's own colors change with it.
- What scrolls below the bars at the top disappears under the colors of the page,
  which are drawn there once more (`hidesBelowTheTitle()`). The system's own soft
  edge would make the title white when a dark cover passes below, and leave it so
  on a pale page. On a Mac, the toolbar has a band in the color of the page.
- The button that ends something in a toolbar is `confirmsInCover()`. By itself it
  would stay blue.
- The page of an album, an artist, or a playlist has the glow of its cover at the
  top (`glowsAtTheTop(of:)`), which scrolls with the page. Without a cover of its
  own it has none.
- Menus and sheets look as usual and have only the accent color. The settings are
  the exception: they show the colors.

When the colors give way:

| The listener has | The app |
| --- | --- |
| Increased contrast, or reduced transparency | Looks as usual. Now Playing has one dark color of its cover |
| Reduced motion | Changes colors at once. Nothing flows, and the cover keeps its size |
| Low Power Mode | Does not flow |
| The app in the background, or its window out of sight | Does not flow |

The flowing background is moved by the system's render server, at 30 frames a
second at most, without any work of the app.

## Project Settings

- The bundle identifier is `com.yexca.rainy` on every platform.
- `Config/Local.xcconfig` names the developer's team and is not in the
  repository. Without it, the app runs in the simulator only:

  ```text
  DEVELOPMENT_TEAM = ABCDE12345
  ```

  A bundle identifier belongs to one team, so another team sets
  `PRODUCT_BUNDLE_IDENTIFIER` there, too.
- `App/Info.plist` names the task of the
  [downloads](#downloads-in-the-background) after the bundle identifier, which the
  system demands. `DownloadTask` makes the same name while the app runs, so
  another bundle identifier needs no other change.
- Warnings are errors in Swift code.
- The Mac app is sandboxed and may open connections, nothing else.
- What the system needs to know is in `App/Info.plist`; the reasons are in
  [What the App Brings](architecture.md#what-the-app-brings).
- `App/PrivacyInfo.xcprivacy` tells Apple that the app neither tracks nor
  collects anything, and why it uses the interfaces that need a reason:

  | Interface | Used for | Reason |
  | --- | --- | --- |
  | `UserDefaults` | The settings and the sort orders | `CA92.1` |
  | `systemUptime` | How long something played (`Moment`) | `35F9.1` |
  | Free space on the disk | Whether there is room for another download | `E174.1` |

  Code that uses another interface of Apple's list ("Describing use of required
  reason API") adds it there.
- `App/Settings/grdb-license.txt` is the file `LICENSE` of the version of GRDB
  that the package uses. A new version brings its own.
