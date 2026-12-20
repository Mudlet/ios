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

PLACEHOLDER: the checklist, from what the walkthrough found.

## Known not to work yet

PLACEHOLDER

## How the machines walk through it

`App/UITests/FirstUseUITests.swift` does steps 1 to 4 on the simulator against the real Aardwolf and Discworld, making
a new Aardwolf character each run, with a screenshot and the game's text at each step. It runs only when asked for by
name ("Test" in `CONTRIBUTING.md`):

```sh
gh api -X POST repos/Mudlet/ios/actions/workflows/app.yml/dispatches -f ref=<branch> \
  -f "inputs[only-testing]=MudletUITests/FirstUseUITests"
```

Its screenshots are the run's `app-screenshots` artifact, numbered in the walkthrough's order (`first-use-01-...`),
each with the game's text beside it as a `.txt`.
