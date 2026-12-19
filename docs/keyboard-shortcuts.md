# Keyboard shortcuts

Every key the app takes from a hardware keyboard, in one place: the input lane owns this list, and a shortcut is added
here before it is added in code, so no two screens take the same key and none takes one iPadOS keeps for itself.

A key on a button inside a toolbar's menu works only while that menu is open, so the game screen's shortcuts are in
the app's Game menu (`App/Sources/Game/GameCommands.swift`), which iPadOS 26 also shows in its menu bar. The game
screen's keys are desktop Mudlet's macOS ones (`mudlet.cpp`, where Qt's Control is Command), from MudletCore's
`GameShortcuts`, not Android's Alt ones: an iPad's keyboard is a Mac's, and Option with a letter types there.

## iPadOS's own, left alone

⌘H (Home Screen), ⌘Space (search), ⌘Tab (switch apps), ⇧⌘3 and ⇧⌘4 (screenshots), the Globe key's combinations, and in
iPadOS 26's menu bar ⌘W (Close Window) and ⌘M (Minimize). Desktop's ⌘W (close the game) and ⌘M (the map) are therefore
not taken; the game sheet and the map are reached from the game menu instead.

## The game screen

| Keys | What they do | Where |
|---|---|---|
| A key the profile binds | The binding (`pressKey`), before any key below but ⌘E, ⌘P, ⌥⌘C, ⌘R and ⌘D, as on desktop, where its main window's keys beat a binding: binding ↑ gives up the history's step | `BoundKeys` |
| ⌘F | Search the game's text, or back to the search field | the app's Game menu (`GameCommands`) |
| ⌘G, ⇧⌘G | The next and previous match, while the search bar is open | search bar |
| Esc | Close the search bar, a sheet or the history | search bar, sheets |
| Return | Close Game options | Game options |
| ⌃R | The command history, unless the profile binds ⌃R | input line |
| ⌘R | Reconnect | the app's Game menu |
| ⌘D | Disconnect | the app's Game menu |
| ⌘E | The scripts | the app's Game menu |
| ⌘P | The game's settings and the app's | the app's Game menu |
| ⌥⌘C | The open games | the app's Game menu |
| ⌃Tab, ⌃⇧Tab | The next and previous game, none past either end | the app's Game menu |
| ⌘1 to ⌘9 | The open game of that number | the app's Game menu |
| ⌘↓ | Jump to the newest line, while scrolled back | console, and the input line, which passes it on |
| ↑, ↓ | The earlier and later command | input line |
| Tab | Complete the word, unless the caret key is Tab | input line |
| → at the end of the line | Take the suggestion | input line |
| Return | Send | input line |

Not taken yet: the caret key (Tab, ⌃Tab or F6, the profile's choice).

## Elsewhere

| Keys | What they do | Where |
|---|---|---|
| ⌘N | Add a game | profile list |
| ⌘, | Settings | profile list |
| ⌘F | Search the settings | settings |
| ⌘F | Search the scripts | scripts |
| ⌘N, ⇧⌘N | A new item, and a new folder (a new menu for buttons) | scripts |
| ⌘S | Apply | a script's editor |
| ⌘F, ⇧⌘R | Search and refresh the variables | variables |
| ⌘S | Save | profile editor |
| ⌘−, ⌘= | Zoom the map out and in | map (map lane) |
| ⌘F | Find a room | map (map lane) |
| ⌘L | Follow the player again, once the map was moved away | map (map lane) |
| Return, Esc | A sheet's default and cancel buttons, where it has them | sheets |
