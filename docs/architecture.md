# Architecture

Mudlet for iOS runs in one process. The engine, libmudlet with Qt as on Android, runs in the app itself, on a
thread of its own, and the Swift app talks to it through direct calls: there is no socket and no JSON between them, as there is
on Android, where the system can freeze the UI's process but not the engine's.

| Where | What |
|---|---|
| `App/` | The Xcode app: SwiftUI screens, the console renderer, settings and the profiles' passwords. Its section here comes with it. |
| `Packages/MudletCore/` | A SwiftPM package that builds and tests on Linux and macOS: the contract between the app and the engine (`MudletCore`), the fake engine (`MudletCoreTesting`), the input line's suggestions (`MudletSuggest`), and the other logic that needs neither (the parts of Android's `:protocol` not tied to the wire, as they are ported). |
| `Engine/` | libmudlet and Qt for iOS, and the C++ side of the bridge that implements the contract. Its section here comes with it. |

```
App (SwiftUI) ── codes against ──> MudletCore's IEngineControl, IEngine
      ^                                     ^
      | implements IEngineHost, IFrontend   | implemented by
      |                                     |
      └──────── called back by ──────── Engine (Swift over C++ interop -> native/api -> libmudlet)
```

Tests and SwiftUI previews put `MudletCoreTesting`'s `FakeEngineControl` and `FakeEngine` where the engine goes.

`Packages/MudletCore` declares the app's deployment target, iOS 18, and macOS 15, where its tests run besides Linux.

## The contract

`Packages/MudletCore/Sources/MudletCore` mirrors Android's `native/api` ([Mudlet/android](https://github.com/Mudlet/android/tree/main/native/api)),
the boundary between a host and libmudlet:

- `IEngineControl`: the whole engine, its profiles and the app's state. The app holds one.
- `IEngineHost`: what the engine tells the app of its profiles opening and closing, the clipboard, file picking, web
  pages and speech. The app implements it.
- `IEngine`: one open profile's session, which `IEngineHost.profileOpened` hands the app.
- `IFrontend`: what one profile shows: lines, statuses, windows, maps. The app returns one from `profileOpened`.

The structs of `IFrontend.h`, `IEngine.h`, `Link.h` and `Profile.h` are Swift value types of the same names and
fields, `Sendable` and `Hashable`. A port of Android's code that reads them stays mechanical. Where Swift differs:

- **Threads.** The four protocols are `@MainActor`: the app calls the engine and is called back on the main thread.
  Qt's event loop runs on the engine's own thread ("The engine's thread" below), so the bridge carries each call
  across: to the engine's thread for `IEngineControl` and `IEngine`, and to the main actor for `IEngineHost` and
  `IFrontend`.
- **Refusals.** The C++ returns why it did not do something, as a `QString` that is empty once done or the `QString`
  side of a `std::variant`. Swift throws it as `EngineRefusal` (typed throws), and returns the other side.
  `EngineRefusal.check(_:)` turns the C++ form into a throw for the bridge.
- **Out parameters** are return values: `IEngine.link(window:id:)` returns the `Link`, `setTextBoxText` the text the
  box then holds, `setSettings` the keys it refused, with why.
- **Nested types.** Swift protocols cannot nest types, so `IEngine::Proxy`, `RoomEdit`, `KeyPress`, `MapTarget`,
  `ScriptItemKind`, the script search's and the variables' types, `LuaProblem` and `IEngineHost::ProfileState` are
  top-level under the same names. `IEngine`'s constants are `EngineLimits`'.
- **Qt's types.** `QString` is `String`, `QStringList` `[String]`, `QByteArray` `Data`, `QRect`, `QSize` and
  `QPointF` the package's `Rect`, `Size` and `Point` (whole pixels for the first two, as Qt's), a `QVariant` in a
  `QVariantMap` `Variant`, `QDateTime` an optional `Date`, `std::optional` an optional, `qint64` `Int64`, `quint16`
  `Int`. `ColorRun`'s attribute bits and `Link.styles` are the `TextAttributes` option set over the same bits.
  Positions in a line's text (`ColorRun.start`, `.length`) count UTF-16 code units, as `QString`'s do.
- **Names Swift reserves or SwiftUI takes.** `PointerEvent::Type` is `PointerEvent.Kind`, its field `kind`. `Link` is
  `ConsoleLink` and `IEngine::KeyPress` is `KeyPressResult`, as SwiftUI has a `Link` and a `KeyPress`, and a file
  that imports both would have to qualify every use.
- **Argument labels** follow the C++ parameter names, the first one left unlabelled where the method's name says it
  (`send(_:)`, `line(_:runs:isPrompt:time:lineId:)`).

