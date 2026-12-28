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
for a game, or for new games, and a profile copied from the desktop keeps what it had; the line then stays, selected
(`InputLine`).

## A new game keeps 10,000 lines

A game added in the app starts with a scrollback length (`consoleBufferSize`, desktop Mudlet's "Main display size")
of 10,000 lines (`AppSetting.consoleBufferSize`), as on Android, where the desktop starts a profile with 100,000. The
engine keeps each line with a colour and a format for every character, so 100,000 lines of a busy game take hundreds
of megabytes, for each of the games open at once, in an app iOS ends first when memory runs short. The setting is the
profile's own, so a player who wants more sets it for a game, or for new games, and a profile copied from the desktop
keeps what it had.

## Increase Contrast raises the game's faint colours

With iOS's Increase Contrast on (Settings, Accessibility, Display & Text Size), main console text whose colour reads at
less than WCAG's 4.5:1 against what is under it is drawn lighter or darker, as little as reaches 4.5:1, keeping its hue
as far as it can (`ConsoleContrast`); with it off the game's colours are drawn as they are. Desktop Mudlet always draws
them as the game sent them, and many games send dark blue on black. The player has asked the system for text they can
read, and a colour the game picked is no use to them unread; scripts still see and set the colours as on the desktop,
as only the drawing changes.

## The search marks every match, but none in what the game conceals

While the main console's search is open, each match in the text is marked, black on yellow, as on Android; the desktop
marks those of each line a search has stopped at. A phone shows few lines, so the player sees at a glance which of
them match, and the marks need no step to appear. A match with any concealed text in it, or any of a link the game
conceals, is left unmarked (`ScrollbackSearch.matchedRanges`), where the desktop's marks take no notice of either: the
app draws such text as nothing until the game or the player reveals it, and a mark would show it, letter by letter as
the player types.

## A line's links share its menu and its tool tip

On the desktop a right click on a link opens that link's menu, and the pointer over a link shows that link's tool tip
(`TTextEdit`). In the app a long press, or a right click, anywhere on a line of the main console opens the menus of
all the line's links that have one, each under its title, then the line's own Copy line, Share and Search, which on
the desktop a right click away from a link opens, and the pointer over the line shows all their tool tips, one a line
(`ConsoleLineView`). A SwiftUI `Text` does not say which character a point is on, so the app cannot tell which
link is under the finger or the pointer without laying the line out again itself, which would no longer be the text
VoiceOver, Dynamic Type and selection work on. A line rarely holds more than a few links, and each menu says whose it
is; a tap still follows the link under it, and VoiceOver offers each link and each item of its menu on its own.

## Labels

- A border whose colour the sheet does not name (`border: 2px solid`, or `border-width` and `border-style` alone) is
  drawn in the text's colour, the sheet's `color` or else the app's; Qt draws it black whatever the `color`. One it
  names but Qt reads no colour off (`border: 2px solid none`) is drawn as Qt draws it, in the sheet's `color`, or clear
  where it has none (`LabelStyle.borderColor`). A black frame in dark mode would not show, and the text's colour is
  what a frame with no colour has in CSS and in the browsers that scripts' authors test their sheets in. As on Android
  (its `docs/divergences.md`, "Labels and TalkBack").
- A border whose top edge is left native (`border: 2px solid red; border-top-style: native`) is not drawn on a label,
  a text box or a bar, and leaves its content no room, as on the desktop; where the sheet also has a background, Qt
  draws the other edges, in their style (`LabelStyle.drawnBorderWidth`). The app draws one border for all four edges,
  and a native top edge is what Qt draws no border of where the sheet draws nothing else. As on Android.
- A label's border is drawn as one solid line of one width and colour on all four sides, whatever its `border-style`
  (`LabelStyle`). Where a sheet gives each side its own, the top's is taken, the first value as Qt reads it:
  `border-style: solid dashed` draws all four sides solid, and `border-style: none solid` draws none, where the desktop
  draws the left and right sides only and moves the text in by their width. Drawing each side apart, in Qt's dashes,
  dots, grooves and ridges, would take a border of four parts for sheets that almost always give one style to all
  four. As on Android (its `docs/divergences.md`, "A label's border").
- A mouse is over a clickable label, and clicks it, up to 22 points from its middle where the label is smaller than that
  and nothing else that takes touches is there, as a finger's tap is (`LabelTouchArea`); on the desktop a label is
  under the mouse where it draws alone. SwiftUI has one area for a control's touches and its pointer, iPadOS's own
  small buttons take both about them, and one that lit up for the pointer only where a tap would work anyway is what a
  player expects of it there.

## A game stays connected only a short while once the app leaves the screen

Desktop Mudlet, and Android with its foreground service, keep every game connected and its scripts running while the
player is in another app. iOS has no such service: an app that leaves the screen gets a short while to finish, about
30 seconds (`UIApplication.beginBackgroundTask`), and is then suspended, and the only ways to run for longer (audio,
navigation, calls) are for what those are, which App Review holds an app to. While the app is suspended nothing of
the engine runs: no trigger or timer fires, and the game's text waits in the system's buffers until they fill or iOS
takes the socket back, and the game then ends the connection. So the app asks for that time while a game is
connected (`AwayFromScreen`), saves every profile as it leaves and as the time runs out, and tells the player once,
in a notification where they allow them, that their games may lose their connection. Scripts see the leaving as
desktop's window losing focus
(`sysApplicationFocusChangeEvent`), and a lost connection as any other: the profile's "Reconnect automatically"
reconnects it once the app runs again. When iOS has ended the suspended app, the next launch brings the profiles
back and reconnects them, as Android does after a kill (`docs/architecture.md`, "Restoring the session"). Matching the
desktop would take a background mode the app has no right to, and that App Review rejects.

## "Not now" on the game's offer of a secure port

The question asked when a game offers its secure port has the desktop's Yes and No ("Connect securely", "No, don't
ask again"), and a third answer, "Not now", that answers neither: the alert goes, the connection stays as it is, and
the game's next offer asks again (`GameView`), as Back does on Android. On the desktop Escape is No, which connects
again and turns "Offer a secure connection" off for good (`mudlet.cpp`, `signal_promptTlsAvailable`). An iOS alert's
cancel button is tapped far more readily than Escape is pressed on a question, and a stray tap should not cost a
reconnect and the game's future offers.

## Asked about a refused certificate

When a game's certificate is refused, the desktop prints the reasons in the console and shows the certificate on the
Security tab of the profile's preferences, where the player may tick "Accept self-signed certificates" or "Accept
expired certificates" and connect again. The app asks as the connection ends, in a sheet with the same facts
(`CertificateQuestion`), and its "Accept and connect" turns on those same settings for the game. A certificate with
any other error gets no such button, only where "Ignore all certificate errors" is: the desktop puts that box beside
the other two, but a phone's sheet is tapped through too readily for it. As on Android.

## A backup and a new phone take neither the logs nor the command suggestions

Desktop Mudlet has no backup of its own: a player moving computers copies its folder, logs and all. Android sends a
profile's logs and replays and its command suggestions, which hold the game's text and what the player typed, to a
new phone but not to its cloud backup, telling the two apart by the backup's transport. iOS cannot: an iCloud backup,
a computer's backup and a new phone take the same files, by one mark (`docs/architecture.md`, "Backup and moving to a
new phone"). So they go to none, keeping the game's text and the player's typing out of a backup, as on Android, at
the cost of leaving them behind on a new phone. A player who wants a log on the new phone shares it first
(`LogFiles`), and the suggestions learn again; the pinned commands go.

## A new phone keeps the games hidden and what else the player chose

Desktop Mudlet has no backup of its own. Android keeps some of the player's choices in the preferences it leaves out of
its backup and of a move to a new phone, with what is that device's alone: the listed games hidden, where the movement
pad stands and which games have no diagonals, the size a script's console was pinched to, that a profile's first map was
decided, and which callouts and tour were seen. iOS takes all of `UserDefaults`, and the app forgets on a new phone only
what is about the old one (`docs/architecture.md`, "Backup and moving to a new phone"). Forgetting these too would bring
back games the player hid, undo how they set the pad, and explain again what they know, for nothing: none is about the
old phone.

## A script's small mapper

A mapper window smaller than a box two fifths of the game area's width and height, each side between 120 and 320
points, is grown on the screen, its shape kept, until it fills that box one way or reaches another window, and its
zoom buttons, edit switch, the button that centres it on the player, its area and level and its map info go in a panel
beside it rather than over it (`docs/architecture.md`, "The map"), as on Android. The window's size scripts see stays
what the script set. A desktop's mapper is laid out for a screen many times a phone's: scaled to fit, a 200 pixel
mapper is a few points across, too small to read a room or touch one, and controls drawn over it hide most of it. The
panel shows only once a small button over the map's top corner is pressed, and Escape, VoiceOver's escape or a touch
elsewhere hides it again, as opening the console's search or bringing the app's map in front does, which then have
Escape; that touch goes no further, as one outside a menu does, so a drag that closes it scrolls
nothing. Desktop's mapper shows its panel until the player hides it with the thin button between the two; beside a map
that small on a phone, a panel left showing covers the game's text, so it shows only while the player wants it. What
the map says of itself stays over its bottom, panel or none, as on the app's map: why the engine refused a request,
the exit waiting for the room it leads to, with its Cancel, and the room tapped, scrolling where the largest text
makes them higher than the map. The map grown over the area stops
short of the other windows, but is drawn over any label or window a script stacked over the mapper's own rect, which
cannot be touched while the map is in its corner, as on Android.

## The tour asked for with no game open waits for one

"Take a UI tour" in the start screen's Help and about goes to the game in front, as on Android. With none open, Android
goes to its game screen with no game on it, and starts there. The app has no such screen: a notice says "The tour starts
when you open a game", which VoiceOver reads, and it does. An empty screen made for the tour alone would point at
controls that do nothing.

## A trackpad's two-finger scroll pans the map

On the desktop a wheel's or a trackpad's scroll over the map zooms it about the pointer (`TMapPainter::zoomAtPoint()`),
and on Android a mouse's or trackpad's scroll does the same (`ScriptMap.kt`, `mapWheel`). On an iPad a trackpad's
two-finger scroll pans the map instead, and a pinch on it zooms (`MapCanvas`, `MapScroll`), as every iPad scroll view
and Maps do. A trackpad sends many small scrolls, so one that zoomed would leave the trackpad no way to pan but a
click and drag, while its pinch already zooms. A mouse's wheel, whose notches iOS sends as a scroll of its own kind,
zooms about the pointer as on the desktop (`MapWheelScroll`, MudletCore's `MapWheel`). Which way follows the iPad's
Natural Scrolling, as on desktop Mudlet for macOS, so with that setting on, its default, a turn toward the player zooms
in, where Android's and desktop's on Windows and Linux zoom out: UIKit gives the scroll as the setting turned it, with
nothing to tell the wheel's own turn.

## A switch leaves the on-screen keyboard down

On the desktop the command line has the keyboard after a switch to another game, and on Android the input line takes it,
with the on-screen keyboard. Here it does only with a hardware keyboard attached (`GameView`,
`PadConditions.hardwareKeyboard`). The on-screen one would cover half of the text the player switched to read, and the
movement pad, which shows only while it is down. One that was up goes down with the game switched from. A tap on the
line brings it. A game opened from the list is the same.

## A test build does not look for a newer one itself, yet

Desktop Mudlet's public test builds, and Android's from GitHub, ask the project once a day whether a newer test
build is out, offer to download it, and say in Help and about whether this one is the newest. How the iOS app and its
test builds ship is not decided yet: TestFlight, an EU alternative marketplace, or another way, given the GPL. Until
it is, "Help and about" says where this copy's updates come from by what StoreKit knows of it (`UpdatesSection`):
TestFlight, which tells the tester of a newer build and installs it, with a button that opens it; the App Store; or
neither, as for a copy built from source, with the releases page on GitHub. The app asks no server of its own and has
no setting for it: on TestFlight an ask of its own would only repeat TestFlight's notice. `PtbUpdateCheck`, ported
from Android, is kept for a test build shipped another way, which would then look for a newer one as Android's does.

reconnects it once the app runs again. Matching the desktop would take a background mode the app has no right to, and
that App Review rejects.

## A script's file dialog and web pages

A script's `invokeFileDialog()` gets the path of a copy, in the folder its dialog would have opened at, of the file the
player chose in the system's picker, and asking for a folder gets an empty string at once, as on Android. The desktop
gives the chosen file's own path, or a folder's. iOS gives an app no lasting path to another app's file or to a folder
outside its own container, so a path the script kept would not open later, and the app could not read the folder.

`openUrl()` and `openWebPage()` open only web and mail links, only while a game's screen shows and the app is in front,
and one page each time the player comes back to the app, as on Android; the rest get false, as a page the desktop
could not open. The desktop opens every one, in a window beside the game; here each takes the player out of the app, so
a script in a loop would keep sending them away. A page that is opened gets true once it is handed to iOS, before iOS
says whether an app took it, as the script waits for its answer and iOS gives it only later: a mail link with no mail
app gets true. `docs/architecture.md`, "A script's requests".

## The app's language is chosen in iOS's Settings

Android's Appearance page lists the languages the app is translated into, and a tap shows the app in the one picked at
once. On iOS the "Language" row shows the language the app is in and the languages it has, and sends the player to the
Settings app (Mudlet, then Language) to change it (`AppLanguageRow`). iOS keeps each app's language itself, as Android
13 and later do, but gives an app no way to set it: an app that writes its own language over the system's (the
undocumented `AppleLanguages` default) shows it only after it is quit and opened again, which drops every game's
connection, and fights the system's setting, which would then show a choice that is not in effect. Desktop Mudlet
chooses its language in its preferences, as Android does. The list the row shows is the bundle's localizations, the same
that the Settings app offers, so the two never disagree.

## A telnet link's host with a joiner Qt takes but RFC 5892 does not

A link's host is read as desktop's `QUrl::toAce` reads it, but for one case of a zero width non-joiner (U+200C): RFC
5892's CONTEXTJ rule wants a letter that joins to its right after it, with only transparent marks between, and Qt's
checkContextJRules (qurlidna.cpp) also takes, as the character after a ZWNJ, a letter that joins neither way (a hamza
after an Arabic beh and a ZWNJ), a join-causing tatweel, or a joiner after a virama. The app refuses such a host, as the
RFC and Python's `idna` package (IDNA2008) do. A joiner is invisible, so a host Qt takes and the rule does not reads
like another name, which is what the rule is there to stop; a registry following IDNA2008 gives out no such name, so a
game is unlikely to be at one
(`docs/architecture.md`, "Telnet links").

## The main console's font

The player picks the font of the game's text in the app's settings (Appearance, Font), for every game, as the text size
is. The desktop keeps a display font in each profile, and "Preferences > Main display" and a script's
`setFont("main", ...)` change it there. The app leaves that one alone, as Android's does: `setFont()` on the main console
still changes it in the engine and is saved with the profile, `getFont("main")` gives it, and the app does not draw in
it. A profile goes back to a desktop with the font it came with, and a font a script chose for a desktop's screen does
not change what the player picked for a small one. So `getFont("main")` can name another font than the one on the screen.

The device's own monospace is the choice until the player makes another, where the desktop starts in Bitstream Vera Sans
Mono: the two are nearly the same width, and the device's has the letters of more languages.

A font that is not monospaced can be picked, as on the desktop with "monospaced fonts only" off, and says under it that
maps and tables will not line up. The desktop still draws it in cells of its average width. The app lays each line out in
the font's own widths, as the text VoiceOver, Dynamic Type and selection work on, so nothing lines up in it, and tells the
game as many columns as printable ASCII characters of their average width fit; a line wider than the console wraps.

The input line and the search bar keep the app's own font, where the desktop's take the console's: nothing in them
stands in columns, and Dynamic Type sizes them for a finger.

## A script's window's font

A mini console, user window or MXP frame is drawn in the device's monospace, whatever font a script's `setFont()` gave
it, but for the two of Mudlet's fonts the app carries for the main console (`ConsoleFonts.forWindow`): Ubuntu Mono, and
Bitstream Vera Sans Mono once the player has picked that for the game's text. Vera is also what the engine reports for
every console no script gave a font, so until then the device's monospace stands in for it, as it does on the main
console: drawn by name, it would change the windows of every player who picked nothing. The desktop draws any family by
its name. Drawing the others would mean carrying the rest of Mudlet's fonts in the app a second time, and a script made
for a desktop names fonts iOS lacks. As on Android, which draws the others in the nearest of its four kinds of font.
