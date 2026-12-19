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
| Start screen: open games, then profiles, last used first, with Connect and Edit | `ui/profiles/ProfileListScreen.kt` | PR #17; open games' logic merged (`Core/Profiles/OpenGames.swift`) |
| More games: Mudlet's listed games, a tap connects, hidden by a swipe and shown again | `ui/profiles/DefaultGames.kt`, `HiddenGames.kt` | PR #16 |
| Profile editor: host, port, TLS, encoding, auto-login, proxy | `ui/profiles/ProfileEditor.kt` | PR #17; passwords merged (`Core/Profiles/PasswordStore.swift`), encodings merged (`Core/Game/ServerEncodings.swift`) |
| Copy a profile, or its settings only | `ui/profiles/ProfileCopy.kt`, `data/ProfileFolderCopy.kt` | logic PR #55; screen missing |
| Export and import a profile as desktop's .zip, with a preview | `ui/profiles/ProfileExport.kt`, `ProfileImport.kt`, `data/ProfileArchive.kt` | logic PR #55; screens missing |
| Delete a profile | `ui/profiles/ProfileEditor.kt` | PR #17 |
| telnet:// and telnets:// links from other apps | `ui/profiles/TelnetLink.kt`, `GameLinkPrompt.kt` | missing |
| A profile's logs: view, share, delete | `ui/profiles/ProfileLogs.kt`, `data/LogFiles.kt` | names merged (`Core/Game/LogNaming.swift`); files merged (`Core/Input/LogFiles.swift`); screen PR #52 |

## Connection

| Feature | Android | iOS |
|---|---|---|
| Connect, reconnect, disconnect, stop connecting | `ui/game/GameMenu.kt`, `GameSheet.kt` | PR #19, #34 |
| Connection banner and state | `ui/game/ConnectionBanner.kt`, `ConnectionState.kt` | state merged (`Core/Game/ConnectionState.swift`); banner PR #19 |
| A refused certificate's facts, and the switches that would let it through | `ui/CertificateFacts.kt` | logic merged (`Core/Game/CertificateFacts.swift`); prompt missing |
| The game's offer of a secure port | `ui/game/GameScreen.kt` | missing |
| Lag | `ui/game/GameSheet.kt` | merged (`Core/Game/TimeStamps.swift`); shown PR #36 |
| A notice that a changed game's details apply at the next connection | `ui/settings/SettingsNotices.kt` | missing |

## Several games at once

| Feature | Android | iOS |
|---|---|---|
| Game sheet: the open games, switch, close, open another | `ui/game/GameSheet.kt`, `GameTitle.kt` | logic merged (`Core/Profiles/OpenGames.swift`); sheet missing |
| Switch games by a swipe of the name, or Ctrl+Tab | `ui/game/GameSwipe.kt`, `KeyboardShortcuts.kt` | logic PR #71 (`Core/Input/GameSwipe`, `GameShortcuts`); screens missing |

## The game's text

| Feature | Android | iOS |
|---|---|---|
| Main console: ANSI colours, styles, scrollback, scroll thumb | `ui/game/Console.kt`, `ui/AnsiText.kt` | logic merged (`Core/Console/`: `ConsoleText`, `ConsoleCells`, `ConsoleLine`, `LineUpdates`, `ScrollThumb`, `ScrollbackBudget`); screen PR #19 |
| Jump to the newest line, with a count of new lines | `ui/game/JumpToNewest.kt` | spot merged (`Core/Console/JumpSpot.swift`); button PR #19 |
| Select, copy and share the game's text | `ui/game/ConsoleSelection.kt` | logic merged (`Core/Console/LineSelection.swift`); screen missing |
| Links in the game's text: tap, menus, hover tips | `ui/game/ConsoleLine.kt`, `ui/ConsoleLinksClient.kt` | logic merged (`Core/Console/ConsoleLinks.swift`, `Core/Input/MainConsoleLinks.swift`); screen PR #19 |
| Search the game's text | `ui/game/ConsoleSearch.kt` | logic merged (`Core/Console/ScrollbackSearch.swift`, `Core/Input/ConsoleSearch.swift`); bar PR #36 |
| Pinch to zoom the text | `ui/ConsoleZoomClient.kt` | logic merged (`Core/Console/ConsoleZoom.swift`); gesture missing |
| Timestamps | `ui/game/TimeStamps.kt` | merged (`Core/Game/TimeStamps.swift`); switch PR #36 |
| Files and links dropped on the text | `ui/game/ConsoleFileDrop.kt` | PR #43 |
| Blinking text, captions, echo of sent commands | `ui/game/Console.kt` | missing |

## Input