What `IEngine` and `IFrontend` do is described where the C++ declares them, and in Android's
[`docs/protocol.md`](https://github.com/Mudlet/android/blob/main/docs/protocol.md), whose messages they mirror;
the status keys `IFrontend.status` carries are its "Status keys".

## The fake engine

`MudletCoreTesting` is a product of its own, for the app's previews and UI tests and the package's tests, never the
shipped app:

- `FakeEngineControl` keeps profiles in memory and opens each as a `FakeEngine`, telling its `IEngineHost` as the
  engine would: `profileOpened` with `starting`, then `loaded`, then a connect if asked.
- `FakeEngine` plays a `FakeGame` to its frontend, synchronously: a greeting on `connectTo`, a login that hides input
  for the password, an answer to each command (echoed in Mudlet's command colour), lines into script windows, a
  button bar whose buttons send their names, and a game that closes the connection. `FakeGame.demo` has one of each.
  What it does not model throws an `EngineRefusal` naming the call.
- `FakeText` builds a line and its `ColorRun`s from coloured parts.
- `RecordingFrontend` and `RecordingEngineHost` keep every call for a test to read back.

## The engine

`Engine/` is Mudlet's own core, libmudlet, behind the same boundary as on Android: `Engine/api/` (`IEngine`,
`IFrontend`, `IEngineControl`, `IEngineHost`) and the engine host in `Engine/host/`, which runs libmudlet's
`THeadlessSession`s for the profiles. `api/` and the host's `MudletEngine`, `MudletProfile`, `ProfileStore`,
`SessionStore` and `MapPng` are Mudlet/android's `native/api/` and `native/enginehost/`, copied at the commit in
`Engine/SOURCE`, with what iOS changes behind `#ifdef Q_OS_IOS`. Android's `SocketBridge`, `ControlBridge`, `LineJson`
and the engine's `main()` are left out: there is no second process to talk to, so no socket and no JSON. libmudlet
itself is built by `scripts/build-libmudlet.sh` ("Building the engine" in `CONTRIBUTING.md`).

### The engine's thread

iOS gives an app one process, and UIKit (SwiftUI with it) its main thread, whose run loop UIKit runs. The engine runs
in that process on a thread of its own, `EngineThread`:

- The thread makes a `QGuiApplication` with the `offscreen` platform (`-platform offscreen`) and runs its event loop
  with `exec()`. The engine's sockets, timers, Lua and saves all run there. UIKit's main thread never runs Qt, so a
  script busy for a second stalls the game's text, not the app's scrolling or typing, as the engine's process does
  on Android.
- Work goes to the engine with `EngineThread::post()` (queued, in order) or `call()` (waits for it to return). Every
  `IEngineControl` and `IEngine` call is made on Qt's thread, and every `IEngineHost` and `IFrontend` call arrives on
  it.
- Destroying the `EngineThread` quits the event loop, then destroys what it set up, the `MudletEngine`, on Qt's thread,
  which saves the open profiles, running an event loop of its own, before the `QGuiApplication` goes.

`Engine/tests/` proves it: `EngineSmoke.app` is a UIKit app whose main thread runs UIKit's run loop while the engine,
on its own thread, opens a profile against Mudlet/android's fake game (`fake_telnet.py`), shows its coloured banner,
sends a command and closes; a timer on the main run loop must tick throughout. CI runs it on the simulator
(`engine.yml`); the same test runs as a plain program on Linux. Both fail when the engine is broken: with
`MudletProfile::send()` sending nothing, the game's answer never comes and the run fails.

Why not Qt on the main thread: Qt's iOS platform takes over the program's `main()` for its own `UIApplicationMain`
(`qt_main_wrapper`), which a SwiftUI app cannot give it, and serving UIKit's run loop from Qt without that platform
takes Qt's private `QEventDispatcherCoreFoundation`. And Lua on the main thread would stall the app with the game.

### Qt internals relied on

- **Qt's main thread is the first thread that makes Qt's thread data**, a `QObject` or anything that has one
  (`QThreadData::current()`), not the process's main thread. `EngineThread` must be the first: nothing in the app may
  make a `QObject` before it starts, or Qt takes UIKit's thread for its own and the application made on the engine's
  thread belongs to neither. Plain values (`QString`, `QList`) carry no thread data and are safe on any thread.
- **`QGuiApplication` off the process's main thread** works with a platform that needs no UIKit. Qt prints
  "WARNING: QApplication was not created in the main() thread." as it starts, and goes on: the warning is expected,
  not a fault. The `offscreen` platform brings
  Qt's generic Unix event dispatcher, whose `exec()` polls the engine's sockets and timers on whichever thread runs it.
- **Static plugins.** Qt for iOS is static, so `EngineThread.cpp` imports the platform with
  `Q_IMPORT_PLUGIN(QOffscreenIntegrationPlugin)`, as an Xcode app links the engine without Qt's CMake to import it.
  A program CMake links (`mudlet_engine_target()` in `Engine/CMakeLists.txt`) sets `qt_no_entrypoint` and
  `QT_DEFAULT_PLUGINS 0`: otherwise Qt's CMake links its iOS platform and `Qt6::EntryPointPrivate`, whose
  `-Wl,-e,_qt_main_wrapper` takes the program's `main()` for Qt's own `UIApplicationMain`. `scripts/build-engine.sh`
  fails if `EngineSmoke.app` carries Qt's iOS platform.
  The offscreen platform is the only plugin linked so far. Each other one the engine uses must be imported the same
  way, or that part of Qt finds no backend: TLS (`QSecureTransportBackend`), image formats, Qt Multimedia's for sound
  and Qt TextToSpeech's.
- **TLS** is Qt for iOS's Secure Transport backend (`plugins/tls`), built into Qt; Android needs OpenSSL as Qt for
  Android has none.

### The engine's files

The engine keeps, as on Android, under `QStandardPaths::AppDataLocation` in the app's container:
`mudlet/` (`MUDLET_CONFIG_DIR`: the profiles and `Mudlet.ini`), `engine-session.json` (`MUDLET_ENGINE_STATE`: what a
restart brings back) and `engine-stopped` (`MUDLET_ENGINE_STOPPED`), and QtKeychain's passwords in the iOS keychain.
They are the player's data ("Stored names" in `docs/ai-instructions.md`).

## The script library's logic

`Packages/MudletCore/Sources/MudletCore/Scripts` is what the script editor, the Variables view and the error console
do apart from their screens, ported from Android's `ui/scripts/`, `ScriptItemsClient`, `VariablesClient` and
`ErrorConsoleClient` (Android's `docs/architecture.md`, "The script library" and "The error console"):

- `ScriptItem` is all of an item's fields as typed values: `ScriptItem(kind:fields:)` reads what `IEngine.scriptItem`
  gives, and `fields` is what `editScriptItem` saves, by THeadlessSession's names (Android's `docs/protocol.md`,
  `scriptItem`). A highlight's colours are `0xRRGGBB`, `#rrggbb` to the engine.
- `ScriptTree.swift` has the library's rules: what a row says (`rowStatus`), what is gone into as a folder
  (`holdsItems`), what can be added where (`ScriptAdds`: the buttons' top level and a package's folder take toolbars
  only, an item that is no folder takes nothing), where an item can move (`moveTargets`), which part of a toolbar a
  button item is (`buttonPart`), the search over names and summaries joined with the engine's (`searchScripts`), and
  the item page's edits: patterns, colour patterns, Match all, a timer's four fields, the keys a binding takes.
- `LuaEditing` is the Lua field's edits: a new line indented as the one above it and a step deeper under one that
  opens a block, snippets, completing Mudlet's functions, and finding a line. Positions count UTF-16 units.
- `ScriptLibrary` keeps each kind's list, the items opened and the player's drafts of them. The engine answers each
  call at once, so there is nothing pending as on Android, where every request waits on the socket. Apply checks the
  Lua with `checkLua` and saves it whether or not it compiles, as the desktop's save does, and the problem shows
  until the code changes; Undo of an apply, and of a delete, which hides the item until `commitDelete`, are
  `ScriptNotice`s for the screen to offer one at a time.
- `LuaVariables` reads the Variables view's tables as they open, and `rows(query:)` lays them out. The engine gives a
  table's members all at once, so "Show more" pages them here, 500 at a time, as Android's engine does.
- `TriggerFromLine` makes a trigger's pattern from a line of the game's text, each word fixed, captured or optional:
  a substring or an exact match while every word is fixed, else a Perl regex of only what PCRE and ICU read alike,
  which `captures(_:)` tries here, as Mudlet will. `ScriptLibrary.addTrigger(name:pattern:)` makes it and saves its
  pattern at once, so it runs.
- `ErrorConsole` keeps the entries within the engine's caps, as the app's `IFrontend` passes on new ones, and counts
  the errors not yet seen for the library's badge.

`Scripts/Windows` is the script windows' logic the game screen draws them by, from Android's `:protocol`
`ScriptWindows.kt`, `Gauge.kt`, `LabelLink.kt` and `PackageUi.kt`: `ScriptWindows` holds what `IFrontend.windows` and
`mainArea` last gave, whole each time, with an MXP frame's tab title, a console's command line and the Geyser gauges
among the labels (`Gauge`, read from its labels' sizes for VoiceOver where Mudlet gives no accessible value).
`LabelLink` says who follows a label's link: the browser for a web link, else the engine. `drawn(shownAnyway:largeWindow:)`
leaves out the windows and borders of packages that do not declare an interface fitting a phone (Android's
`docs/architecture.md`, "Packages' interfaces on a phone"), which scripts still see as drawn; `compactMainWindow` is
Mudlet's size class that decides it. `WindowLayout.of(_:_:)` places the console and the windows in the game area's
points (Android's `WindowLayout.kt`): fitted, the main window's area scaled as on the desktop, docks beside it;
stacked, the top and bottom borders above and below a console as wide as the screen and the sides' consoles and maps
as pages; with what to tell Mudlet (`mainWindowSize`, `placements`, `device`) as though every window were drawn.
`CharWidth` narrows Mudlet's character width down from the grids `mainArea` gives, which sets the scale. Unlike
Android's, a scroll box's content is not capped: SwiftUI has no limit like Compose's `Constraints`.
`ScriptWindowsSession` is the game screen's model of them (Android's `ScriptWindowsClient`): the app's `IFrontend`
passes on `windows`, `windowText`, `mainArea`, `windowCommandLine`, `buttonBars`, `commands` and `keyBindings`, and the
screen calls it for what the player does: the main window's size and device and the user windows' places, sent only
when they change; text boxes' typing, sent before anything that may run a script; label links (the browser for a web
link); buttons and commands; images, kept for the labels that show them. The packages the player shows anyway are
kept for each profile by `PackageInterfacePreferences`.

`Scripts/Packages` is the package manager's logic (Android's `PackagesClient`, `PackageRepositoryClient` and
`data/PackageRepository.kt`): `PackageManager` lists, installs (a file, or a repository download replacing the
installed one) and removes the profile's packages over `IEngine`, the app's `IFrontend` passing on `packagesChanged`
and `packageInstalled`; `PackageRepositoryBrowser` reads Mudlet's repository index `mpkg.packages.json` from the
profile's folder, where desktop and the mpkg package keep it, downloads it when there is none or on Refresh, and keeps
a download only when it is a JSON object with a `packages` array. An installed package is the repository's when its
name and author match, as desktop's `matchesRepositoryPackage`, and has an update when the repository's version is
later as `QVersionNumber` compares them. `PackageRepository.https` fetches over HTTPS only from
`raw.githubusercontent.com` and `github.com`, each redirect checked before it is followed, with no cache or cookies,
the User-Agent `Mudlet` and `Accept-Language: *`, within desktop's timeouts and a size cap; tests give the browser a
fake fetch, so they never reach GitHub.

