# Parity with Mudlet for Android

Mudlet for Android ([Mudlet/android](https://github.com/Mudlet/android)) came first. This table lists its areas, from
its `docs/architecture.md` and `docs/plan.md`, and where iOS is with each. "Android commit" is the commit of
Mudlet/android a port was taken from, so a later change there can be found with
`git log <commit>..main -- <path>` and carried over.

Status is "not started", "in progress", "done" or "not on iOS" (with why).

## Foundations

| Area | Android | iOS | Status | Android commit |
|---|---|---|---|---|
| Engine contract | `native/api/` | `Packages/MudletCore/Sources/MudletCore` (`IEngine`, `IFrontend`, `IEngineControl`, `IEngineHost` and their types) | done | 9e9427083c |
| Fake engine for tests and previews | `native/tests/` fake game server | `Packages/MudletCore/Sources/MudletCoreTesting` | done | 9e9427083c |
| Socket protocol and `EngineLink` | `:protocol` `Protocol.kt`, `EngineLink.kt`, `LineFrames.kt` | none: the engine is called directly | not on iOS: the engine runs in the app's process | - |
| Engine host (libmudlet through `THeadlessSession`) | `native/enginehost/` | `Engine/` | not started | |
| Engine process lifecycle | `:engine-service` | none | not on iOS: one process | - |

## Logic without the engine (`Packages/MudletCore`)

| Area | Android | Status | Android commit |
|---|---|---|---|
| Command suggestions, their session and pinned commands | `:suggest` | not started | |
| Script windows' state and layout | `:protocol` `ScriptWindows`, `WindowLayout` | done (`Scripts/Windows`: `ScriptWindows`, `WindowLayout`) | 9e94270 |
| Packages' interfaces on a phone | `:protocol` `PackageUi` | done (`Scripts/Windows/PackageInterfaces.swift`) | 9e94270 |

| Command suggestions, their session and pinned commands | `:suggest` (all of it) as `MudletSuggest` | done | 9e9427083c |
| Script windows' state and layout | `:protocol` `ScriptWindows`, `WindowLayout` | not started | |
| Labels: style sheet, rich text | `:protocol` `LabelStyle`, `RichText` (`LabelLink` and `Gauge` are #22's) | done | 9e9427083c |
| Button bars, button style, commands' menu | `:protocol` `ButtonBarLayout`, `CommandMenu` | done | 9e9427083c |
| Button style sheets | `:protocol` `ButtonStyle` | done | 9e9427083c |
| Map fit, zoom notches, map behind text | `:protocol` `MapFit`, `ZoomNotches`, `MapBehindText` | done | 9e9427083c |
| The map's moves, corner, placement, wheel, room search and download by itself | `:protocol` `MapMoves`, `MapCorner` (not `wholeIn`, which waits for `WindowLayout`), `MapPlacement`, `MapWheel` in `Mouse.kt`, `RoomSearch`, `MapAutoDownload` | done | 9e9427083c |
| Map files staged in and out | `:app` `data/MapFileStaging.kt` | done | 9e9427083c |
| One map's moves and rooms for the UI | `:app` `ui/MapMover.kt`, `ui/MapRooms.kt` (calls in place of requests) | done | 9e9427083c |
| The text behind the map | `:protocol` `TextBehindMap` (not `KeptPixels`, which the app's decoding settles) | done | 9e9427083c |
| Console zoom and cells | `:protocol` `ConsoleZoom`, `ConsoleCells` | done | 9e9427083c |
| ANSI colours and runs for the console renderer | `:app` `ui/AnsiText.kt` as `ConsoleText` | done | 9e9427083c |
| Speech echoes for the screen reader | `:protocol` `SpeechEchoes` | done | 9e9427083c |
| Server encodings | `:protocol` `ServerEncodings` | done | 9e9427083c |
| Clear stored media | `:protocol` `MediaCache` | done | 9e9427083c |

| Timestamps and lag | `:app` `ui/game/TimeStamps.kt` | done | 9e9427083c |
| Log names | `:app` `data/LogNaming.kt` | done | 9e9427083c |
| Connection state | `:app` `ui/game/ConnectionState.kt` (its state and flags; the words and icon are the app's) | done | 9e9427083c |
| Font family of a script's font name | `:app` `ui/game/ScriptLabel.kt` `fontFamily` (`FontFamilyTest`) | done | 9e9427083c |
| Engine restore status | `:protocol` `EngineRestore` (the status read; the words are the app's) | done | 9e9427083c |
| Start sizes | `:protocol` `StartSizes` | done | 9e9427083c |
| Release notes | `:app` `about/ReleaseNotes.kt` | done | 9e9427083c |
| Licences parser | `:app` `about/Licences.kt` (the parser; Android's Gradle list and the repository's lists are not ported) | done | 9e9427083c |
| Problem report: redaction, the report, the issue address | `:app` `report/ProblemReport.kt` | done | 9e9427083c |
| Test build's update check | `:app` `update/PtbUpdateCheck.kt` (the check and the notes' versionCode; not Google Play's installer test, GitHub's addresses or the stream reader) | done | 9e9427083c |
| Searching and selecting the console's lines, and their copy | `:protocol` `ScrollbackSearch`, `LineSelection` | done | 9e9427083c |
| The main console's links, and lines a script changes | `:protocol` `ConsoleLinks`, `LineUpdates` (and `:app` `ProfileSession`'s update of a line, as `ConsoleLine.updated`) | done | 9e9427083c |
| The console's scroll bar thumb and scrollback length | `:protocol` `ScrollThumb`, `ScrollbackBudget` | done | 9e9427083c |
| Where the jump to the newest line goes, clear of the movement pad | `:app` `ui/game/Console.kt` `jumpSpot` as `JumpSpot` | done | 9e9427083c |
| Feature callouts' rules | `:app` `ui/CalloutRules.kt` | done | 9e9427083c |
| Copying the file a script asked for into the game's folder | `:app` `ui/game/ScriptRequests.kt` `ScriptFiles` | done | 9e9427083c |
| Settings model | `:app` `data/Settings.kt` | not started | |

| Console zoom and cells | `:protocol` `ConsoleZoom`, `ConsoleCells` | not started | |
| ANSI colours and runs for the console renderer | `:app` `ui/AnsiText.kt` | not started | |
| Settings model, a game's own settings and the defaults a new game is given | `:app` `data/Settings.kt`, `ui/ProfileSession.kt` (settings) | done: not Android's wallpaper colours, test builds or script editor designs, which iOS has not, nor its note of the games from before the input line could keep a command, as iOS has no such players | 9e9427083c |
| Profile list logic | `:app` `ui/profiles/` | not started | |
| Which "new game text" notifications show while the app is away, and the notifications' names | `:protocol` `GameNotices.kt`, `:engine-service` `EngineNotifications.kt` (channels) | done: posting them is not started | 9e9427083c |
| The profiles' passwords | `:app` `data/PasswordStore.kt` | done: in the Keychain, not a sealed file | 9e9427083c |
| Several games at once: order, front, unread lines, attention | `native/enginehost/ControlBridge.cpp` (`openProfiles`, `markSeen`), `:app` `ui/EngineClient.kt` | done: the switcher's screens are not started | 9e9427083c |
| Input history, log files, Sound button, replay and dropped files' copies | `:app` `ui/game/InputLine.kt`, `SoundButton.kt`, `ReplayPlayback.kt`, `ReplayRecording.kt`, `ConsoleFileDrop.kt`, `data/LogFiles.kt` | done | 9e94270 |
| Movement pad: keys, swipes, diagonals, place over the text, the mapper's words | `:app` `ui/game/MovementKeys.kt`, `PadDiagonals.kt`, `PadPlace.kt`, `ui/MapperDirections.kt` | done | 9e94270 |
| Hardware keys as Qt names them, the caret key and the caret's stops | `:app` `ui/game/HardwareKeys.kt` | done, but `fromRemote` (Android TV's D-pad) | 9e94270 |
| Search bar state, mouse wheel and right click, the main console's links | `:protocol` `Mouse.kt`, `:app` `ui/game/ConsoleSearch.kt`, `ConsoleLinksClient` | done | 9e94270 |
| Script library, Lua field, Variables view and error console logic | `:app` `ui/scripts/ScriptTree.kt`, `LuaEditing.kt`, `ScriptItemsClient.kt`, `VariablesClient.kt`, `ErrorConsoleClient.kt`, `:protocol` `Variables.kt` | done | 9e94270 |

## Features (Android's `docs/plan.md` lanes)

| Area | Status |
|---|---|
| Main console, links, lines changed after shown | not started |
| Profiles: list, editor, backup, move to and from desktop | not started |
| Copy, search, timestamps, lag | in progress: the logic is in `Packages/MudletCore/Sources/MudletCore/Input`; the screens are not started |
| Hardware keyboards and key bindings | in progress: the keys' Qt names (`HardwareKeys`); not yet the game screen's key handling, shortcuts or caret |
| Display and input settings | not started |
| Sound, music, text to speech | not started |
| Map, map files, map settings, areas, map download | in progress: the logic in `MudletCore/Map`, and a fake map to test the UI with |
| Script editor, error console, variables | in progress: the logic is in `Packages/MudletCore/Sources/MudletCore/Scripts`; the screens are not started. Android's other editor designs (Workbench, One page, Recipes) are not ported; the current one comes first |
| Package manager | in progress: the logic is in `Packages/MudletCore/Sources/MudletCore/Scripts/Packages` (Android 9e94270); the screen is not started. Not yet: modules |
| Lua functions that need the app (clipboard, file dialog, web pages, speech) | not started |
| Emergency stop and replays | not started |
| Telnet links | not started |
| Connection security: TLS, secure port, proxy | not started |
| Movement pad | in progress: the logic is in `Packages/MudletCore/Sources/MudletCore/Input`; the screens are not started |
| Translations | not started |
| Help and first steps | not started |
| Report a problem | not started |
| Release on the App Store | not started |
