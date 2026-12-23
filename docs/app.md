# The App

One target, `Rainy`, for iPhone, iPad, and Mac. It holds views and the text
for people. What a screen knows and decides is in `RainyScreens`, a module of
the package, where it is tested without a screen.

## Where Things Are

| Place | Holds |
| --- | --- |
| `App/Shell` | The window, its places and pages, the menu bar, starting and ending |
| `App/SignIn`, `Home`, `Library`, `Playlists`, `Search`, `Settings` | One folder for each part of the app |
| `App/Player` | The player at the bottom, Now Playing, queue, and lyrics |
| `App/Shared` | What several parts use: covers, rows, headers, placeholders, error texts |
| `App/Localizable.xcstrings`, `App/InfoPlist.xcstrings` | All texts |
| `Config` | Every build setting; the project file has none of its own |
| `RainyScreens/App` | `AppModel` (is somebody signed in), `Account` (what screens see of the account), signing in |
| `RainyScreens/Content` | Loading, long lists, search, stars |
| `RainyScreens/Library`, `RainyScreens/Player` | Places and pages, sort orders, lyrics |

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
- The layout follows the size of the window, not the device.

## Content

- `Loader` holds one answer and `PagedList` a long list. Both load again when
  `Account.version` changes, and what is on the screen stays until the new
  answer is there. An error never takes content away.
- All requests go through `Account.send(_:)`. It also tells `Stars` what is
  starred in the answer. The server does not announce a star, so a screen asks
  `Stars` before it trusts its own copy.
- Playing one song of a list queues the list around it, up to 1000 songs.
- Songs may have to be loaded before they play. The listener's latest choice
  counts: what an earlier one asked for changes nothing when it arrives.
- What cannot be done is not offered: a demo server refuses changes, so there
  the app has no stars and no playlist menus.
- Recent searches stay on the device, in the account's directory, and end with
  the account. A search that found nothing is not kept.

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