`MudletCoreTesting`'s `FakeScripts` is a profile's items and variables for the fake engine: it adds, edits, switches,
moves, deletes and searches them as THeadlessSession does, as far as the library tells the difference, and
`luaCheck` says what `checkLua` finds.

## Qt and the oldest iOS

The app's deployment target is the highest of Xcode's floor and Qt's (`docs/ai-instructions.md`), and Qt's is the
higher. Each Qt's iOS page (`doc.qt.io/qt-6.<n>/ios.html`, "Supported Configurations") gives its floor:

| Qt | Oldest iOS | Devices that adds over iOS 18 | Open-source releases |
|---|---|---|---|
| 6.12, Android's | 18 | none | current |
| 6.10, 6.11 | 17 | none: iOS 17 and 18 run on the same iPhones (XS, XR and later) | 6.11.3 is the newest |
| 6.8 LTS, 6.9 | 16 | iPhone 8, 8 Plus and X | 6.8.3 is the last; later 6.8 releases are for Qt's commercial licensees |
| 6.5 LTS | 14 | more | none Mudlet can use: it needs Qt 6.8.2 or later (`find_package(Qt6 6.8.2)`) |

Every one of them builds its simulator libraries for x86_64 alone.

Would the engine build with an older Qt? Mudlet's `development` (6c9a182) with the patch carried in
`scripts/mudlet-patches/`, and the engine host and its smoke test from Mudlet/ios#13, built and passed against
Qt 6.8.3 on Linux, as they do against 6.12.0. Qt for iOS 6.8.3 itself has not been tried: what differs between Qt's
platforms, as its fonts and its TLS backend, would only show there. Mudlet's own CI builds the core with 6.11.3.

