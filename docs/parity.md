# Parity with Mudlet for Android

Mudlet for Android ([Mudlet/android](https://github.com/Mudlet/android)) came first. Each line is a feature a player of
Android's app sees, from its `app/` sources, and where iOS is with it: **merged** (the iOS files, on `main`, which a
release build shows), **built, not reachable** (on `main`, but nothing in a release build opens or calls it, so a player
cannot see it yet; the debug build's `-uiTestScreen` harness, `App/Sources/Debug/UITestScreens.swift`, shows some of
these to the tests), **PR #n** (open), **missing**, or **not on iOS** (with why). The app runs the live engine
(`LiveEngineControl`); a debug build launched with `-fakeEngine YES`, as most UI tests are, the fake one and its fake
game. The ports were taken from commit 9e9427083c; this list was last checked against Android's `main` at 378adea, whose
changes since 0d6a1be are a link's Unicode host (Android #363), the font of the game's text (Android #369), the start
screen (Android #368) and moving in the script editor (Android #370). Android's later changes, to keep this up to date,
are `git log 378adea..main -- app/ protocol/ suggest/ engine-service/ native/` there. The fake game,
`Engine/tests/fake_telnet.py`, is Android's at that commit, and moves with it: `scripts/check-fake-game.py` gives the
command that refreshes it.

Paths: Android's are under `app/src/main/kotlin/org/mudlet/android/` unless they name a module. `Core/` is
`Packages/MudletCore/Sources/MudletCore/` and `Suggest/` is `Packages/MudletCore/Sources/MudletSuggest/`. Where the
logic is merged and the screen is in a pull request, the line says both.

## Profiles and the games list

| Feature | Android | iOS |
|---|---|---|
| Start screen: the game in front, or the one last played, large with Play, and Reconnect while it is open and not connected; the player's other games in short rows; Add and Import under them | `ui/profiles/ProfileListScreen.kt`, `StartScreenState.kt` | merged (`App/Sources/Profiles/ProfileListView.swift`, `StartGames.swift`, `StartScreenRows.swift`), as Android #368 (22 December 2026) has it; Edit a button, a swipe and a menu; a wheel while a game loads; in a column beside the game on an iPad, where Android stands the large game beside the rest from 600dp; the profiles last used first, as the engine keeps them in `profile-order.json` (`Engine/host/ProfileStore.cpp`, as Android's) |
| Find a game: Mudlet's listed games on a page of their own, with a search, where a player with none starts; a tap connects, hidden by a swipe and shown again | `ui/profiles/DefaultGames.kt`, `HiddenGames.kt` | merged (`App/Sources/Profiles/ListedGames.swift`, `ListedGameDetail.swift`, `HiddenGames.swift`), sorted by name, with Show on a hidden one's row; Undo after hiding, Connect in a game's details, and that the game is still there after its profile is deleted, #218 |
| Profile editor: host, port, TLS, auto-login, the pad's diagonal directions, proxy (the encoding is in the settings) | `ui/profiles/ProfileEditor.kt` | merged (`App/Sources/Profiles/ProfileEditor.swift`, `Core/Profiles/PasswordStore.swift`); a proxy while open, and Open offline, merged (`App/Sources/Profiles/ProxyForm.swift`, `ProfileEditor.swift`) |
| Copy a profile, or its settings only | `ui/profiles/ProfileCopy.kt`, `data/ProfileFolderCopy.kt` | logic merged (`Core/Profiles/ProfileFolderCopy.swift`); screen merged (#98, `App/Sources/Transfer/ProfileCopySection.swift`) |
| Export and import a profile as desktop's .zip, with a preview | `ui/profiles/ProfileExport.kt`, `ProfileImport.kt`, `data/ProfileArchive.kt` | logic merged (`Core/Profiles/ProfileArchive.swift`); screens merged (#98, `App/Sources/Transfer/ProfileExportSection.swift`, `ProfileImport.swift`) |
| A profile's .zip dropped on the start screen | `ui/profiles/ProfileFileDrop.kt` | merged (#236, `App/Sources/Transfer/ProfileFileDrop.swift`, `ProfileTransfers.dropped`) |
| Delete a profile | `ui/profiles/ProfileEditor.kt` | merged (`App/Sources/Profiles/ProfileEditor.swift`) |
| Profile editor: a warning under the password that it goes unencrypted while TLS is off | `ui/profiles/ProfileEditor.kt` | merged (#200) |
| Profile editor: Close game, where deleting needs the game closed, asking first while it is connected or connecting | `ui/profiles/ProfileEditor.kt`, `ui/game/CloseGame.kt` | merged (#200) |
| telnet:// and telnets:// links from other apps | `ui/profiles/TelnetLink.kt`, `GameLinkPrompt.kt` | logic merged (`Core/Profiles/TelnetLink.swift`), a Unicode host read as desktop's Qt reads it, as on Android (#363), and "_" taken, which Android refuses (`docs/architecture.md`, "Telnet links"); opened from other apps merged (#98, `App/Sources/Transfer/GameLinkPrompt.swift`, `ProfileTransfers.opened`), an open game whose connection ended connected again |
| A profile's logs: view, share, delete | `ui/profiles/ProfileLogs.kt`, `data/LogFiles.kt` | names merged (`Core/Game/LogNaming.swift`); files merged (`Core/Input/LogFiles.swift`); the list merged in Game options (#52), and in the profile editor, with delete, which Android lacks (#212, `App/Sources/GameExtras/LogList.swift`) |

## Connection

| Feature | Android | iOS |
|---|---|---|
| Connect, reconnect, disconnect, stop connecting | `ui/game/GameMenu.kt`, `GameSheet.kt` | merged (`App/Sources/Game/Connection.swift`, `GameView.swift`); the game menu's "Stop connecting to …" while a connect is under way, merged (#206) |
| Connection banner and state | `ui/game/ConnectionBanner.kt`, `ConnectionState.kt` | state merged (`Core/Game/ConnectionState.swift`), with the banner for a dropped or failed connection (`App/Sources/Game/GameView.swift`); the banner while Mudlet reconnects or retries by itself, with "Stop" and "Reconnect now", merged (#206, `Core/Game/ConnectionWatch.swift`, `App/Sources/Game/GameView.swift`) |
| A refused certificate's facts, and the switches that would let it through | `ui/CertificateFacts.kt` | logic merged (`Core/Game/CertificateFacts.swift`); question merged (`App/Sources/Game/CertificateQuestion.swift`), and the Security page's (`SettingsPageView`) |
| The game's offer of a secure port | `ui/game/GameScreen.kt` | merged (`App/Sources/Game/GameView.swift`) |
| The refused certificate question's Game settings, for a certificate only "Ignore all certificate errors" lets through | `ui/game/GameScreen.kt` | merged (#200) |
| Lag | `ui/game/GameSheet.kt` | merged (`Core/Game/TimeStamps.swift`, `App/Sources/GameExtras/GameControls.swift`) |
| A notice that a changed game's details apply at the next connection | `ui/settings/SettingsNotices.kt` | merged (`App/Sources/Notices/ConnectionNotices.swift`, #81), on the settings (`App/Sources/Settings/SettingsView.swift`) |
| Mudlet on your PC: play the game open in Mudlet on a PC or server, paired by its link | `ui/remote/`, `:protocol` `RemotePairing.kt`, `RemoteLink.kt` (Android #367, not merged) | built, not reachable; the pairing link, the messages, reconnecting, the PC as an engine and the kept pairing merged (`Core/Remote/`), the data channel (`Packages/MudletRtc`), and the pairing and game screens (`App/Sources/Remote/`), opened from the start screen in debug builds and the one to try it with (`docs/remote-play.md`) only, with a scanner for the QR code, where Android takes a link shared from another app |

## Several games at once

| Feature | Android | iOS |
|---|---|---|
| Game sheet: the open games, switch, close, open another, at most four | `ui/game/GameSheet.kt`, `GameTitle.kt` | logic merged (`Core/Profiles/OpenGames.swift`); sheet merged (`App/Sources/Games/GameSwitcherSheet.swift`), shown from the title and Games… (#134); the front game's own controls, which Android has in this sheet, are in the game menu and Game options, its address too; Connect, which Android has in its title bar while disconnected, is in the banner's place (`NotConnectedBar`); a fifth game refused wherever it is opened (`App/Sources/Engine/AppEngine.swift`) |
| Switch games by a swipe of the name, or Ctrl+Tab | `ui/game/GameSwipe.kt`, `KeyboardShortcuts.kt` | logic merged (`Core/Input/GameSwipe`, `GameShortcuts`); a tap, the swipe and VoiceOver's actions merged (`App/Sources/Games/GameSwitcherTitle.swift`, #87, #134); Ctrl+Tab and ⌘1–9 merged (`App/Sources/Game/GameCommands.swift`, #134); the caret key beside them merged (#261) |

## The game's text

| Feature | Android | iOS |
|---|---|---|
| Main console: ANSI colours, styles, scrollback, scroll thumb | `ui/game/Console.kt`, `ui/AnsiText.kt` | logic merged (`Core/Console/`: `ConsoleText`, `ConsoleCells`, `ConsoleLine`, `LineUpdates`, `ScrollThumb`, `ScrollbackBudget`); the game screen, its colours and scrollback merged (`App/Sources/Game/GameView.swift`, `ConsoleRendering.swift`); the main console's own view merged (#135) |
| The screen keeps the game's Scrollback length, up to what the device's memory allows | `ui/ProfileSession.kt` | merged (`Core/Console/ScrollbackTrim.swift`, `App/Sources/Game/GameSession.swift`): `ScrollbackBudget.maxLines` caps it, as the engine runs in the app's process, where Android's UI has a Java heap of its own (Android's `ScrollbackBudget.screenLines`) |
| Jump to the newest line, with a count of new lines | `ui/game/JumpToNewest.kt` | spot merged (`Core/Console/JumpSpot.swift`); button merged (`App/Sources/Game/GameView.swift`), in the main console's own view (`App/Sources/Console/ConsoleView.swift`, #135) |
| Select, copy and share the game's text | `ui/game/ConsoleSelection.kt` | logic merged (`Core/Console/LineSelection.swift`); sheet merged (#88); a mouse's drag on the console (`ConsoleMouseDrag`, `LineSelectionBar`) |
| Links in the game's text: tap, menus, hover tips | `ui/game/ConsoleLine.kt`, `ui/ConsoleLinksClient.kt` | logic merged (`Core/Console/ConsoleLinks.swift`, `Core/Input/MainConsoleLinks.swift`); screen merged (#135), a line's tool tips and menus rather than the link's under the pointer; one that sends GMCP while it is off says why nothing was sent, as desktop, where Android says nothing (`Core/Input/UnsentLink.swift`) |
| Search the game's text | `ui/game/ConsoleSearch.kt` | logic merged (`Core/Console/ScrollbackSearch.swift`, `Core/Input/ConsoleSearch.swift`); bar merged (`App/Sources/GameExtras/ConsoleSearchBar.swift`), its matches marked in the text (`ConsoleText.marked`) |
| Pinch to zoom the text | `ui/ConsoleZoomClient.kt` | logic merged (`Core/Console/ConsoleZoom.swift`), sizes kept (`Core/Console/ConsoleZooms.swift`, #109); the main console's gesture merged (#135); a script's console's pinch, two-finger double tap and VoiceOver's actions merged (#283) |
| Timestamps | `ui/game/TimeStamps.kt` | merged (`Core/Game/TimeStamps.swift`); switch merged (`App/Sources/GameExtras/GameControls.swift`); shown in the console, merged (#135) |
| Files and links dropped on the text | `ui/game/ConsoleFileDrop.kt` | merged (`Core/Input/ConsoleDrop.swift`, `App/Sources/GameExtras/ConsoleFileDrop.swift`) |
| Blinking text, captions, echo of sent commands | `ui/game/Console.kt` | merged (`App/Sources/Console/ConsoleRendering.swift`, #126; captions and the echo are the engine's own lines; an open game's own switch on its Accessibility settings page, from the game menu) |

## Input

| Feature | Android | iOS |
|---|---|---|
| Input line: send, auto-clear, separator, password masking | `ui/game/InputLine.kt` | merged (`App/Sources/Input/`); auto-clear, off for a game by its `AppSetting.clearInputAfterSend`, merged (#259); a line kept or brought back from the history selected whole ("Highlight history") |
| Command history, with its sheet | `ui/game/HistorySheet.kt` | logic merged (`Core/Input/HistoryPosition.swift`); sheet merged (`App/Sources/Input/HistorySheet.swift`) |
| Command suggestions with ghost text | `ui/game/CommandSuggestions.kt`, `GhostText.kt`, `:suggest` | logic merged (`Suggest/`); screen merged (`App/Sources/Input/`) |
| Pinned commands on the quick bar | `ui/game/QuickBar.kt` | logic merged (`Suggest/PinnedCommands.swift`); bar merged (`App/Sources/Input/QuickBar.swift`) |
| Movement pad: designs, diagonals, side, over the text | `ui/game/MovementPad.kt`, `PadPlace.kt`, `ui/PlayerExits.kt` | logic merged (`Core/Input/`: `MovementKeys`, `PadDiagonals`, `PadPlace`, `MapperDirections`, `PlayerExits`); pad merged (`App/Sources/Input/MovementPad.swift`, `GameInputArea.swift`), with the Classic, Thumb and Swipe designs, each game's diagonals and the pad over the text (`GameMovementPad.swift`, #39); the Room exits design merged (`App/Sources/Input/MovementPad.swift`, `Core/Input/PlayerExits.swift`), the Thumb pad's fold merged (#53) |
| Hardware keyboard keys to the profile's Mudlet keys, and the caret's keys | `ui/game/HardwareKeys.kt` | logic merged (`Core/Input/HardwareKeys.swift`, `BoundKeyCommand.swift`); bound keys merged (#96); the caret's keys merged (#261) (`App/Sources/Input/BoundKeys.swift`, `App/Sources/Console/ConsoleView.swift`); Enter's menu of the caret's line merged (#264) |
| Keyboard shortcuts (Alt+E, Alt+P, Alt+M, Alt+C, Alt+R, Alt+W) | `ui/game/KeyboardShortcuts.kt` | logic merged, with desktop's macOS keys (Cmd+E, Cmd+P, Cmd+Opt+C, Cmd+R, Cmd+D), as an iPad's keyboard is a Mac's, less Cmd+M and Cmd+W, which iPadOS keeps; Cmd+F, Cmd+R, Cmd+D, Cmd+E, Ctrl+Tab and Cmd+1–9 merged in the Game menu (`App/Sources/Game/GameCommands.swift`); Ctrl+R merged (#96); Cmd+P and Cmd+Opt+C merged in the Game menu (#260); every key in `docs/keyboard-shortcuts.md` |
| Mouse and trackpad: hover, right click, wheel | `ui/game/MouseConnected.kt` | logic merged (`Core/Input/Mouse.swift`); right click's line menu merged (#99); hover over a line's links merged (#135); the wheel's rows on the main console merged (#262) (`App/Sources/Console/ConsoleWheelScroll.swift`), a trackpad's scroll left as iOS's; a script's console's wheel merged (#265) (`App/Sources/ScriptWindows/WindowViews.swift`) |
| TV remote | `ui/Television.kt` | not on iOS: no Apple TV app |

## Script windows

| Feature | Android | iOS |
|---|---|---|
| User windows and mini consoles, docked and floating, borders | `ui/game/ScriptWindowsArea.kt` | logic merged (`Core/Scripts/Windows/`, `Core/Game/StartSizes.swift`); screen merged (`App/Sources/ScriptWindows/`, round the game screen's console by `ScriptWindowsArea.swift`, with the window switcher); the sizes the next profile opened starts with (`Core/Game/StartSizesKeeper.swift`), but for one the engine restores as it starts; pinched sizes' logic merged (`Core/Console/ConsoleZooms.swift`, #109), their gestures and VoiceOver's actions merged (#283) |
| Labels: style sheets, rich text, links, images, clicks | `ui/game/ScriptLabel.kt` | logic merged (`Core/Labels/`, `Core/Scripts/Windows/`, `Core/Game/FontFamily.swift`, `Core/Game/MediaCache.swift`); screen merged (`App/Sources/ScriptWindows/LabelView.swift`), as the user windows, with a finger's touches and a mouse's (`LabelTouches.swift`, `Core/Scripts/Windows/LabelTouch.swift`); a mouse's hover not tried on an iPad by hand yet, as the simulator drops most of a UI test's |
| Gauges | `ui/game/ScriptWindowsArea.kt` | logic merged (`Core/Scripts/Windows/`); screen merged (its labels, `App/Sources/ScriptWindows/LabelView.swift`), as the user windows |
| A script's text boxes and command lines | `ui/game/ScriptTextBox.kt` | merged (`App/Sources/ScriptWindows/WindowViews.swift`), as the user windows |
| Tabbed frames, see-through windows | `ui/game/ScriptFrameTabs.kt`, `SeeThrough.kt` | tabbed frames merged (`App/Sources/ScriptWindows/`), as the user windows, and a window's own background alpha; `SeeThrough.kt`'s see-through jump-to-newest button merged (`Core/Console/SeeThrough.swift`, `App/Sources/Game/SeeThroughButtonStyle.swift`, #134); the movement pad over the text's by `SeeThrough.padResting`, a finger or a pointer on it, merged (#263); the keyboard's focus in it not on iOS: only a hardware keyboard gives a control the focus there, and the pad shows with none attached (`MovementPadLayout.shown`), where on Android a TV remote's D-pad gives it one |
| Button bars | `ui/game/ScriptButtonBars.kt` | logic merged (`Core/Buttons/ButtonBarLayout.swift`, `Core/Labels/ButtonStyle.swift`); screen merged (`App/Sources/ScriptWindows/ButtonBarsView.swift`, round the game screen's script windows) |
| The commands packages add | `ui/game/ScriptCommands.kt` | merged (`App/Sources/ScriptWindows/CommandsMenu.swift`, the game screen's Extensions button in its title bar) |
| Packages' interfaces for larger screens, hidden on a phone | `:protocol` `PackageUi.kt` | logic merged (`Core/Scripts/Windows/PackageInterfaces.swift`), the game screen leaving them out (`App/Sources/ScriptWindows/ScriptWindowsArea.swift`); shown anyway merged (`App/Sources/Packages/PackagesView.swift`, #121), in the package manager |
| A script's requests: file dialog, web page, clipboard | `ui/game/ScriptRequests.kt` | file copy merged (`Core/Game/ScriptFiles.swift`); web page rules merged (`Core/Game/ScriptWebPages.swift`); the clipboard, the page opener and the file prompt merged (`App/Sources/ScriptRequests/`); the file dialog's request merged (#132) |
| Sound and the Sound button | `ui/game/SoundButton.kt` | button's logic merged (`Core/Input/SoundButton.swift`); button merged (`App/Sources/GameExtras/SoundButton.swift`); playing merged in the engine (#62), which the app runs on |
| Tabletop posture of a foldable | `ui/game/TabletopFold.kt` | not on iOS: no foldable iPhone or iPad |

## Map

| Feature | Android | iOS |
|---|---|---|
| The app's map: beside, behind or in a corner of the text, full screen | `ui/game/AppMap.kt` | logic merged (`Core/Map/`); in front, beside, behind the text and in the corner (`App/Sources/Map/MapScreen.swift`, `MapBehindTextView.swift`, and `GameMapLayers.swift`, which lays them round the console, #91), on the game screen from the title bar's `MapToggleButton` and the game menu's Map item #202 |
| Pan, zoom, levels, areas; a script's mapper window | `ui/game/ScriptMap.kt`, `ui/MapMover.kt` | logic merged (`Core/Map/MapMover.swift`, `MapMoves.swift`, `MapWheel.swift`); screen on the game screen as the app's map (`App/Sources/Map/MapScreen.swift`, `MapCanvas.swift`); a script's mapper window merged, drawn by the script windows' host on the game screen (`App/Sources/Map/ScriptMapperWindow.swift`, `ScriptMapView.swift`); in its corner of the game area, grown when small, with its panel beside it on request (`Core/Map/ScriptMapperCorner.swift`, `MapCorner.swift`), and as a page of the dock, merged; a drag's glide when let go quickly #195; a double tap whose second touch drags zooms about the finger (`Core/Map/MapSecondTouch.swift`); the mouse wheel's zoom about the pointer, by a notch's points guessed until measured on a device with a mouse (`MapWheel.pointsANotch`) |
| Room card, find a room, walk to it | `ui/MapRooms.kt` | logic merged (`Core/Map/MapRooms.swift`, `RoomSearch.swift`); screen on the game screen as the app's map (`App/Sources/Map/RoomCard.swift`); the search's walk buttons, distances and area filter #192 |
| Map info box | `ui/game/MapInfoBox.kt` | on the game screen as the app's map (`App/Sources/Map/MapScreen.swift`); in a script's mapper window merged, under its panel's buttons, in its corner's panel and on its dock page (`App/Sources/Map/ScriptMapView.swift`) |
| Editing rooms and exits | `ui/game/MapEdit.kt` | on the game screen as the app's map (`App/Sources/Map/MapEdit.swift`, #21) |
| Map files: load, save, share, the game's map download | `ui/game/MapFiles.kt`, `data/MapFileStaging.kt` | logic merged (`Core/Map/MapAutoDownload.swift`, `MapFileStaging.swift`); files on the game screen as the app's map (`App/Sources/Map/MapTransfers.swift`, #32), shared through the share sheet, whose end says nothing more, where Android says "Map ready to share"; the game's map by itself #94, with its notice on the game screen #210; a file loads and saves while the app goes on, its progress shown and Cancel stopping a JSON map |

## Scripts and packages

| Feature | Android | iOS |
|---|---|---|
| Script library: tree, folders, search, enable, add, delete with Undo | `ui/scripts/ScriptLibraryScreen.kt` | logic merged (`Core/Scripts/`); screen merged (`App/Sources/Scripts/ScriptLibraryView.swift`), from the game screen's title bar and Command-E (`App/Sources/Game/GameView.swift`); an item beside the library on an iPad where the window is wide (`ScriptsBeside.swift`) |
| An item's page and the Lua field | `ui/scripts/ScriptItemScreen.kt`, `LuaField.kt` | logic merged (`Core/Scripts/LuaEditing.swift`); screen merged (`App/Sources/Scripts/ScriptItemView.swift`, `LuaField.swift`), from the script library; the field's lines numbered and none wrapped (`LuaEditorView.swift`), with Android's keys over the keyboard and snippets after them |
| Move an item or a folder, a package's own too, to another folder, or up and down where it is | `ui/scripts/ScriptMoves.kt`, `ScriptMoveSheet.kt` | logic merged (`Core/Scripts/ScriptTree.swift`, `ScriptLibrary.swift`); screen merged (`App/Sources/Scripts/ScriptMoves.swift`), as Android #370 has it, in every design: from the menu a touch held on a row opens, VoiceOver's actions on the row, and the item's page, whose menu Workbench has on its Settings tab, where Android's is over both; no line over Workbench's tree says to hold a row, as its folders' buttons and the pages have the moves too |
| A trigger from a line of the game's text | `ui/scripts/TriggerFromLineScreen.kt` | logic merged (`Core/Scripts/TriggerFromLine.swift`); screen merged (`App/Sources/Scripts/TriggerFromLineView.swift`, #79); opened from a line's menu and VoiceOver's action on the line, merged (#246) (`ConsoleLineMenu`) |
| The editor's other designs (Workbench, Recipes, One page) | `ui/scripts/designs/` | Workbench's library (`WorkbenchLibrary`) and its item page (`WorkbenchItemView`): the Lua on one tab and the rest on another; One page (`OnePageLibrary`), its items unfolded in the list (`OnePagePlace`), and closing the library keeps Lua changed so that it does not compile as a draft, where Android saves it with no notice left to say so; Recipes (`RecipesLibrary`), its kinds on a bar and its folders as pages in place of Android's drawer, each part of an item a page of its own over its overview, its Lua in the same numbered field as the other designs'. The setting, `scriptEditorDesign`, is last on Appearance and on the library's last row (`EditorDesignRow`), |
| Script help menu | `ui/scripts/ScriptHelp.kt` | merged (`App/Sources/Scripts/ScriptHelpMenu.swift`), from the script library |
| Variables | `ui/scripts/VariablesScreen.kt` | logic merged (`Core/Scripts/LuaVariables.swift`); screen merged (`App/Sources/Scripts/VariablesView.swift`), from the script library |
| Error console | `ui/errors/ErrorConsoleScreen.kt` | logic merged (`Core/Scripts/ErrorConsole.swift`); screen merged (`App/Sources/Scripts/ErrorConsoleView.swift`), from the script library, its errors kept by the game's session while the library is closed |
| Emergency stop | `ui/game/GameSheet.kt` | merged (`App/Sources/GameExtras/GameControls.swift`), its sign in the game's title (`App/Sources/Games/GameSwitcherTitle.swift`) |
| Package manager: list, install from a file, remove | `ui/packages/PackagesScreen.kt` | logic merged (`Core/Scripts/Packages/`); screen merged (`App/Sources/Packages/PackagesView.swift`), from the game menu's Packages of … as on Android |
| Mudlet's package repository | `ui/PackageRepositoryClient.kt` | logic merged (`Core/Scripts/Packages/`); screen merged (`App/Sources/Packages/PackagesView.swift`), in the package manager |

## Logs and replays

| Feature | Android | iOS |
|---|---|---|
| Logging: HTML or text, timestamps, file names | `data/LogNaming.kt`, `LogFiles.kt` | names merged (`Core/Game/LogNaming.swift`); files merged (`Core/Input/LogFiles.swift`); options merged in Settings (#59); the logs list merged in Game options (#52) and on the Logging page |
| Record, share and play a replay | `ui/game/ReplayRecording.kt`, `ReplayPlayback.kt` | record and play merged (`App/Sources/GameExtras/ReplayBar.swift`, `GameControls.swift`); share merged (#90) |

## Settings

| Feature | Android | iOS |
|---|---|---|
| Settings pages, per game or for the app | `ui/settings/SettingsScreen.kt`, `data/Settings.kt` | model merged (`Core/Settings/`); screens merged (`App/Sources/Settings/`, #59), opened from the start screen with every open game's pages, and from the game menu with the game's and the app's; Clear stored media (`Core/Game/MediaCache.swift`); a page reads its values again as it opens |
| Settings search | `ui/settings/SettingsSearch.kt` | merged (`App/Sources/Settings/SettingsView.swift`, `SettingsSearch.swift`) |
| Colour picker with a contrast preview | `ui/settings/ColourDialog.kt`, `ColourPicking.kt` | logic merged (`Core/Appearance/ColourPreview.swift`, #92; `Core/Settings/ColourPicking.swift`, #69); dialog merged (`App/Sources/Appearance/ColourDialog.swift`, #97) |
| Font of the game's text: the device's, two of Mudlet's, or a file the player adds (Mudlet/android#369) | `ui/ConsoleFonts.kt`, `ui/settings/FontRow.kt`, `data/FontFile.kt`, `data/FontStore.kt` | `Core/Settings/ConsoleFontChoice.swift`, `FontFile.swift`, `FontStore.swift`; `App/Sources/Console/ConsoleFonts.swift`, `App/Sources/Appearance/FontRow.swift` |
| Server encoding | `ui/settings/EncodingLabels.kt` | merged (`Core/Game/ServerEncodings.swift`, `App/Sources/Settings/`) |
| App language | `ui/settings/AppLanguages.kt` | logic merged (`Core/Appearance/AppLanguages.swift`); the Language row merged (`App/Sources/Appearance/AppLanguageRow.swift`, #97), chosen in iOS's Settings (`docs/divergences.md`); the app's text in Android's languages by `App/Scripts/import-android-translations.py` (CONTRIBUTING.md, "Translations") |
| Theme: light, dark, Mudlet's sandstone | `ui/theme/` | colours merged (`Core/Appearance/MudletColourScheme.swift`); the tint merged (`App/Resources/Assets.xcassets/AccentColor.colorset`, #97); wallpaper colours not on iOS, which has none |

## Notifications and the background

| Feature | Android | iOS |
|---|---|---|
| Staying connected away from the screen | `:engine-service` `EngineService.kt` | logic merged (`Core/Profiles/AwayFromScreen.swift`); the app's part merged (#85, `App/Sources/Background/BackgroundSession.swift`, `BackgroundTime.swift`) |
| "New game text" and tells notifications | `:engine-service` `EngineNotifications.kt` | merged (#187, `Core/Profiles/GameNotices.swift`, `App/Sources/Notifications`): tells, each game's new text while away, a tap opening the game |
| Asking to notify, explained first | `ui/MainActivity.kt` (`NotificationsExplanation`) | merged (#187), as the app starts; iOS asks only once, so not again after a refusal as Android may |
| Notice that the system stopped the engine | `ui/EngineStopped.kt` | merged (#72; shown where games were connected, `LaunchNotices.follow`), with how the last run ended (`Core/Game/AppRuns.swift`), without Android's Battery settings, which iOS has nothing like |
| Offer to report a problem after a crash | `ui/EngineCrash.kt` | merged (#72); the offer's Report opens Report a problem, as Android's (#226, `App/Sources/Support/CrashReport.swift`); a crash away from the screen too, by iOS's own report of it, which a problem report holds (`App/Sources/Support/CrashReports.swift`) |
| How bringing the games back after a kill went | `protocol/.../EngineRestore.kt`, `ui/EngineClient.kt` | an alert where no game came back to tell it: Mudlet gave up after three times in ten minutes, or could not open one (`AppEngine.restoreTold`). The connection's part is the game's own banner's, where Android adds a line to the front game's text for each phase |

## Accessibility and first steps

| Feature | Android | iOS |
|---|---|---|
| The screen reader reads new text, scripts' speech and their `announce()`, a background game's with its name | `ui/game/Announcer.kt`, `ui/ProfileSession.kt` | logic merged (`Core/Game/SpeechEchoes.swift`); new text merged (`App/Sources/Game/GameView.swift`); scripts' speech merged (#43); their two settings, and the front game read with any screen up (`FrontGameSpeech`); `announce()` merged (#188, `Core/Game/ScriptAnnouncement.swift`) |
| Asked on the first run with a screen reader whether to tell games | `ui/AppNavigation.kt` | merged (`App/Sources/Profiles/ScreenReaderOffer.swift`) |
| A new connection state, and the game after a switch, said by the screen reader | `ui/game/GameScreen.kt` | merged (`App/Sources/Game/GameView.swift`, `App/Sources/Games/GameSwitcherText.swift`) |
| "New activity in" a game behind that asks for the player, said by the screen reader | `ui/ProfileSession.kt` | merged (`App/Sources/Game/GameSession.swift`) |
| The game title's Reconnect and Disconnect for the screen reader | `ui/game/GameTitle.kt` | merged (`App/Sources/Games/GameSwitcherTitle.swift`) |
| First game's tour | `ui/game/GameTour.kt` | merged (#74, #240, `App/Sources/Notices/GameTour.swift`), on the game screen and taken again from Help and about |
| Feature callouts, shown once | `ui/FeatureCallout.kt` | rules merged (`Core/Game/CalloutRules.swift`); callouts merged (`App/Sources/Notices/FeatureCallouts.swift`); the game's name's on the game screen, merged (#241) |

## Help, about, reports and updates

| Feature | Android | iOS |
|---|---|---|
| About and licences | `ui/about/AboutScreen.kt`, `LicenceScreen.kt` | parser merged (`Core/About/Licences.swift`); screens merged (`App/Sources/About/AboutView.swift`, `LicenceView.swift`), opened from the start screen's top bar, the game menu and Command-?; the engine's version and commit, the source of that Mudlet, and how to rebuild the app with another Qt, merged (#243) (`EngineInfo`, #242); the licences of the engine's libraries and of the code inside Qt (`docs/licences.md`) |
| Help links | `ui/about/Help.kt` | merged (`App/Sources/About/AboutView.swift`) |
| Changelog | `ui/about/ChangelogScreen.kt` | parser merged (`Core/About/ReleaseNotes.swift`); screen merged (`App/Sources/Support/ChangelogView.swift`), in Help and about |
| Report a problem, its secrets redacted | `ui/report/ReportProblemScreen.kt` | report merged (`Core/About/ProblemReport.swift`); screen merged (`App/Sources/Support/ReportProblemView.swift`), in Help and about; its header has the engine's version and commit and how the last run ended, where Android's has the last 8 exits, which iOS gives no app |
| Test build updates | `ui/about/UpdateCheck.kt`, `update/PtbUpdates.kt` | check merged (`Core/About/PtbUpdateCheck.swift`); where updates come from merged (`App/Sources/Support/UpdatesSection.swift`), in Help and about |
| Self-test | `ui/selftest/SelfTestScreen.kt` | logic merged (`Core/About/SelfTest.swift`); screen merged, debug builds only, opened from the start screen (#152, `App/Sources/Support/SelfTestView.swift`) |
| Backup and moving to a new phone | `data/MudletBackupAgent.kt` | logic merged (`Core/Profiles/BackupScope.swift`, #100); the app's part merged (#101, `App/Sources/Transfer/AppBackup.swift`), marking again after each save away from the screen (#234) |

## Gaps with desktop, the same on Android

What desktop Mudlet shows a game's text with and both phone apps do not; each to close on both together.

| Gap | Android | iOS |
|---|---|---|
| Overlined text (SGR 53) is drawn without its line | `ui/AnsiText.kt` | drawn: `ConsoleSpan.overline` (`Core/Console/ConsoleText.swift`, #214) marks it, and `ConsoleTextRenderer` (`App/Sources/Console/ConsoleRendering.swift`) draws its line as desktop's `TTextEdit` does, merged (#135) |
| Text with no background of its own, in the console's background colour, is lifted to grey, which desktop does not do, and the lift ignores a console background that is itself that grey | `ui/AnsiText.kt`, which also lifts before reverse swaps the colours, so reversed black draws grey cells | the same, before reverse for a run with no background of its own; reverse otherwise as desktop's (`Core/Console/ConsoleText.swift`, `spans`, #214) |

## Not features

The engine runs in the app's process on iOS, so Android's engine process, its socket and `:protocol`'s wire files
(`Protocol.kt`, `EngineLink.kt`, `LineFrames.kt`) are not on iOS. The few of their messages that
Mudlet on a PC speaks are in `Core/Remote/RemoteMessages.swift`. The contract that takes their place
(`Core/IEngine.swift` and its siblings, after Android's `native/api/`) and the fake engine
(`Packages/MudletCore/Sources/MudletCoreTesting/`) are merged; the engine is in `Engine/`, with its bridge to Swift
(`Engine/bridge`, `Engine/Swift`), and runs the app.
