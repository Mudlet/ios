# The games the start screen offers

Behind "Find a game", the start screen offers the games of Mudlet's connection dialog, by name as the player's language
sorts them, each with its logo, name and the first paragraph of its description, or its address where it has none, in
the game's own English, untranslated as on the desktop. A tap saves a profile of the game's name, address and TLS choice
and connects it, as on Android; its info button shows the whole description, the address and the game's links, with
Connect, which does the same as the tap. The name is the desktop's own, so Mudlet treats the profile as that game, as it
does one made from its connection dialog. A game the player has a profile for, of its name or at its address (any of its
hosts, and its port), is left out (`ListedGames.offered`). The search over them finds a game by its name first, then by
its description (`ListedGames.search`), those hidden too.

A swipe on a game, or VoiceOver's Hide action, hides it: `HiddenGames` keeps its name in `UserDefaults` as
`hiddenGames`, Android's name. "Show N hidden games" ends the list and lists them below it, each with Show, on its row, its swipe and its menu. A hidden
game the player now has a profile for is forgotten (`ListedGames.hiddenWithProfile`), so it is offered again once that
profile is deleted. After a hide, "<game> hidden" and Undo show below the list until the list is next used (connecting,
editing or hiding a game, or showing an open one) or the game is shown again. Android's snackbar goes after a while;
this one has no time limit, which would cut a VoiceOver or Switch Control player short. It has no ⌘Z: on an iPad the
list stays beside the game, whose input line's undo that would take.

Deleting the profile of a listed game's name, from the start screen or the editor, says atop it, and to VoiceOver,
"Removed everything saved for <game>. The game itself is still under “Find a game”, ready to play again." as Android does
(`AppEngine.deleted`, `ListedGames.stays`), until the list is next used. One that holds only its connection details,
with no password stored, goes without a question, as the desktop's Remove (`AppEngine.deleteIfUnused`). The game is never hidden then: a hidden game
with a profile was forgotten as hidden.

## Where the list comes from

`App/Resources/Games` (`games.json` and `icons/`, bundled as the folder `Games`) is Mudlet/android's
`app/src/main/assets/games`, copied unchanged by `App/Scripts/copy-android-games.sh <android checkout>`. Android's
`scripts/sync-mudlet-games.py` writes it from Mudlet's `src/TGameDetails.h` and the logos in Mudlet's `src/icons`, at
the Mudlet commit `games.json` names (`mudletCommit`), and leaves out the Mudlet Tutorial. Copy again to take a newer
list, once Android has synced it.

- Copied from Mudlet/android `9e9427083c4275c09bf21d6bd4f917dd1eed7e37`, Mudlet
  `6d49337bb0a76b6488bb11a810b21cbde1d33f92`.
- The descriptions, links and logos are the games', as Mudlet (GPL-2.0-or-later) distributes them in its connection
  dialog; each logo's source file in Mudlet is its `iconSource` in `games.json`.