**What staying on Android's Qt 6.12 keeps:**

- One Qt for both apps: the same engine behaviour, text measuring included, and the patches in
  `scripts/mudlet-patches/`, copied from Android, tested against the Qt they run on. A difference between the apps is
  then the app's, never Qt's.
- Qt's fixes: 6.12 gets open-source patch releases, and the next Qt after it. 6.8.3 gets none any more; its fixes,
  TLS's among them, go to commercial licensees only.
- Mudlet's floor: Mudlet raises its minimum Qt over time, and 6.8.2 is already its lowest.
- Nothing ties the iOS engine to 6.12 by private API: Android's engine uses Qt's private API (`AndroidServiceSetup`),
  the iOS engine none, so a different Qt here costs no rewrite, only the build scripts' versions, the CI caches
  (keyed on the scripts, so rebuilt once) and the PCRE2 that Qt bundles (`scripts/build-mudlet-deps.sh`).

**What an older Qt would give:** Qt 6.10 or 6.11 gives no device that iOS 18 does not reach, only players who have
not updated. Qt 6.8.3 adds the iPhone 8, 8 Plus and X (2017), for a Qt with no more open-source fixes and a split
from Android's engine. The engine stays on 6.12 until the user decides otherwise.

## Notifications

`Packages/MudletCore/Sources/MudletCore/Profiles/GameNotices.swift` decides the "new game text" notifications, as
Android's `GameNotices` does: while the app is away, a game that asks for the player (Mudlet's "Notify on new data", a
script's `alert()`, the game's bell, each an `IFrontend.attention`) gets one notification, which then follows its
unread count, with its newest line only when the player allows game text on notifications; coming back takes them all
away. A script's `showNotification()` (`IFrontend.notify`) is a tell. `GameNotificationNames` has the categories,
Android's channels' ids, and the identifiers, which iOS keeps.

## Command suggestions

