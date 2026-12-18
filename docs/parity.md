# Parity with Mudlet for Android

Mudlet for Android ([Mudlet/android](https://github.com/Mudlet/android)) came first. Each line is a feature a player
of Android's app sees, from its `app/` sources, and where iOS is with it: **merged** (the iOS files, on `main`), **PR
#n** (open), **missing**, or **not on iOS** (with why). The ports were taken from commit 9e9427083c; this list was last
checked against Android's `main` at 64abf64b52, whose changes since are a Gradle dependency bump alone. Android's later
changes, to keep this up to date, are `git log 64abf64b52..main -- app/ protocol/ suggest/ engine-service/ native/`
there.

Paths: Android's are under `app/src/main/kotlin/org/mudlet/android/` unless they name a module. `Core/` is
`Packages/MudletCore/Sources/MudletCore/` and `Suggest/` is `Packages/MudletCore/Sources/MudletSuggest/`. Where the
logic is merged and the screen is in a pull request, the line says both.

## Profiles and the games list

| Feature | Android | iOS |
|---|---|---|
| Start screen: open games, then profiles, last used first, with Connect and Edit | `ui/profiles/ProfileListScreen.kt` | merged (`App/Sources/Profiles/ProfileListView.swift`, `Core/Profiles/OpenGames.swift`); beside the game on an iPad PR #76 |
| More games: Mudlet's listed games, a tap connects, hidden by a swipe and shown again | `ui/profiles/DefaultGames.kt`, `HiddenGames.kt` | merged (`App/Sources/Profiles/ListedGames.swift`, `ListedGameDetail.swift`, `HiddenGames.swift`) |
| Profile editor: host, port, TLS, encoding, auto-login, proxy | `ui/profiles/ProfileEditor.kt` | merged (`App/Sources/Profiles/ProfileEditor.swift`, `Core/Profiles/PasswordStore.swift`, `Core/Game/ServerEncodings.swift`); a proxy while open PR #118 |
| Copy a profile, or its settings only | `ui/profiles/ProfileCopy.kt`, `data/ProfileFolderCopy.kt` | logic merged (`Core/Profiles/ProfileFolderCopy.swift`); screen PR #98 |
| Export and import a profile as desktop's .zip, with a preview | `ui/profiles/ProfileExport.kt`, `ProfileImport.kt`, `data/ProfileArchive.kt` | logic merged (`Core/Profiles/ProfileArchive.swift`); screens PR #98 |
| Delete a profile | `ui/profiles/ProfileEditor.kt` | merged (`App/Sources/Profiles/ProfileEditor.swift`) |
| telnet:// and telnets:// links from other apps | `ui/profiles/TelnetLink.kt`, `GameLinkPrompt.kt` | logic PR #69; opened from other apps PR #98 |
| A profile's logs: view, share, delete | `ui/profiles/ProfileLogs.kt`, `data/LogFiles.kt` | names merged (`Core/Game/LogNaming.swift`); files merged (`Core/Input/LogFiles.swift`); screen PR #52 |

## Connection

| Feature | Android | iOS |
|---|---|---|
| Connect, reconnect, disconnect, stop connecting | `ui/game/GameMenu.kt`, `GameSheet.kt` | PR #19, #34 |
| Connection banner and state | `ui/game/ConnectionBanner.kt`, `ConnectionState.kt` | state merged (`Core/Game/ConnectionState.swift`); banner PR #19 |
| A refused certificate's facts, and the switches that would let it through | `ui/CertificateFacts.kt` | logic merged (`Core/Game/CertificateFacts.swift`); question PR #77 |
| The game's offer of a secure port | `ui/game/GameScreen.kt` | PR #77 |
| Lag | `ui/game/GameSheet.kt` | merged (`Core/Game/TimeStamps.swift`); shown PR #36 |
| A notice that a changed game's details apply at the next connection | `ui/settings/SettingsNotices.kt` | PR #81 |

## Several games at once
| Command suggestions, their session and pinned commands | `:suggest` (all of it) as `MudletSuggest` | done | 9e9427083c |
| Script windows' state and layout | `:protocol` `ScriptWindows`, `WindowLayout` | not started | |
| Labels: style sheet, rich text | `:protocol` `LabelStyle`, `RichText` (`LabelLink` and `Gauge` are #22's) | done | 9e9427083c |
| Button bars, button style, commands' menu | `:protocol` `ButtonBarLayout`, `CommandMenu` | done | 9e9427083c |
| Button style sheets | `:protocol` `ButtonStyle` | done | 9e9427083c |
| Map fit, zoom notches, map behind text | `:protocol` `MapFit`, `ZoomNotches`, `MapBehindText` | done | 9e9427083c |
| The map's moves, corner, placement, wheel, room search and download by itself | `:protocol` `MapMoves`, `MapCorner` (not `wholeIn`, which waits for `WindowLayout`), `MapPlacement`, `MapWheel` in `Mouse.kt`, `RoomSearch`, `MapAutoDownload` | done | 9e9427083c |
| Map files staged in and out | `:app` `data/MapFileStaging.kt` | done | 9e9427083c |
| One map's moves and rooms for the UI | `:app` `ui/MapMover.kt`, `ui/MapRooms.kt` (calls in place of requests) | done | 9e9427083c |
| The map's download and map files for the UI | `:app` `ui/AppMapClient.kt` (its download), `ui/MapFileClient.kt` (calls in place of requests; no Share) | done | 9e9427083c |
| The text behind the map | `:protocol` `TextBehindMap` (not `KeptPixels`, which the app's decoding settles) | done | 9e9427083c |
| Console zoom and cells | `:protocol` `ConsoleZoom`, `ConsoleCells` | done | 9e9427083c |
| ANSI colours and runs for the console renderer | `:app` `ui/AnsiText.kt` as `ConsoleText` | done | 9e9427083c |
| Speech echoes for the screen reader | `:protocol` `SpeechEchoes` | done | 9e9427083c |
| Server encodings | `:protocol` `ServerEncodings` | done | 9e9427083c |
| Clear stored media | `:protocol` `MediaCache` | done | 9e9427083c |

| Feature | Android | iOS |
|---|---|---|
| Game sheet: the open games, switch, close, open another | `ui/game/GameSheet.kt`, `GameTitle.kt` | logic merged (`Core/Profiles/OpenGames.swift`); sheet merged (`App/Sources/Games/GameSwitcherSheet.swift`, #87); shown from the title and Games… PR #134 |
| Switch games by a swipe of the name, or Ctrl+Tab | `ui/game/GameSwipe.kt`, `KeyboardShortcuts.kt` | logic merged (`Core/Input/GameSwipe`, `GameShortcuts`); a tap and VoiceOver's actions merged (`App/Sources/Games/GameSwitcherTitle.swift`, #87); the swipe, Ctrl+Tab and ⌘1–9 PR #134, the caret key beside them #96 |

## The game's text

| Feature | Android | iOS |
|---|---|---|
| Main console: ANSI colours, styles, scrollback, scroll thumb | `ui/game/Console.kt`, `ui/AnsiText.kt` | logic merged (`Core/Console/`: `ConsoleText`, `ConsoleCells`, `ConsoleLine`, `LineUpdates`, `ScrollThumb`, `ScrollbackBudget`); the game screen merged (`App/Sources/Game/GameView.swift`); colours PR #82, scrollback PR #19 |
| Jump to the newest line, with a count of new lines | `ui/game/JumpToNewest.kt` | spot merged (`Core/Console/JumpSpot.swift`); button PR #19 |
| Select, copy and share the game's text | `ui/game/ConsoleSelection.kt` | logic merged (`Core/Console/LineSelection.swift`); screen PR #88 |
| Links in the game's text: tap, menus, hover tips | `ui/game/ConsoleLine.kt`, `ui/ConsoleLinksClient.kt` | logic merged (`Core/Console/ConsoleLinks.swift`, `Core/Input/MainConsoleLinks.swift`); screen PR #19 |
| Search the game's text | `ui/game/ConsoleSearch.kt` | logic merged (`Core/Console/ScrollbackSearch.swift`, `Core/Input/ConsoleSearch.swift`); bar PR #36 |
| Pinch to zoom the text | `ui/ConsoleZoomClient.kt` | logic merged (`Core/Console/ConsoleZoom.swift`); sizes kept PR #109; gesture missing, the Input lane's |
| Timestamps | `ui/game/TimeStamps.kt` | merged (`Core/Game/TimeStamps.swift`); switch PR #36 |
| Files and links dropped on the text | `ui/game/ConsoleFileDrop.kt` | PR #43 |
| Blinking text, captions, echo of sent commands | `ui/game/Console.kt` | missing, the Support lane's, over PR #82's console |

## Input

| Feature | Android | iOS |
|---|---|---|
| Input line: send, auto-clear, separator, password masking | `ui/game/InputLine.kt` | PR #34 |
| Command history, with its sheet | `ui/game/HistorySheet.kt` | logic merged (`Core/Input/HistoryPosition.swift`); screen PR #34 |
| Command suggestions with ghost text | `ui/game/CommandSuggestions.kt`, `GhostText.kt`, `:suggest` | logic merged (`Suggest/`); screen PR #34 |
| Pinned commands on the quick bar | `ui/game/QuickBar.kt` | logic merged (`Suggest/PinnedCommands.swift`); bar PR #34 |
| Movement pad: designs, diagonals, side, over the text | `ui/game/MovementPad.kt`, `PadPlace.kt`, `ui/PlayerExits.kt` | logic merged (`Core/Input/`: `MovementKeys`, `PadDiagonals`, `PadPlace`, `MapperDirections`); screens PR #34, #39, #48, #49, #53 |
| Hardware keyboard keys to the profile's Mudlet keys, and the caret's keys | `ui/game/HardwareKeys.kt` | logic merged (`Core/Input/HardwareKeys.swift`); key handling PR #96 |
| Keyboard shortcuts (Alt+E, Alt+P, Alt+M, Alt+C, Alt+R, Alt+W) | `ui/game/KeyboardShortcuts.kt` | logic merged, with desktop's macOS keys (Cmd+E, Cmd+P, Cmd+Opt+C, Cmd+R, Cmd+D), as an iPad's keyboard is a Mac's, less Cmd+M and Cmd+W, which iPadOS keeps; screen PR #96 |
| Mouse and trackpad: hover, right click, wheel | `ui/game/MouseConnected.kt` | logic merged (`Core/Input/Mouse.swift`); right click PR #99; hover and the wheel missing, the Input lane's |
| TV remote | `ui/Television.kt` | not on iOS: no Apple TV app |

## Script windows

| Feature | Android | iOS |
|---|---|---|
| User windows and mini consoles, docked and floating, borders | `ui/game/ScriptWindowsArea.kt` | logic merged (`Core/Scripts/Windows/`, `Core/Game/StartSizes.swift`); screen merged (`App/Sources/ScriptWindows/`); pinched sizes PR #109 |
| Labels: style sheets, rich text, links, images | `ui/game/ScriptLabel.kt` | logic merged (`Core/Labels/`, `Core/Scripts/Windows/`, `Core/Game/FontFamily.swift`, `Core/Game/MediaCache.swift`); screen merged (`App/Sources/ScriptWindows/LabelView.swift`) |
| Gauges | `ui/game/ScriptWindowsArea.kt` | logic merged (`Core/Scripts/Windows/`); screen merged (`App/Sources/ScriptWindows/WindowViews.swift`) |
| A script's text boxes and command lines | `ui/game/ScriptTextBox.kt` | merged (`App/Sources/ScriptWindows/WindowViews.swift`) |
| Tabbed frames, see-through windows | `ui/game/ScriptFrameTabs.kt`, `SeeThrough.kt` | tabbed frames merged (`App/Sources/ScriptWindows/`), and a window's own background alpha; `SeeThrough.kt`'s see-through jump-to-newest button PR #134 (`Core/Console/SeeThrough.swift`); the movement pad's missing, the Input lane's |
| Button bars | `ui/game/ScriptButtonBars.kt` | logic merged (`Core/Buttons/ButtonBarLayout.swift`, `Core/Labels/ButtonStyle.swift`); screen merged (`App/Sources/ScriptWindows/ButtonBarsView.swift`) |
| The commands packages add | `ui/game/ScriptCommands.kt` | merged (`App/Sources/ScriptWindows/CommandsMenu.swift`) |
| Packages' interfaces for larger screens, hidden on a phone | `:protocol` `PackageUi.kt` | logic merged (`Core/Scripts/Windows/PackageInterfaces.swift`); shown anyway PR #121 |
| A script's requests: file dialog, web page, clipboard | `ui/game/ScriptRequests.kt` | file copy merged (`Core/Game/ScriptFiles.swift`); clipboard, file prompt and web pages PR #113 |
| Sound and the Sound button | `ui/game/SoundButton.kt` | button's logic merged (`Core/Input/SoundButton.swift`); button PR #34; playing PR #62 |
| Tabletop posture of a foldable | `ui/game/TabletopFold.kt` | not on iOS: no foldable iPhone or iPad |

## Map

| Feature | Android | iOS |
|---|---|---|
| The app's map: beside, behind or in a corner of the text, full screen | `ui/game/AppMap.kt` | logic merged (`Core/Map/`); in front merged (`App/Sources/Map/`); beside, behind and in the corner PR #91 |
| Pan, zoom, levels, areas; a script's mapper window | `ui/game/ScriptMap.kt`, `ui/MapMover.kt` | logic merged (`Core/Map/MapMover.swift`, `MapMoves.swift`, `MapWheel.swift`); screen merged (`App/Sources/Map/MapScreen.swift`, `MapCanvas.swift`); a script's mapper window PR #35 |
| Room card, find a room, walk to it | `ui/MapRooms.kt` | logic merged (`Core/Map/MapRooms.swift`, `RoomSearch.swift`); screen merged (`App/Sources/Map/RoomCard.swift`) |
| Map info box | `ui/game/MapInfoBox.kt` | merged (`App/Sources/Map/MapScreen.swift`); in a script's mapper PR #35 |
| Editing rooms and exits | `ui/game/MapEdit.kt` | PR #21 |
| Map files: load, save, share, the game's map download | `ui/game/MapFiles.kt`, `data/MapFileStaging.kt` | logic merged (`Core/Map/MapAutoDownload.swift`, `MapFileStaging.swift`); the game's map by itself PR #94; files PR #32 |

## Scripts and packages

| Feature | Android | iOS |
|---|---|---|
| Script library: tree, folders, search, enable, add, delete with Undo | `ui/scripts/ScriptLibraryScreen.kt` | logic merged (`Core/Scripts/`); screen PR #15 |
| An item's page and the Lua field | `ui/scripts/ScriptItemScreen.kt`, `LuaField.kt` | logic merged (`Core/Scripts/LuaEditing.swift`); screen PR #15 |
| Move an item to another folder | `ui/scripts/ScriptMoveSheet.kt` | PR #15 |
| A trigger from a line of the game's text | `ui/scripts/TriggerFromLineScreen.kt` | logic merged (`Core/Scripts/TriggerFromLine.swift`); screen PR #79 |
| The editor's other designs (Workbench, Recipes, One page) | `ui/scripts/designs/` | not on iOS yet: the current design comes first |
| Script help menu | `ui/scripts/ScriptHelp.kt` | PR #15 |
| Variables | `ui/scripts/VariablesScreen.kt` | logic merged (`Core/Scripts/LuaVariables.swift`); screen PR #15 |
| Error console | `ui/errors/ErrorConsoleScreen.kt` | logic merged (`Core/Scripts/ErrorConsole.swift`); screen PR #15 |
| Emergency stop | `ui/game/GameSheet.kt` | PR #36 |
| Package manager: list, install from a file, remove | `ui/packages/PackagesScreen.kt` | logic merged (`Core/Scripts/Packages/`); screen merged (`App/Sources/Packages/PackagesView.swift`) |
| Mudlet's package repository | `ui/PackageRepositoryClient.kt` | logic merged (`Core/Scripts/Packages/`); screen merged (`App/Sources/Packages/PackagesView.swift`) |

## Logs and replays

| Feature | Android | iOS |
|---|---|---|
| Logging: HTML or text, timestamps, file names | `data/LogNaming.kt`, `LogFiles.kt` | names merged (`Core/Game/LogNaming.swift`); files merged (`Core/Input/LogFiles.swift`); screen PR #52 |
| Record, share and play a replay | `ui/game/ReplayRecording.kt`, `ReplayPlayback.kt` | PR #34, #36 |

## Settings

| Feature | Android | iOS |
|---|---|---|
| Settings pages, per game or for the app | `ui/settings/SettingsScreen.kt`, `data/Settings.kt` | model merged (`Core/Settings/`); screens PR #59 |
| Settings search | `ui/settings/SettingsSearch.kt` | PR #59 |
| Colour picker with a contrast preview | `ui/settings/ColourDialog.kt`, `ColourPicking.kt` | logic merged (`Core/Appearance/ColourPreview.swift`) and PR #69; dialog PR #97 |
| Server encoding | `ui/settings/EncodingLabels.kt` | merged (`Core/Game/ServerEncodings.swift`); row PR #59 |
| App language | `ui/settings/AppLanguages.kt` | logic merged (`Core/Appearance/AppLanguages.swift`); the Language row PR #97, chosen in iOS's Settings (`docs/divergences.md`); the app's text in Android's languages by `App/Scripts/import-android-translations.py` (CONTRIBUTING.md, "Translations") |
| Theme: light, dark, Mudlet's sandstone | `ui/theme/` | colours merged (`Core/Appearance/MudletColourScheme.swift`); the tint PR #97; wallpaper colours not on iOS, which has none |

## Notifications and the background

| Feature | Android | iOS |
|---|---|---|
| Staying connected away from the screen | `:engine-service` `EngineService.kt` | logic merged (`Core/Profiles/AwayFromScreen.swift`); the app's part PR #85 |
| "New game text" and tells notifications | `:engine-service` `EngineNotifications.kt` | rules merged (`Core/Profiles/GameNotices.swift`); posting PR #64 |
| Notice that the system stopped the engine | `ui/EngineStopped.kt` | PR #72, with how the last run ended (`Core/Game/AppRuns.swift`), without Android's Battery settings, which iOS has nothing like |
| Offer to report a problem after a crash | `ui/EngineCrash.kt` | PR #72 |

## Accessibility and first steps

| Feature | Android | iOS |
|---|---|---|
| The screen reader reads new text and scripts' speech | `ui/game/Announcer.kt` | logic merged (`Core/Game/SpeechEchoes.swift`); VoiceOver PR #19, #43 |
| First game's tour | `ui/game/GameTour.kt` | PR #74, the game screen to mark its controls and Help and about to take it again |
| Feature callouts, shown once | `ui/FeatureCallout.kt` | rules merged (`Core/Game/CalloutRules.swift`); callouts PR #73, the game's name to wear one in the game screen |

## Help, about, reports and updates

| Feature | Android | iOS |
|---|---|---|
| About and licences | `ui/about/AboutScreen.kt`, `LicenceScreen.kt` | parser merged (`Core/About/Licences.swift`); screens PR #60 |
| Help links | `ui/about/Help.kt` | PR #60 |
| Changelog | `ui/about/ChangelogScreen.kt` | parser merged (`Core/About/ReleaseNotes.swift`); screen PR #83 |
| Report a problem, its secrets redacted | `ui/report/ReportProblemScreen.kt` | report merged (`Core/About/ProblemReport.swift`); screen PR #115 |
| Test build updates | `ui/about/UpdateCheck.kt`, `update/PtbUpdates.kt` | check merged (`Core/About/PtbUpdateCheck.swift`); where updates come from PR #84 |
| Self-test | `ui/selftest/SelfTestScreen.kt` | logic merged (`Core/About/SelfTest.swift`); screen merged (`App/Sources/Support/SelfTestView.swift`) |
| Backup and moving to a new phone | `data/MudletBackupAgent.kt` | PR #100 |

## Not features

The engine runs in the app's process on iOS, so Android's engine process, its socket and `:protocol`'s wire files
(`Protocol.kt`, `EngineLink.kt`, `LineFrames.kt`) are not on iOS. The contract that takes their place
(`Core/IEngine.swift` and its siblings, after Android's `native/api/`) and the fake engine
(`Packages/MudletCore/Sources/MudletCoreTesting/`) are merged; the engine is in `Engine/`, with its bridge to Swift (`Engine/bridge`, `Engine/Swift`), and runs the app from PR #114.
(`Packages/MudletCore/Sources/MudletCoreTesting/`) are merged; the engine is in `Engine/`, its bridge PR #41.
| Area | Status |
|---|---|
| Main console, links, lines changed after shown | not started |
| Profiles: list, editor, backup, move to and from desktop | not started |
| Copy, search, timestamps, lag | in progress: the logic is in `Packages/MudletCore/Sources/MudletCore/Input`; the screens are not started |
| Hardware keyboards and key bindings | in progress: the keys' Qt names (`HardwareKeys`); not yet the game screen's key handling, shortcuts or caret |
| Display and input settings | not started |
| Sound, music, text to speech | not started |
| Map, map files, map settings, areas, map download | in progress: the logic in `MudletCore/Map`, a fake map to test the UI with, and the map in front (`App/Sources/Map`) with its download and map files menu (Android 9e9427083c's `ui/game/AppMap.kt`, `ui/game/MapFiles.kt`); the download by itself waits for the profile's session |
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
