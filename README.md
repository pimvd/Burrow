# Burrow

A privacy-first, offline-first iOS app that lets a parent build large, tappable
tiles of music or video for their children. No ads, no tracking — a free
version, and an annual plan or a lifetime purchase that lifts its limits.

- **App Store:** [Burrow on the App Store](https://apps.apple.com/app/id6837952478) (Apple ID `6837952478`)
- **Platform:** iOS 17+, iPhone and iPad, portrait and landscape
- **Bundle identifier:** `com.pvd.burrow`
- **Stack:** SwiftUI, SwiftData (+ CloudKit), Swift Charts, StoreKit 2, MusicKit,
  AVFoundation, WebKit

## Opening the project

```sh
open Burrow.xcodeproj
```

The only third-party dependency is
[ZIPFoundation](https://github.com/weichsel/ZIPFoundation), resolved through
Swift Package Manager when the project is first opened.

Debug builds use `Config/Burrow.storekit` so the purchase flow can be tried
without App Store Connect. The iCloud entitlement in
`Config/Burrow.entitlements` points at `iCloud.com.pvd.burrow`; replace the
container identifier and development team with your own before running on a
device.

## Layout

```
Burrow/
  App/          Entry point, navigation router, parental session state
  Models/       SwiftData models, versioned schema, container factory
  Design/       Colour palette, avatars, calm styling and layout constants
  Games/        The built-in game catalog and the games themselves
  Services/     Playback, store, statistics, export/import, trash, notifications
  ViewModels/   @Observable view models
  Views/
    Child/      Profile picker, Music, Video and Games tabs, grids, now playing
    Parent/     Everything behind the birth-year gate
    Common/     Shared small views
  Resources/    Asset catalog and the String Catalog
Config/         Info.plist, entitlements, StoreKit configuration
```

## How the pieces fit together

**Tiles are single-type.** A tile is either a music playlist (local audio and
Apple Music) or a video playlist (local video and YouTube). The category is
fixed at creation; `Tile.canAdd(sourceType:)` enforces it on every path,
including import.

**Games are code, not content.** `GameCatalog` is a fixed list compiled into
the app, in the shape of `AvatarCatalog`. The only thing stored per child is
which games the parent switched on, in `ChildProfile.enabledGameIDs`. Each game
carries a stable hardcoded UUID and stands in as its own tile in usage rows, so
the statistics screens count game time without knowing games exist. Screen time
needs no special handling either: `ScreenTimeCoordinator` times the whole
session, not individual activities.

Nine games ship today, listed roughly easiest first: Matching Pairs, Which
Shadow? (a picture and a few shadows, chosen for outlines that cannot be
mistaken for each other), Odd One Out (pictures, one of which does not belong,
in levels that close the gap between the two groups), How Many? (count the
pictures, tap the number, up to ten), Copy the Pattern (four pads, a sequence
that grows by one), Maze (a perfect maze, traced with a finger, growing from
three by three to six by six), Tic Tac Toe, Four in a Row and Hangman. Each is a
rules type with no SwiftUI in it — `TicTacToeBoard`, `HangmanRound`,
`MazeBoard` and the rest — beside the view that draws
it, so the rules are tested directly. The two games with an opponent share
`GentleOpponent`, which takes a win when it sees one but only notices the
child's threat half the time; a perfect opponent is one a child can never beat.
No game keeps a score, and none of them can be lost in a way that ends play.

**Everything a parent can change sits behind the gate.** `ParentalGateView` asks
for a birth year and accepts `1900 ... currentYear - 16`. Every failure shows the
same message, so a child cannot learn the rule by trying. The unlock lasts until
the parent leaves the parent area or the app is backgrounded.

**The child interface is deliberately quiet.** Muted palettes, no sound effects,
one `easeInOut` animation shared through `CalmStyle`. The same file holds the
tile grid's measurements — width, corner radius, spacing, padding, title font.
Every child gets that one layout: captions always show and playback always has
its transport buttons.

**Playback never shows a playlist.** `MediaPlaybackService` owns the play order
(honouring shuffle and loop), drives `AVQueuePlayer`, MusicKit and the YouTube
embed, and reports failures upward. A broken YouTube link is skipped silently
for the child while the reason is stored on the media item and badged in the
parent list. YouTube is also the only part of the app that depends on someone
else's permission, so `YouTubeSupportNotice` holds that caveat once and the add
screen, the purchase screen and `website/support.html` all say the same thing:
it works for as long as YouTube allows it, and nothing else rests on it. Items
always start at 0:00; only *which* item was playing is remembered per tile.

**Leaving the app pauses a playlist; it no longer throws it away.** A tile that
may not carry on in the background used to be *stopped*, and because the player
screen is not torn down for a backgrounding, the child came back to the "nothing
to play" state with no way on but backing out of the tile. It is now suspended
instead: `MediaPlaybackService.suspend()` pauses the engines rather than emptying
them, so the entry, the playlist and the position all survive the trip. What
happens on the way back is `BackgroundPlayback.resumption`, which is tested
directly: music starts itself again exactly where it left off, because
`AVQueuePlayer` and Apple Music keep their position, while a video comes back
paused behind the player's one big button — its embed was frozen with the app and
has to be built again, which restarts it at 0:00, and a long picture doing that
unasked and out loud is worse than waiting to be pressed. A session whose screen
time ran out, or a playlist that had already failed its way to the end, is not
handed back at all. The rebuild rides on the existing `playToken`, the same
mechanism that lets a repeat restart an embed.

**A video shows how far it is.** `VideoProgressBar` sits above the transport row
whenever a picture is playing: a bar for the child, with the elapsed and total
time beside it. It cannot be dragged, and in landscape it comes and goes with the
other controls. Local video is read from the player; the YouTube embed reports
its own position.

**A video can be locked against touches.** A padlock sits in the player's header
whenever a picture is playing. One tap and the player stops answering touches at
all: the close button, the transport row and the picture itself all go quiet, so
a child can hold the device, or pat it, without pausing the video or ending up
somewhere else — and a tap can no longer reach the system video controls or the
YouTube embed underneath. The way out is a three second press and hold on the
padlock in the corner, which no palm and no run of excited taps ever completes,
and which needs no keyboard, so a parent can do it with the device still in the
child's hands. `TouchLock` holds the rules and is tested directly. It is
deliberately *not* the birth-year gate: that one guards what a parent changes,
and asking for a keyboard over a running video would be the wrong shape. The
lock also outlasts the video — a playlist that runs out leaves it closed, so
waiting for the end is not a way out of it. The name keeps it apart from
`lockScreenPlaybackEnabled`, which is about iOS's own lock screen.

**Statistics come from two kinds of rows.** `UsageRecorder` writes an *open
marker* (no media item, zero duration) each time a tile is opened, and a *play
row* per entry with its real seconds. Because the two never overlap,
`StatisticsService` can sum durations and count openings without double
counting.

**The freemium limits live in one place.** `ProGate` answers every "may I add one
more?", taking a single `hasFullAccess` flag, so no screen has to know how the
parent paid. `Entitlement` decides that flag from what StoreKit 2 reports, with
no storage and no clock of its own so it can be tested directly: lifetime access
(`com.pvd.burrow.pro`, the same product that was "Burrow Full" up to 1.1, so
earlier buyers keep it with nothing migrated) beats the annual subscription
(`com.pvd.burrow.yearly`, whose 14-day free trial is Apple's introductory offer),
which beats the free trial item sold up to 1.1 (`com.pvd.burrow.trial`, no
longer offered; `Trial` keeps its rules so a running one ends on its own date).
`StoreManager` reads `Transaction.currentEntitlements` — verified, unrevoked,
offline-capable, Family Sharing included — at launch, whenever the app comes
forward and after every transaction, and listens to `Transaction.updates` for
renewals, refunds and Ask to Buy approvals. Nothing about a purchase is stored by
the app itself. `Config/Burrow.storekit` mirrors the products for running in the
simulator, where the purchase flows (trial, renewal, expiry, refund, Ask to Buy)
can be tried from Xcode's Debug → StoreKit menu.

**The rating request waits a week.** `ReviewPrompt` asks for an App Store rating
only in the parent area (behind the parental gate), once Burrow has been in use
for seven days, and at most once per version; iOS decides whether it shows.

**A playlist can travel as a link.** `PlaylistLink` reads and writes a
magnet-style `burrow://playlist?name=…&type=music&item=yt:<id>:<title>&item=am:<id>`
link that carries the whole playlist in itself — no server is involved. Only
YouTube (`yt`) and Apple Music (`am`) items can travel; files from the device stay
behind. The tile editor shares one, and opening one goes through the parental gate
to `PlaylistLinkImportView`, which adds nothing until the parent picks a profile and
confirms. Several playlists can travel together as
`burrow://playlists?playlist=<query>&playlist=<query>`, each value one playlist
link's query escaped once more: the website's playlist pages let a parent tick
several and add them in one go, and the import screen lists them with a switch
each and adds one tile per playlist. The free limits apply as they do everywhere
else; when the tiles run out part way, the ones that fit are added and the
parent is told why the rest is not.

**YouTube is searched on YouTube itself.** `YouTubeBrowserView`, under *Add item*
→ *Search YouTube*, shows YouTube's mobile site in a web view with a bar
underneath. Burrow never calls the YouTube Data API — whose free quota covers
about a hundred searches a day for all users together — so there is no key, no
quota and no server. It reads only the page's address (`YouTubePage`): on a
video the parent can select it, on a playlist page select all of it, which reads
that playlist's links from the page. Each pick is checked against YouTube's
public oEmbed endpoint (`YouTubeOEmbed`) for its title and for whether it may be
embedded, and the ones that may not are dropped. The browser cannot leave
YouTube (`YouTubeBrowsing.mayOpen`), keeps its own cookies apart from the child's
player, and lives behind the parental gate like the rest of the parent area.

**Deleting is reversible for 14 days.** `TrashService` soft-deletes tiles and
purges expired ones on launch, taking their media files, their usage rows and
any sharing references with them.
A tile whose profile was deleted is restored to a profile the parent picks, and
one that ended up without a profile is listed in the trash screen too.

**An unopened store is not an empty one.** When neither the synced nor the local
store opens, the app shows `StoreUnavailableView` and tries again whenever it
comes forward, rather than looking like a fresh install.

**CloudKit conflicts are surfaced, not merged silently.** Every model carries a
`lastModified` stamp. Editors snapshot it when they open and compare on save; if
another device changed the record in the meantime the parent chooses between
keeping their own version and keeping the other one.

## Notes on the data model

The models follow CloudKit's requirements for a mirrored store: every property
has a default value or is optional, relationships are optional and have an
inverse, and there are no uniqueness constraints. Two deliberate naming choices:

- `Tile.isTrashed` rather than `isDeleted`, because `PersistentModel` already
  vends an `isDeleted` property.
- `Tile.categoryRawValue` / `MediaItem.typeRawValue` are stored as strings with
  typed `category` / `type` accessors, keeping the CloudKit schema plain.

## Building from the command line

```sh
xcodebuild build \
  -project Burrow.xcodeproj \
  -scheme Burrow \
  -destination 'generic/platform=iOS Simulator'
```

Tests use the same scheme, but need a booted simulator rather than a generic
destination:

```sh
xcodebuild test \
  -project Burrow.xcodeproj \
  -scheme Burrow \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Both commands run in CI on every push (`.github/workflows/build.yml`), where
the simulator is looked up with `simctl` rather than named.

## Localization

`Burrow/Resources/Localizable.xcstrings` holds every user-facing string in
English (source), Dutch, German, French and Spanish. Adding a language means
adding it to the catalog and to `knownRegions` in the project file; nothing in
the code changes.

A parent picks Burrow's language in the Settings app (Settings → Burrow →
Language), as with any iOS app; parent settings has a *Language* row that goes
there. iOS only shows that option once the device has more than one preferred
language under General → Language & Region.

## Releasing

`APP_STORE_RELEASE.md`: the Screenshots, Release to TestFlight and Website
workflows, the secrets they need, and the one-time App Store Connect setup.
The screenshots run the real app on made-up data, through
`Burrow/App/ScreenshotMode.swift`.