`MudletSuggest` is Android's `:suggest`, ported whole: what it ranks, how, and how the app's session around it loads,
learns, answers and saves are in Android's
[architecture.md, "Command suggestions"](https://github.com/Mudlet/android/blob/main/docs/architecture.md#command-suggestions),
which holds here too. The port keeps Android's behaviour where a player could see it:

- Positions and lengths count UTF-16 units, as Kotlin's strings do: `suggest(_:cursor:limit:)`'s cursor, a
  `Suggestion`'s cursor, the longest command (256). A SwiftUI text field's selection converts with
  `String.utf16`.
- Characters are classed as Kotlin's `Char` and Android's (ICU's) regular expressions class them (`TextUnits`), so a
  game line gives the same key and the same words on either. `ObserveLineTests` holds this to `NSRegularExpression`,
  which is ICU's.
- The saved files are Android's: the same names (`SuggestFile.forProfile`, `pinsForProfile`) and formats
  (`SuggestCodec`, `PinnedCommands`), so a profile's files can move between them. A file's history lines are in the
  order first sent, where Android's are in its hash map's; a reader takes them in any order.
- `SuggestionSession` and `PinnedCommands` run on a `Worker`, `QueueWorker` in the app (a serial dispatch queue), and
  call their listeners there; the app hops to the main actor itself. A store's `load` and `save` take and give the
  whole text, where Android's stream it.

## The console's text

`MudletCore/Console` holds what the app's console needs to draw the engine's lines, without SwiftUI:

- `ConsoleText.spans` turns a line's `ColorRun`s into `ConsoleSpan`s, each a UTF-16 range with its colours and style,
  as Android's `ui/AnsiText.kt` draws them: the ANSI palette with black lifted to dark grey, xterm's cube and greys
  (`ansiColor`), the console's own colours from status `consoleColors` (`ConsoleColors.of`) where a run sets none,
  text in the console's background colour lifted so it shows, reverse and concealed, and blinking text pulsing
  (`blinkOpacity`) or, with blinking off, italic, as on the desktop. The app makes an `AttributedString` of them, and
  draws its own lines, as a reconnect's, in `ConsoleText.markerColor`.
- `ConsoleCells.end` counts the grid cells of a row as the desktop's console does, wide characters and emoji as two,
  marks as none, by Swift's graphemes.
- `ConsoleZoom` keeps the text size the player pinched a script console to against the size its scripts set.
- `ConsoleLine` is a main console line as `IFrontend.line` sends it, with its `lineId`; `LineUpdated` is what
  `IFrontend.lineUpdated` says of one. `LineUpdates.applyLineUpdates` puts each update in place of the line of its
  `lineId`, only among the lines of the engine instance in use, and a deleted line keeps its place, drawn as nothing,
  as each line's number is its place.
- `ScrollbackSearch` is the search of the main console's scrollback, as desktop's search box: `matchStarts` where a
  query is in a line, overlapping and case ignored, and `nextMatchingLine` the line found going up or down from the
  last one.
- `LineSelection` is a selection of whole lines by their numbers, so it stays on its lines as new ones come.
  `copiedLines` joins them as desktop's copy does, a line feed between two and a deleted line left out, and gives
  nothing past `mostCopiedChars`; `selectionItems` is what its toolbar offers, `commandLineText` what "Put on command
  line" gives, and `selectedSpan`, `lineUnder` and `edgeScroll` place the toolbar and drag the handles.
- `ConsoleLinks` reads a line's links from its runs (`linkSpans`), names a link by its tool tip (`linkLabel`), and
  paints and blanks one as `IEngine.link` last said it looks (`linkRuns`, `concealLinks`), after `linksChanged`.
- `ScrollThumb` is a console's scroll bar thumb: its place and size, how far a drag moves the rows, and whether it
  is white or black on the console's colour, as desktop picks.
- `ScrollbackBudget.maxLines` is the most lines a console keeps, from the device's memory, as on Android.
- `JumpSpot.jumpSpot` is where the jump to the newest line goes: the bottom end corner, else right above the
  movement pad, else the bottom start corner, else as high above the pad as it goes.
- They measure text in UTF-16 units, as `ColorRun` does, and compare case as Kotlin does, a unit at a time
  (`KotlinText`), so a search finds and a copy cuts what it does on Android.

## The game screen's rules

`MudletCore/Game` holds rules of the game's screen that need no engine:

- `CalloutRules` are desktop's rules for feature callouts (`TFeatureCallout.cpp`): one at a time, each once a
  session and at most two a session, at most five times in all, never again once the player engages with it. A
  `CalloutStore` the app gives keeps what the player did with each across sessions.
- `ScriptFiles` copies the file a script asked the player for into the game's folder: under its last path part, never
  over a file there (`map (2).dat`, as downloads are named), whole or not at all, and only into a folder within the
  app's own files.

## Labels

`MudletCore/Labels` reads what scripts give labels and buttons as the desktop's Qt reads it: `LabelStyle.parse` a
label's, text box's or command line's style sheet into its `LabelFill`, border, `Edges`, font and alignment, with
`CssColor` for Qt's colours; `RichText.parse` a label's rich text into `Block`s of styled `Span`s, images and links,
whose `LabelLink` (`Scripts/Windows`) says who follows a tapped one; and `ButtonStyle.of` a bar's button from its own
sheet over its bar's, in a `ButtonState`, with its room and the colour its text reads in.

`LabelReading.of` is what a screen reader is told of a label that is no gauge's, as Android's `ScriptLabel.kt` reads
it: a button, a progress bar (`LabelInfo.AccessibleValue.percent`), a named or live label, text with images or links,
or nothing for one of only a colour or an image; `LiveRegion.announcement` what a live label's new text announces.
`LabelInfo.raster` is the image or movie frame shown in place of a label's text, `LabelInfo.fontPx` the size of its
text, and `FontKind.of` the device's kind of font nearest to a family a script names.

## Maps and button bars

- `MudletCore/Map` places and reads the map: `MapFit` where a map frame is drawn in a `PxRect` and which `MapPoint`
  of it a touch lands on, and the scale to ask the engine for; `ZoomNotches` a pinch as Mudlet's wheel notches;
  `MapBehindText` how strongly the map shows behind the console's text, so that text stays readable.
- It also holds the rest of the map's logic from Android, whose
  [architecture.md, "The map"](https://github.com/Mudlet/android/blob/main/docs/architecture.md#the-map) and the
  sections after it say what each is for: `MapMoves` (a drag or pinch shown at once and sent as `moveMap`, the room a
  tap is on, a room dragged by whole places), `MapCorner` (a small mapper grown in its corner with its panel, and the
  app's map in the console's corner), `MapPlacement` (the map in front, beside the text or away), `MapWheel`,
  `RoomSearch`, `MapAutoDownload` and `TextBehindMap` (how strongly the console's text shows behind the map in front,
  and the frame's background cut out for it, from a `CGImage`'s bytes as `.abgr`). Sizes Android gives in dp are
  points here.
- `MapFileStaging` copies a map file the player picked into the caches' `map-files` folder under the app's own
  name (`map.dat`, `map.json` or `map.xml`, by its extension, else how it begins), at most 256 MiB, as the engine
  reads and writes only a whole path; a saved map is written there and copied out.
- `MapMover` and `MapRooms` are one map's state for SwiftUI (`@Observable`, on the main actor), as Android's
  `MapMover` and `MapRooms` are for Compose: its moves, and the room shown, the search, the areas and the edits. The
  engine answers at once here, so where Android waits for an answer by its `id`, these take the call's return or its
  `EngineRefusal`, which they throw for the map to show, having closed what it leaves nothing to show for. A frame
  comes from inside the engine's call to `IFrontend`, so what `MapRooms.onFrame` asks the engine waits until that call
  has returned.
- `MudletCoreTesting`'s `FakeMap` is a map of rooms, exits and areas, with the player's room, and `FakeMapSession`
  answers the engine's map calls from it, as Mudlet would closely enough for tests and previews: the shortest walk
  through no locked room or exit, `findRooms`' order, the edits, and the app's map (`setAppMapSize`, `appMap`) drawn
  as a PNG of squares and lines with its `MapViewInfo`, moved, zoomed and centred as asked. `FakeEngine.map` turns it
  on; the mapper window's map is not modelled.
- `MudletCore/Buttons` lays out what packages add: `ButtonBarLayout` the side of the game area each `ButtonBar` is
  drawn on and its buttons' grid, as Mudlet's are, and a folder's menu; `CommandMenu` the added commands in their
  submenus.

## Game notices and packages

- `MudletCore/Game` holds what the game screen decides without drawing (the "new game text" notifications are
  `Profiles/GameNotices`, above): `SpeechEchoes` a game line and a script's speech of the same words, so the screen reader reads them once;
  `timeStamp` and `Lag` the desktop's timestamps and latency box; `LogNameFormat` how Mudlet names a game's logs;
  `ServerEncodings` the encodings `serverEncoding` takes; `MediaCache` the Lua of the desktop's "Clear stored media".

  `ServerEncodings` the encodings `serverEncoding` takes; `MediaCache` the Lua of the desktop's "Clear stored media";
  `ConnectionState` the connection as the player sees it, from status `connection` and what the app saw of its
  changes; `EngineRestore` what status `restore` says of a profile brought back after the engine restarted;
  `StartSizes` the sizes the app gives `IEngineControl`'s `setStart` calls, and keeps between runs; `fontFamily` the
  kind of the device's fonts a family a script names is drawn in. The words for each are the app's localized strings.

## About, reports and updates

- `MudletCore/About` holds the logic of the About screen, Report a problem and the test build's update check:
  `ReleaseNotes` each release's section of `docs/release-notes.md`; `Licences` the parser of the licence lists the app
  bundles (`notices.json`, `qt-third-party.json`; the lists themselves are not written yet); `Redactor`,
  `composeReport` and `newIssueUrl` a report with the player's passwords, logins, profile names and game addresses
  taken out, cut to fit a GitHub issue; `StoredProfiles` and `readQString` what is taken out, read from the engine's
  profile folders; `PtbUpdateCheck` at most one ask a day for a newer test build, through a `Store` and a fetch the
  app gives it, so nothing here touches the network.

## Settings

`Packages/MudletCore/Sources/MudletCore/Settings` is the app's settings, ported from Android's `data/Settings.kt` and
the settings parts of its `ProfileSession` (Android's `docs/architecture.md`, "Settings"):

- `AppSetting` lists every setting as a `Setting`: its key, which is Android's and a stored name, its default, how a
  value is kept within what it takes (a range, a colour without alpha, a blank text as the default), and, for one
  Mudlet keeps with each profile (`isMudlet`), the same key's `getConfig()` value and what Mudlet starts a profile
  with. A colour is `0xRRGGBB` here and `#rrggbb` to Mudlet, a map line's thickness 1 to 11 here and 50 over it to
  Mudlet, an option of a few (`SettingChoice`) its Android constant's name here and Mudlet's word to Mudlet.
- `AppSettings` holds the values, kept in a `SettingsStore`: `UserDefaults.standard` in the app, a
  `MemorySettingsStore` in tests. It is `@Observable`, read and changed on the main thread, and stores a value only
  once it changes, so a player who never chose has the default of the version they run.
- A `Setting` with `isMudlet` is each game's own. `ProfileSettings` is one open game's: as the profile loads, a game
  added in the app (`AppSettings.awaitsDefaults`) is given the app's values that are not Mudlet's own defaults, once,
  then every one is read with `IEngine.settings`. A change goes to the engine and shows what it then holds, or throws
  why not; one Mudlet reads only as the game connects (`AppSetting.readAsItConnects`) sets
  `settingAwaitsConnection` while connected. `AppSettings.setForEveryGame` changes one for the games to come and each
  open one.

## The game's text: what the player does to it

`Packages/MudletCore/Sources/MudletCore/Input` holds, beside the console's own logic above, what the player's
search, mouse and links do, ported from Android's `:protocol` and `ui/game/` (Android's "The
main console's links", "A mouse on the text" and "Searching the game's text"):

- `ConsoleSearch` is the search bar's state over `ScrollbackSearch`: the query, the line last found, and whether the
  last step found nothing more that way.
- `ConsoleWheel` turns a wheel's or a trackpad's scroll into rows, and `RightClick` says what a right click on the
  text does, as desktop's console.
- `MainConsoleLinks` keeps what `IEngine.link(window:id:)` last said of each link the main console shows, asks again
  after `linksChanged`, and follows them; the engine answers at once, so there is nothing pending.
- `HardwareKeys` names a hardware keyboard's key as Qt does, so the profile's key bindings and `pressKey` see what a
  desktop player's keyboard gives: from the HID usage, modifier flags and character UIKit's `UIKey` has, Control as
  Control and Command as Meta, Option as Alt (no AltGr: UIKit does not tell the Options apart), a keypad key with the
  keypad's bit, and Num Lock taken as on, as iOS reports none. It also matches desktop's caret key, moves the
  console's caret past deleted lines, and says which keys go from the caret to the input line.

## The profiles' passwords

`PasswordStore` (`Packages/MudletCore/Sources/MudletCore/Profiles`) keeps each profile's game and proxy passwords,
which the app gives `IEngineControl.openProfile` and the engine never keeps, as Android's does. Android seals them
with a key in its KeyStore in a file its backups leave out; here each is a Keychain item (`KeychainSecrets`) kept on
this device only and readable after its first unlock, so a backup or a new phone does not carry them and a game
reconnecting behind the lock screen can still read its own. Unlike Android's file, the Keychain keeps them when the
app is deleted, so the app forgets them all (`forgetAll`) as it first runs with no profile of its own. Names match
ignoring case, as the engine's do; reading throws while the Keychain is locked, which is not "no password".

`BackupScope` (`Packages/MudletCore/Sources/MudletCore/Profiles`) says what of the engine's data goes into the
device's backups, as Android's: the profiles, `Mudlet.ini` and the fonts, but only each profile's latest profile save
and map, and never its secrets and sign-ins (`ProfileArchive.credential`), its logs and replays, or this device's
engine state. Android sends the logs and older saves to a new phone and not to the cloud; an iPhone's backup is the
same for iCloud, a computer and a new iPhone, so the cloud's rules apply to all of them. `BackupScope.mark` gives the
app each file and folder to mark `isExcludedFromBackup`, and leaves a folder out whole, files added to it later too.

## Several games at once

`Packages/MudletCore/Sources/MudletCore/Profiles/OpenGames.swift` is what the game switcher shows, as Android's
`openProfiles` has it (Android's `docs/multi-profile.md`): the open games in the order opened, of which the engine
opens at most `OpenGames.most`, each with its state, last `connection` status, unread lines, newest text and whether
it asks for the player. The last opened is in front, but for one a restore reopens behind the front; when the front
closes, the one to its right takes over, else the one to its left, which the app tells the engine; next and previous
stop at the ends. On Android the engine counts the unread lines, as the UI may be detached; here the app counts what
each game's `IFrontend` is given: a line, a prompt too, is unread unless its game is in front with the app active,
and `attention` is kept until the game is seen, which bringing it to the front, or the app back, does.

## The input line and the game screen's extras

`Packages/MudletCore/Sources/MudletCore/Input` is what the input line, the movement pad and the game screen's
smaller controls do apart from their screens, ported from Android's `ui/game/` (Android's `docs/architecture.md`,
"The movement pad" to "Timestamps and the lag", which hold here too):

- `HistoryPosition` is where the input line's up and down buttons are in the engine's `history()`, newest first, with
  the line being typed kept as the draft. Tab completion is the engine's `complete(_:fromHistory:)`, as on Android.
- `LogFiles` lists a profile's `log` folder's `.html` and `.txt` logs, newest first, leaving out empty ones, and copies
  one to share, as the game may still be writing it. The folder is the engine's to name.
- `Sounds.buttonShown`, `allMuted` and `muteAllSettings` are the Sound button's: shown once the game played something
  or a mute is on, and a tap's `setSettings` of `muteMediaAPI` and `muteMediaGame`, both off when both are on.
- `GameFiles` copies a picked replay (as `replay.dat`), a saved one to share, and dropped files, each in a folder of
  its own under its name, where the engine reads them.
- `MovementKey` is the pad's twelve ways: a tap presses the profile's binding on the number pad's key for the way,
  else sends the generic mapper's word for it (`MapperDirections`, read from `map.configs` at the tap, as the
  engine answers at once). `MovementPadLayout` has the rows, when the pad shows, the ways a list offers and a swipe's
  way, eight or four without the diagonals (`PadDiagonals`); `PadPlace` is where the pad is over the text, as a share
  of the room the console leaves it.
- `PlayerExits` is the ways out of the player's room for the Room exits pad: the room the app's map's frames name, or
  the mapper window's, and `roomInfo` of it, asked only while that pad shows; `roomKeys` the keys the pad then has.
- `GameShortcuts` is the game screen's keyboard shortcuts and the list the system shows of them, Android's
  `KeyboardShortcuts` with desktop Mudlet's macOS keys in place of its Alt ones (`mudlet.cpp`: Command where Qt's
  Control is, Control+Tab between games, Command and a digit to a game), as an iPad's keyboard is a Mac's and Option
  types there. A key the front game's caret key takes is listed as the caret's alone.
- `GameSwipe` is what a drag on the game title decides: how far the game slides, the rubber band toward a side with
  no game, and whether a release or a fling switches; the app animates it.

## The app in the background

Android keeps its engine in a foreground service while a game is open; iOS has none (`docs/divergences.md`, "A game
stays connected only a short while once the app leaves the screen"). `AwayFromScreen`, in
`Packages/MudletCore/Sources/MudletCore/Profiles`, is what the app does as SwiftUI's `scenePhase` changes, as steps
for the app to take:

- Inactive (the app switcher, a call over the app): `setAppState(active: false, minimized: false)`, as desktop's
  window behind another; the games' lines still count as seen.
- Background: `setAppState(active: false, minimized: true)`, which Mudlet's "Notify on new data" goes by, and a save
  under background time, which is kept while a game is connected, asked for again when one connects while away, and
  given back once none is.
- The time running out: a save, a notification once a leaving naming the games that may lose their connection, and
  the time given back. Back to active: `setAppState(active: true, minimized: false)`, and the time given back.

iOS may end a suspended app without a word. The engine keeps what it had open and reopens it as it next starts
(`IEngineControl.restorePending`, then `IEngineHost.profileOpened` with `restoring`), as on Android.

## Profiles' backup and transfer

`Packages/MudletCore/Sources/MudletCore/Profiles` moves a profile to and from desktop Mudlet and makes its copies,
ported from Android's `data/ProfileArchive.kt` and `data/ProfileFolderCopy.kt`:

- `ProfileArchive.export` zips a profile's folder as one folder of its name, as desktop keeps it, so it unzips into
  desktop's profiles folder, and is named by the Gregorian day; each file keeps its time, by which Mudlet picks the
  newest save and map. The zip is ZIPFoundation's, the package's one dependency.
- `ProfileArchive.unpack` unzips one into a staging folder, refusing what is not one profile's folder with a save,
  a path that leaves it, a name that is not UTF-8, or more than 2 GiB or 50,000 entries, counted as they unpack;
  `check` reads it the same way and writes nothing. `install` moves it in under a name no profile has, ignoring
  case; `usableName`, `taken` and `freeName` are the names' rules, `freeName` desktop's for a copy.
- No export, import or copy takes the profile's secrets and sign-ins (`ProfileArchive.credential`): the passwords,
  desktop's credential store and its record of a GMCP sign-in, whatever the case of their names, as the file
  systems of a Mac and an iPhone ignore it. For the same reason an archive with two names that differ only in case
  is refused.
- `ProfileFolderCopy.whole` and `settingsOnly` are desktop's Copy and "Copy settings only": the second takes the
  connection details and the `Host` settings of the newest save, written as the copy's only save. Foundation's
  `XMLParser` does not keep an element's attributes in order, so that save has them by name, where desktop keeps
  the order they were in.