| Feature | Android | iOS |
|---|---|---|
| Input line: send, auto-clear, separator, password masking | `ui/game/InputLine.kt` | PR #34 |
| Command history, with its sheet | `ui/game/HistorySheet.kt` | logic merged (`Core/Input/HistoryPosition.swift`); screen PR #34 |
| Command suggestions with ghost text | `ui/game/CommandSuggestions.kt`, `GhostText.kt`, `:suggest` | logic merged (`Suggest/`); screen PR #34 |
| Pinned commands on the quick bar | `ui/game/QuickBar.kt` | logic merged (`Suggest/PinnedCommands.swift`); bar PR #34 |
| Movement pad: designs, diagonals, side, over the text | `ui/game/MovementPad.kt`, `PadPlace.kt`, `ui/PlayerExits.kt` | logic merged (`Core/Input/`: `MovementKeys`, `PadDiagonals`, `PadPlace`, `MapperDirections`); screens PR #34, #39, #48, #49, #53 |
| Hardware keyboard keys to the profile's Mudlet keys, and the caret's keys | `ui/game/HardwareKeys.kt` | logic merged (`Core/Input/HardwareKeys.swift`); key handling missing |
| Keyboard shortcuts (Alt+E, Alt+P, Alt+M, Alt+C, Alt+R, Alt+W) | `ui/game/KeyboardShortcuts.kt` | logic merged, with desktop's macOS keys (Cmd+E, Cmd+P, Cmd+Opt+C, Cmd+R, Cmd+D), as an iPad's keyboard is a Mac's, less Cmd+M and Cmd+W, which iPadOS keeps; screen missing |
| Mouse and trackpad: hover, right click, wheel | `ui/game/MouseConnected.kt` | logic merged (`Core/Input/Mouse.swift`); screen missing |
| TV remote | `ui/Television.kt` | not on iOS: no Apple TV app |

## Script windows

| Feature | Android | iOS |
|---|---|---|
| User windows and mini consoles, docked and floating, borders | `ui/game/ScriptWindowsArea.kt` | logic merged (`Core/Scripts/Windows/`, `Core/Game/StartSizes.swift`); screen PR #80 |
| Labels: style sheets, rich text, links, images | `ui/game/ScriptLabel.kt` | logic merged (`Core/Labels/`, including what VoiceOver reads (`LabelReading.swift`), `Core/Scripts/Windows/`, `Core/Game/FontFamily.swift`, `Core/Game/MediaCache.swift`); screen PR #103 |
| Gauges | `ui/game/ScriptWindowsArea.kt` | logic merged (`Core/Scripts/Windows/`); screen PR #103 |
| A script's text boxes and command lines | `ui/game/ScriptTextBox.kt` | screen PR #80 |
| Tabbed frames, see-through windows | `ui/game/ScriptFrameTabs.kt`, `SeeThrough.kt` | tabbed frames PR #80; see-through windows missing |
| Button bars | `ui/game/ScriptButtonBars.kt` | logic merged (`Core/Buttons/ButtonBarLayout.swift`, `Core/Labels/ButtonStyle.swift`); screen PR #102 |
| The commands packages add | `ui/game/ScriptCommands.kt` | screen PR #102 |
| Packages' interfaces for larger screens, hidden on a phone | `:protocol` `PackageUi.kt` | logic merged (`Core/Scripts/Windows/PackageInterfaces.swift`); screen missing |
| A script's requests: file dialog, web page, clipboard | `ui/game/ScriptRequests.kt` | file copy merged (`Core/Game/ScriptFiles.swift`); the rest missing |
| Sound and the Sound button | `ui/game/SoundButton.kt` | button's logic merged (`Core/Input/SoundButton.swift`); button PR #34; playing PR #62 |
| Tabletop posture of a foldable | `ui/game/TabletopFold.kt` | not on iOS: no foldable iPhone or iPad |

## Map

| Feature | Android | iOS |
|---|---|---|
| The app's map: beside, behind or in a corner of the text, full screen | `ui/game/AppMap.kt` | logic merged (`Core/Map/`); screen PR #14, #23 |
| Pan, zoom, levels, areas; a script's mapper window | `ui/game/ScriptMap.kt`, `ui/MapMover.kt` | logic merged (`Core/Map/MapMover.swift`, `MapMoves.swift`, `MapWheel.swift`); screen PR #14, #35 |
| Room card, find a room, walk to it | `ui/MapRooms.kt` | logic merged (`Core/Map/MapRooms.swift`, `RoomSearch.swift`); screen PR #14 |
| Map info box | `ui/game/MapInfoBox.kt` | PR #14, #35 |
| Editing rooms and exits | `ui/game/MapEdit.kt` | PR #21 |
| Map files: load, save, share, the game's map download | `ui/game/MapFiles.kt`, `data/MapFileStaging.kt` | logic merged (`Core/Map/MapAutoDownload.swift`, `MapFileStaging.swift`); files PR #32 |

