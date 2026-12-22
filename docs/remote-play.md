# Trying "Mudlet on your PC"

How to try playing through Mudlet on a PC with a real iPhone or iPad and a real PC, which no test does. No release has
it yet ([`release.md`](release.md), "Open"); how it works is in [`architecture.md`](architecture.md), "Playing through
Mudlet on a PC". It takes about half an hour the first time.

These steps have not been followed from end to end yet: correct them where they turn out wrong.

## 1. The app

Actions, App, "Run workflow", with "Only build the .ipa to try playing through Mudlet on a PC with" ticked, or

```sh
gh workflow run app.yml -f remote-play-ipa=true
```

Run it on `main`, or on a branch with no pull request: it skips the tests, and a pull request would show those skipped
checks as passed.

The run keeps `Mudlet-remote-play-unsigned.ipa` as its artifact `mudlet-remote-play-ipa`. On a Mac,
`App/Scripts/build-ipa.sh --remote-play` builds the same. It is the ordinary release build with this one screen added.

Export the profiles you would miss, then install it as the ordinary one (`CONTRIBUTING.md`, "Sideload"): with the same
tool and the same Apple ID, and without deleting the app that is there, so that iOS takes it for an update and keeps the
profiles. The ordinary .ipa installed the same way takes its place again. Do not pass this one on: it holds OpenSSL,
whose export is not settled.

## 2. The introducing server

It puts the phone and the PC in touch, and never sees the game. There is no public one, so run your own, from
[Mudlet/remote-play-introducer](https://github.com/Mudlet/remote-play-introducer) with Node 22 and a Cloudflare account,
whose free plan is enough:

```sh
git clone https://github.com/Mudlet/remote-play-introducer && cd remote-play-introducer
npm ci
npx wrangler login
npm run deploy          # prints https://remote-play-introducer.<account>.workers.dev
```

`npm run dev`, which serves `http://localhost:8787` on the PC alone, is not enough for a phone. The address in the
pairing link has to be `https://`, with a certificate iOS trusts: desktop Mudlet and this app each refuse `http://` but
for the device they run on, and iOS (App Transport Security) blocks it too. A tunnel that gives a local server a public
`https://` address would do instead of deploying, if it carries WebSockets; that is not tried.

## 3. Mudlet on the PC

It needs a build of [Mudlet/Mudlet#13425](https://github.com/Mudlet/Mudlet/pull/13425), whose comments link one each for
Windows, macOS and Linux. It is a test build: copy your Mudlet profiles somewhere safe first.

Open a profile and connect it. In Options, "Play from your phone…", enter the server's `https://` address and tick "Let a
paired phone play through this Mudlet". It shows a QR code and says "Ready: a paired phone can connect now."

## 4. Pairing

In the app, the list of profiles has "Mudlet on your PC" at its end. Tap "Scan the QR code", allow the camera, and point
it at the code. Use that and not the Camera app, which opens the server's web page instead. "Copy pairing link" on the PC
and the app's field do the same.

iOS asks whether Mudlet may find devices on the local network: allow it, or a phone on the PC's own Wi-Fi may not reach
it. The PC's firewall may ask about Mudlet too.

The code and the link hold the secret that lets a phone play as you. Keep them out of screenshots and reports; "Forget
paired phones" on the PC makes a new one.

## 5. What to look at

- The game's text comes, in its colours, and what you type arrives. Triggers and aliases run on the PC.
- A password prompt hides what is typed.
- The home screen for a minute, then back: the lines missed come, once each, in order.
- From Wi-Fi to mobile data in the middle of a game, and back: how long until it is connected again.
- Mobile data alone, with the PC at home. Some networks leave no direct way between the two, and there is no relay: the
  app is then to say that no way was found, not to try for ever in silence.
- Mudlet closed on the PC, and started again: the app says what happened, and connects by itself.
- Another profile brought to the front on the PC: the app follows it.
- The PC locked or asleep.
- VoiceOver, if you use it, and large text.

Say in a report which network each was on, what the app's status line said, and what the PC's window said: "A phone is
connected" is followed by how.
