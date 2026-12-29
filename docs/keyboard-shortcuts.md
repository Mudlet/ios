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

Nor is ⌘?, the key for help on a Mac: on an iPad it opens iPadOS's own Help menu, with the app's Help and about one
step further, and the app is never given the key; on an iPhone it opens nothing. Help is ⇧⌘H instead, which iOS leaves
to the app though ⌘H is its own; on a Mac, Simulator.app has it too, for Device > Home.

## The game screen

| Keys | What they do | Where |
|---|---|---|
| A key the profile binds | The binding (`pressKey`), before any key below but ⌘E, ⌘P, ⌥⌘C, ⌘R, ⌘D and the caret key, as on desktop, where its main window's keys beat a binding: binding ↑ gives up the history's step | `BoundKeys` |
| ⌘F | Search the game's text, or back to the search field | the app's Game menu (`GameCommands`) |
| ⌘G, ⇧⌘G | The next and previous match, while the search bar is open | search bar |
| Esc | End the selection of lines, else close the search bar, a sheet or the history, or hide a map's controls | selection bar, search bar, sheets, map |
| ⌘C | Copy the lines selected with the mouse, while there are some, before the input line's own text, as on desktop; in Select text, the lines selected there | selection bar and Select text, and the input line, which passes it on |
| ⌘A | Select every line, while some are selected and the input line, which selects its own text, has not the focus; in Select text, always | selection bar and Select text, to which the input line passes it on |
| Return | Close Game options | Game options |
| ⌃R | The command history, unless the profile binds ⌃R | input line |
| ⌘R | Reconnect | the app's Game menu |
| ⌘D | Disconnect | the app's Game menu |
| ⌘E | The scripts | the app's Game menu |
| ⌘P | The game's settings and the app's | the app's Game menu |
| ⌥⌘C | The open games | the app's Game menu |
| ⌃Tab, ⌃⇧Tab | The next and previous game, none past either end; ⌃Tab not while it is the caret key | the app's Game menu |
| ⌘1 to ⌘9 | The open game of that number | the app's Game menu |
| ⌘↓ | Jump to the newest line, while scrolled back and the caret is off | console, and the input line, which passes it on |
| ↑, ↓ | The earlier and later command | input line |
| Tab | Complete the word, unless the caret key is Tab | input line |
| → at the end of the line | Take the suggestion | input line |
| Esc | Select the line whole, for typing to replace, and start its history from the newest again, as on desktop, once nothing above takes Esc | input line |
| Esc | Empty the password, or once it is empty put the input line back, as on desktop, once nothing above takes Esc | password field |
| Return | Send | input line |
| Esc | Back to the input line, the rooms found put away, once nothing above takes Esc | the map beside the text: its room search, the rooms found |
| The caret key: Tab, ⌃Tab or F6, the game's choice, else none | From the input line to the game's text, a line at a time, and back; before a binding on it, as on desktop | `BoundKeys` |
| ↑, ↓ | The caret a line up or down | console, with the caret |
| Esc | End the selection of lines, else back to the input line, as Android's Back | console, with the caret |
| Return, the keypad's Enter | The menu of the caret's line, as Android's Enter; Esc closes it, the caret staying | console, with the caret |
| Page Up, Page Down | The caret a screen less a line up or down | console, with the caret |
| ⌃Home, ⌃End, ⌘↑, ⌘↓ | The caret to the first or the last line | console, with the caret |
| A key that types | Back to the input line, typed there; a binding on it runs instead, then back | console, with the caret |

## Elsewhere

| Keys | What they do | Where |
|---|---|---|
| ⇧⌘H | Help and about | start screen and game screen, by the app's Help menu (`GameCommands`) |
| ⌘N | Add a game | start screen |
| ⌘I | Import a profile | start screen |
| ↑, ↓ | The row above or below, and from the search field to the games found; Return opens the game, or does what the row says | start screen |
| Delete | Close the open game focused, asking first as its Close does: ↓ goes to the answer, and Return gives it | start screen, the open games |
| ↑, ↓ | The game above or below, then Open another game; Return shows the game, and Delete closes it as on the start screen | the open games' list (⌥⌘C) |
| Esc | Close the list; the field typed in before it has the keyboard again | the open games' list (⌥⌘C) |
| Esc | Back to My games, with the focus on a game | start screen, "Find a game" |
| ⌘, | Settings | start screen |
| ⌘F | Search the settings | settings |
| ⌘F | Search the scripts | scripts |
| ↑, ↓ | The row above or below, and → to the button that removes a font or walks to a room; Return does what a tap on it does | the scripts' items and folders in the Workbench, One page and beside the library, the fonts, the command history, Select text, the rooms found on the map |
| ↑, ↓ | The row above or below, without opening it; Return opens its page | the script library, One page, Recipes, the error console, packages, Help and about |
| ⌘[ | Back from the page: iPadOS's own, and the app's where the script library is beside its pages | the same |
| The arrows | From one to the next; Return picks it, or changes the word. On a quick pick picked already it is OK. Tab comes to a room's colours from the fields over them | the colour dialog's quick picks, a room's colours, a trigger's words from a line |
| Tab, ⇧Tab | From the square of colours, whose arrows change the colour, on to the hue, and back to the quick picks; ⇧Tab from the hue back to the square | the colour dialog |
| ⌘N, ⇧⌘N | A new item, and a new folder (a new menu for buttons), where one kind is shown | scripts |
| ⌘S | Apply, and on One page fold the item, which applies it | a script's editor |
| ⌘F | Find and replace in the Lua: the system's own, while the field or its find bar has the cursor | a script's editor |
| ⌘F, ⇧⌘R | Search and refresh the variables | variables |
| ⌘S | Save | profile editor |
| ⌘−, ⌘= | Zoom the map out and in | map (map lane) |
| ⌘F | Find a room, with the map in front of the text | map (map lane) |
| ⌥⌘F | Find a room, with the map beside the text, whose search has ⌘F there, unless the profile binds ⌥⌘F | map (map lane) |
| Return, ↓ | From the search for a room to the first found | map (map lane) |
| ⌘L | Follow the player again, once the map was moved away | map (map lane) |
| Return, ←, Esc | The next step, the one before, and out of the tour | the game screen's tour |
| ↑, ↓ | A step's words up or down, where large text makes them taller than the card | the game screen's tour |
| Return, Esc | A sheet's default and cancel buttons, where it has them, and Esc a map file's Cancel | sheets, a map file's progress |