## Scripts and packages

| Feature | Android | iOS |
|---|---|---|
| Script library: tree, folders, search, enable, add, delete with Undo | `ui/scripts/ScriptLibraryScreen.kt` | logic merged (`Core/Scripts/`); screen PR #15 |
| An item's page and the Lua field | `ui/scripts/ScriptItemScreen.kt`, `LuaField.kt` | logic merged (`Core/Scripts/LuaEditing.swift`); screen PR #15 |
| Move an item to another folder | `ui/scripts/ScriptMoveSheet.kt` | missing |
| A trigger from a line of the game's text | `ui/scripts/TriggerFromLineScreen.kt` | logic merged (`Core/Scripts/TriggerFromLine.swift`); screen missing |
| The editor's other designs (Workbench, Recipes, One page) | `ui/scripts/designs/` | not on iOS yet: the current design comes first |
| Script help menu | `ui/scripts/ScriptHelp.kt` | PR #15 |
| Variables | `ui/scripts/VariablesScreen.kt` | logic merged (`Core/Scripts/LuaVariables.swift`); screen PR #15 |
| Error console | `ui/errors/ErrorConsoleScreen.kt` | logic merged (`Core/Scripts/ErrorConsole.swift`); screen PR #15 |
| Emergency stop | `ui/game/GameSheet.kt` | PR #36 |
| Package manager: list, install from a file, remove | `ui/packages/PackagesScreen.kt` | logic merged (`Core/Scripts/Packages/`); screen PR #78 |
| Mudlet's package repository | `ui/PackageRepositoryClient.kt` | logic merged (`Core/Scripts/Packages/`); screen PR #78 |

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
| Colour picker with a contrast preview | `ui/settings/ColourDialog.kt`, `ColourPicking.kt` | logic PR #69, #92; dialog PR #97 |
| Server encoding | `ui/settings/EncodingLabels.kt` | merged (`Core/Game/ServerEncodings.swift`); row PR #59 |
| App language | `ui/settings/AppLanguages.kt` | PR #92, #97, chosen in iOS's Settings (`docs/divergences.md`) |
| Theme: light, dark, Mudlet's sandstone | `ui/theme/` | PR #92, #97; wallpaper colours not on iOS, which has none |

## Notifications and the background

| Feature | Android | iOS |
|---|---|---|
| Staying connected away from the screen | `:engine-service` `EngineService.kt` | PR #44 |
| "New game text" and tells notifications | `:engine-service` `EngineNotifications.kt` | rules merged (`Core/Profiles/GameNotices.swift`); posting PR #64 |
| Notice that the system stopped the engine | `ui/EngineStopped.kt` | restore status merged (`Core/Game/EngineRestore.swift`); notice missing |
| Offer to report a problem after a crash | `ui/EngineCrash.kt` | missing |

## Accessibility and first steps

| Feature | Android | iOS |
|---|---|---|
| The screen reader reads new text and scripts' speech | `ui/game/Announcer.kt` | logic merged (`Core/Game/SpeechEchoes.swift`); VoiceOver PR #19, #43 |
| First game's tour | `ui/game/GameTour.kt` | missing |
| Feature callouts, shown once | `ui/FeatureCallout.kt` | rules merged (`Core/Game/CalloutRules.swift`); callouts missing |

## Help, about, reports and updates

| Feature | Android | iOS |
|---|---|---|
| About and licences | `ui/about/AboutScreen.kt`, `LicenceScreen.kt` | parser merged (`Core/About/Licences.swift`); screens PR #60 |
| Help links | `ui/about/Help.kt` | PR #60 |
| Changelog | `ui/about/ChangelogScreen.kt` | parser merged (`Core/About/ReleaseNotes.swift`); screen missing |
| Report a problem, its secrets redacted | `ui/report/ReportProblemScreen.kt` | report merged (`Core/About/ProblemReport.swift`); screen missing |
| Test build updates | `ui/about/UpdateCheck.kt`, `update/PtbUpdates.kt` | check merged (`Core/About/PtbUpdateCheck.swift`); notice missing |
| Self-test | `ui/selftest/SelfTestScreen.kt` | logic merged (`Core/About/SelfTest.swift`); screen PR #117 |
| Backup and moving to a new phone | `data/MudletBackupAgent.kt` | missing |

## Not features

The engine runs in the app's process on iOS, so Android's engine process, its socket and `:protocol`'s wire files
(`Protocol.kt`, `EngineLink.kt`, `LineFrames.kt`) are not on iOS. The contract that takes their place
(`Core/IEngine.swift` and its siblings, after Android's `native/api/`) and the fake engine
(`Packages/MudletCore/Sources/MudletCoreTesting/`) are merged; the engine is in `Engine/`, its bridge PR #41.
