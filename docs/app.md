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
| `App/Player` | The player at the bottom, Now Playing, queue, and lyrics |
| `App/Shared` | What several parts use: covers, rows, headers, placeholders, error texts |
| `App/Localizable.xcstrings`, `App/InfoPlist.xcstrings` | All texts |
| `Config` | Every build setting; the project file has none of its own |
| `RainyScreens/App` | `AppModel` (is somebody signed in), `Account` (what screens see of the account), signing in |
| `RainyScreens/Content` | Loading, long lists, search, stars, days and months |
| `RainyScreens/Home`, `RainyScreens/Radio` | Mixes, picked songs, and the recap of the month before; shows and stations |
| `RainyScreens/Listening` | Periods, the listening report, and the history |
| `RainyScreens/Library`, `RainyScreens/Player` | Places and pages, sort orders and filters, songs inside a file, lyrics |
| `RainyScreens/Playlists` | Changing a playlist |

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

Signing out removes everything the device keeps for the account. If the
credential cannot be removed, the account stays signed in and the app says so.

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
  the page, they would close with the views. The list of songs inside a file is one
  of them for the same reason.
- The window cannot show a second sheet. So each of its sheets asks for the
  password itself when the session ends, and the listener goes on there. Now
  Playing covers the window and has its own list of songs and of playlists. It
  closes instead, with the sheet above it. So do the settings, a sheet of the home
  page: if they asked, too, the question would close with them.
- On an iPad, a page in a window that became wider would take touches only where
  the smaller window was. `fillsTouchArea()` works around this error of UIKit.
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
  answer is there. An error never takes content away.
- All requests go through `Account.send(_:)`. It also tells `Stars` what is
  starred in the answer. The server does not announce a star, so a screen asks
  `Stars` before it trusts its own copy.
- Stars, plays, and positions in episodes are no requests of a screen. They
  [wait for the server](offline.md#changes-for-the-server) on the device, and
  what a screen shows already has them.
- Playing one song of a list queues the list around it, up to 1000 songs.
- Songs may have to be loaded before they play. The listener's latest choice
  counts: what an earlier one asked for changes nothing when it arrives.
- What cannot be done is not offered: a demo server refuses changes, so there
  the app has no stars and no playlist menus. An artist without songs, who only
  presents programs, has nothing to play, to queue, or to add to a playlist: no
  buttons and no number of songs on the page, and no such entries in a menu. A
  menu without an entry is not there.

### Filters

- The server filters and sorts, because a list is loaded page by page.
  `ListFilter` holds the text, the genre, and whether only favorites count, and
  each sort order turns it into a query.
- The text counts when the listener has not typed for 250 ms, everything else at
  once. The list from before stays until the next one is there, so an empty list
  is worded for the query it belongs to (`PagedList.query`).
- A filter ends when its page closes. The order of a list is remembered.
- The genres come from the server, only those with an album or a song for the
  list. When they cannot be loaded, the list works without them.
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
  or week that is over is not shown while the next one fails to load.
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
  nowhere. A song whose file is missing counts as gone.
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
- Now Playing has a dark background made from the cover, so it always uses the
  dark appearance.
- The Mac app plays on without a window, and saves before it ends.

### Lyrics

- Every entry of the queue has a view of its own, so the words of one song never
  show up under another.
- Lines with two languages are split by the web app's rules. Chinese characters
  look different in Chinese and Japanese, so each line is marked with its
  language.
- Lyrics and progress stand still in the background. Music plays for hours
  behind a locked screen, and nobody sees them there.

### Notices

`NoticeMessage` words what the player and the account have to say, the most
important first.

- What covers a page, such as Now Playing or a sheet, shows notices itself with
  `showsNotices()`.
- `dismissesNotices()` is there once for each window. It reads a notice out for
  VoiceOver and takes it away after a few seconds, which only count while the
  app is in front.

### The Keyboard

| Keys | Do |
| --- | --- |
| Space on the Mac, Option-Command-P on an iPad | Play or pause |
| Command and the right or left arrow | The next or the previous song |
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

- System components and materials; the accent color is the web app's blue.
- `ProminentFill` is the fill of a prominent button. White text on the accent
  color is hard to read in the dark appearance.
- Every size of text works. With the accessibility sizes, headers and rows
  stack, and Now Playing leaves out the title when it shows a panel.
- Every symbol button has a label, and a state is never shown by color alone.
- Motion stops when the listener reduces it.

## Project Settings

- The bundle identifier is `com.yexca.rainy` on every platform.
- `Config/Local.xcconfig` names the developer's team and is not in the
  repository. Without it, the app runs in the simulator only:

  ```text
  DEVELOPMENT_TEAM = ABCDE12345
  ```

  A bundle identifier belongs to one team, so another team sets
  `PRODUCT_BUNDLE_IDENTIFIER` there, too.
- Warnings are errors in Swift code.
- The Mac app is sandboxed and may open connections, nothing else.
- What the system needs to know is in `App/Info.plist`; the reasons are in
  [What the App Brings](architecture.md#what-the-app-brings).
