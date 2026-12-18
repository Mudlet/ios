# Architecture

Mudlet for iOS runs in one process. The engine, libmudlet with Qt as on Android, runs in the app itself, on the main
thread, and the Swift app talks to it through direct calls: there is no socket and no JSON between them, as there is
on Android, where the system can freeze the UI's process but not the engine's.

| Where | What |
|---|---|
| `App/` | The Xcode app: SwiftUI screens, the console renderer, settings and the profiles' passwords. Its section here comes with it. |
| `Packages/MudletCore/` | A SwiftPM package that builds and tests on Linux and macOS: the contract between the app and the engine, the fake engine, and the logic that does not need either (Android's `:suggest` and the parts of `:protocol` not tied to the wire, as they are ported). |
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

- **Threads.** The four protocols are `@MainActor`. Qt's event loop runs on the main thread on iOS, so the engine
  calls the frontend there and is called there; nothing crosses threads.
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

`Scripts/Windows/LabelStyle.swift` reads the Qt style sheets labels, text boxes and button bars carry, as Qt ranks and
reads them, into what the app draws: fill (colour or gradient), text colour, border, radius, padding, margins,
alignment, font; colours are 0xAARRGGBB `Int`s. A port of Android's `LabelStyle.kt` (`docs/divergences.md`,
"Labels", for where it draws other than Qt). `RichText.swift` reads the Qt rich text a label shows (Android's
`RichText.kt`) into blocks of styled runs, links and images, its inline styles read by `LabelStyle`'s CSS parser, as
Qt's own rich text and style sheets share one; positions inside it count UTF-16 units, as `QString`'s.

`LabelReading.swift` is what the game screen reads of a label apart from drawing it (Android's `ScriptLabel.kt`):
what VoiceOver says of it (`LabelReading`, as Android's `docs/phase-f.md`, "Touch and TalkBack", has TalkBack read it),
which new text a live label has said (`LiveRegion.announcement(from:to:)`, as the desktop's
`TLabel::announceTextChange()`), the image or movie frame it shows in place of text (`LabelInfo.raster`), its text's
size and the kind of font its family names (`FontKind`).

The app's `App/Sources/ScriptWindows/LabelView.swift` draws a label as Qt's `QLabel` does at its scale: the colour
`setBackgroundColor()` gave it where its sheet draws no box, the sheet's fill or gradient, `background-image` tiled and
`border-image` stretched, border, radius, margin and padding, then its raster image at its own size, or its SVG fitted,
tinted, sheared and turned under its rich text, unwrapped, a line for each block in its alignment, with its images in
the line. A tapped link goes to `ScriptWindowsSession.followLabelLink`, and each link is a VoiceOver action, but a
click-through label's, which takes no touches. Its text is sized in the script's pixels at the label's scale, not by
Dynamic Type, as on Android: the script laid the label out for that size. A live label's new text is announced, an
assertive one's at once.

`MudletCoreTesting`'s `FakeScripts` is a profile's items and variables for the fake engine: it adds, edits, switches,
moves, deletes and searches them as THeadlessSession does, as far as the library tells the difference, and
`luaCheck` says what `checkLua` finds.
