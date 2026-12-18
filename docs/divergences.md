# Where the app differs from Mudlet desktop

Mudlet desktop is the reference for anything a script or a game can see. A gap is closed upstream, carried here as a
patch until Mudlet/Mudlet has it, or in the app's renderer, and never with an iOS-only Lua function or event. What is
left here differs on purpose. Each entry says what differs, why matching the desktop would be worse, and where the
behaviour is described. A pull request that adds a difference adds its entry; one that takes a difference away removes
it.

## A new game's input line is emptied after a send

A game added in the app starts with "Clear the input line after sending" on (`AppSetting.clearInputAfterSend`,
`ProfileSettings.loaded`), as on Android. The desktop starts a profile with "Auto clear the input line after you sent
text" off: the command stays, selected, for Enter to send again or the next key to replace. With a keyboard that is
one key to repeat a command. On a phone the keyboard's suggestions work on what is typed after the cursor, a tap on
the line to fix a word drops the selection and leaves the old command to delete, and the history already repeats a
command. The setting is the profile's own (`autoClearInputLine`), so a player who wants the desktop's way turns it off
for a game, or for new games, and a profile copied from the desktop keeps what it had.

## A new game keeps 10,000 lines

A game added in the app starts with a scrollback length (`consoleBufferSize`, desktop Mudlet's "Main display size")
of 10,000 lines (`AppSetting.consoleBufferSize`), as on Android, where the desktop starts a profile with 100,000. The
engine keeps each line with a colour and a format for every character, so 100,000 lines of a busy game take hundreds
of megabytes, for each of the games open at once, in an app iOS ends first when memory runs short. The setting is the
profile's own, so a player who wants more sets it for a game, or for new games, and a profile copied from the desktop
keeps what it had.
