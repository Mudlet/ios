# Trying the app on your iPhone

The app is tested by machines on every change, but only on the simulator. This page is for the first person to hold it:
how to put a test build on an iPhone without the App Store, and a ten-minute walk through what a new player does, with
what is known not to work yet. You need an iPhone or iPad on iOS 18 or later, a Mac or a Windows PC for the install, and
a free Apple ID.

## Get the build

Every push to `main` builds an unsigned `.ipa` for devices, about ten minutes into the App workflow's run:

1. Sign in to GitHub, open [the App workflow's runs on main](https://github.com/Mudlet/ios/actions/workflows/app.yml?query=branch%3Amain),
   and open the newest run whose "Build" step has passed (a red run can still have it: the UI tests come after it).
2. Under Artifacts, download `mudlet-ipa`. It is a `.zip`: unzip it to get `Mudlet-unsigned.ipa`.

The `.ipa` is unsigned: the tool below signs it with your Apple ID as it installs it, as Apple lets anyone do with
their own apps.

## Install it

Either tool works; both need the computer only for the install, and again each week (below).

**With Sideloadly** (Mac or Windows, the quickest):

1. Install [Sideloadly](https://sideloadly.io) and, on Windows, iTunes and iCloud from Apple's website (not the
   Microsoft Store).
2. Connect the iPhone by cable, unlock it and tap Trust This Computer.
3. Drag `Mudlet-unsigned.ipa` onto Sideloadly, type your Apple ID, and Start. It asks for the Apple ID's password,
   and a two-factor code.

**With AltStore** (Mac or Windows, which can re-sign by itself over Wi-Fi):

1. Install AltServer from [altstore.io](https://altstore.io) on the computer, and from its menu install AltStore on
   the iPhone, with your Apple ID.
2. Copy `Mudlet-unsigned.ipa` to the iPhone (AirDrop, or the Files app), open AltStore, My Apps, the + at the top, and
   pick the file.

**Then, on the iPhone, once:**

1. Settings > Privacy & Security > Developer Mode: on, and restart when it asks. It shows only after a first install
   was tried; until it is on, the app does not open.
2. Settings > General > VPN & Device Management: tap your Apple ID under Developer App, and Trust.

**Every seven days:** an app signed with a free Apple ID stops opening after seven days. Sideloadly: connect and Start
again with the same `.ipa`, or a newer one. AltStore: open it, My Apps, Refresh All, with AltServer running on the
computer on the same Wi-Fi; it also refreshes by itself in the background then. Re-signing keeps the app's games and
settings. A free Apple ID also allows only three sideloaded apps at once, AltStore counting as one. A paid developer
account signs for a year.

## Ten minutes as a new player

Take it as someone who has never played a MUD would. For each step write "ok", or its number and what happened in your
own words ("4.2: the keyboard covered the text"). A screenshot (side button and volume up) helps whenever something
looks wrong. When something goes wrong, Help and about (the "?" on Profiles), Report a problem, collects the app's log
with passwords and addresses taken out: Copy, and paste it under the step's number.

**1. The first start**

1. Open Mudlet. It explains why it would like to send notifications: Continue, and Allow when iOS asks.
2. Profiles lists the games you can play right away, Aardwolf among them.

**2. A game from the list**

1. Tap the ⓘ beside Aardwolf (About Aardwolf), then Connect.
2. The tour shows the game screen in six steps: read each, Next, then Finish.
3. Aardwolf's welcome picture arrives within a few seconds. It is drawn for a screen 80 letters wide, so on a phone
   it wraps; Settings > Appearance > Text size smaller, or turning the phone sideways, shows it whole.

**3. A character of your own**

1. Type a name for a new character and send it, then Y to create it.
2. Aardwolf asks for a password: the input line turns into a Password field that hides what you type. Type it twice.
3. Answer its questions (N to the visually impaired features, unless you want them; then a class, a subclass, a race)
   until you are in the world, with a prompt showing your hit points.
4. Type `look`. Then look for the movement pad, and tap a direction to see the room change (on an iPhone it may not
   show: below).
5. Send `help` a few times, then scroll up through the text with your finger. The newest text keeps arriving below;
   the ↓ button at the bottom takes you back to it.

**4. Coming back**

1. Type `quit`. Mudlet says the connection was lost: tap Reconnect, and log in with your name and password again.
   (A game whose profile has Reconnect automatically on reconnects by itself instead.)
2. Go back to Profiles (the < at the top left), swipe left on Aardwolf, Edit. Under Log in automatically, type your
   character's name and password, and Save. iOS may offer to keep the password in its Passwords app: Not Now or
   Save, either is fine.
3. Tap Aardwolf, then Game > Disconnect and Game > Reconnect: it logs you in by itself.
4. Close Mudlet from the app switcher, open it again, tap Aardwolf: still logged in by itself, the password kept.

**5. A second game**

1. On Profiles, Add a game: Name `Discworld`, Address `discworld.starturtle.net`, Port `4242`, Save, and connect.
2. The game screen's "⋯" (Game) > Games… shows both open games: switch back to Aardwolf, then to Discworld.
3. Game > Disconnect, then Game > Reconnect.

**6. What a player tries next**

1. Game > Settings: make the text larger and smaller, change the movement pad's design.
2. The map button at the top: walk a few rooms, and look for where you are.
3. The wand at the top (Scripts of Aardwolf): add an alias, say `hi` for `say Hello!`, and use it.
4. Game > Packages of Aardwolf: install one from the list.
5. Leave Mudlet for the Home Screen while connected, and come back after a minute: still connected? Ask someone to
   send you a tell in the game while you are away, and see whether a notification arrives.

## Known not to work yet

Found by the machines' walkthrough on Aardwolf; each is with the developers.

- **Connect can take a while, with nothing on the screen meanwhile.** The first time, the game screen took from ten
  seconds to well over a minute to open after Connect, and the app does not answer until it does. Wait for it rather
  than tapping again.
- **The text leaves the newest lines by itself.** After you send a command, the game's answer often arrives below
  where the screen stays, with a "↓ new lines" button over it. Tap the button to see the answer.
- **The keyboard goes away when a game asks for a password.** Tap the Password field to bring it back.
- **The keyboard cannot be put away on the game screen, so the movement pad never shows on an iPhone.** The pad
  shows only while the keyboard is down, and nothing on the game screen lowers it yet.
- **Text drawn for 80 letters wraps on a phone,** as it does on Android: make the text smaller (Settings > Appearance >
  Text size), or turn the phone sideways.

## How the machines walk through it

`App/UITests/FirstUseUITests.swift` does sections 1 to 5 on the simulator against the real Aardwolf and Discworld, making
a new Aardwolf character each run, with a screenshot and the game's text at each step. It runs only when asked for by
name ("Test" in `CONTRIBUTING.md`):

```sh
gh api -X POST repos/Mudlet/ios/actions/workflows/app.yml/dispatches -f ref=<branch> \
  -f "inputs[only-testing]=MudletUITests/FirstUseUITests"
```

Its screenshots are the run's `app-screenshots` artifact, numbered in the walkthrough's order (`first-use-01-...`),
each with the game's text beside it as a `.txt`.
