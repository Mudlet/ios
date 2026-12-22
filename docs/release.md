# Releasing to TestFlight and the App Store

What the code already has for a release, and what only a person can do. Nothing under "Open" is decided: each needs
the maintainers, and some the project's lawyers or Apple. Android's [`release.md`](https://github.com/Mudlet/android/blob/main/docs/release.md)
is how the same was settled for Google Play.

## In the code

- **Bundle id** `org.mudlet.mudlet` (`project.yml`), Android's application id: a stored name (`docs/ai-instructions.md`).
- **Version**: `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`, 0.1 and 1. App Store Connect needs a
  build number higher than the last one uploaded for each upload; nothing raises it yet.
- **Category**: `LSApplicationCategoryType` is role-playing games. The App Store's own category is chosen in App Store
  Connect, and need not match.
- **Privacy manifest**: `App/Resources/PrivacyInfo.xcprivacy`. No tracking, no tracking domains, no data collected. It
  lists the APIs with required reasons that the app uses, or that the engine linked into it uses:
  - `UserDefaults` for the app's own settings (CA92.1).
  - File timestamps inside the app's container (C617.1): Mudlet picks a profile's newest save and map by time, and an
    export or a copy keeps each file's time.
  - The system boot time for elapsed time, which Qt's timers read (35F9.1).

  ZIPFoundation ships its own manifest in its package. When the live engine links Qt and libmudlet statically, check
  Qt's own manifests (`lib/*.xcprivacy` in Qt for iOS) and Mudlet's code against this list. A static library's reasons
  are the app's to declare, and Xcode's privacy report (Product, Archive, Generate Privacy Report) shows what an archive
  declares.
- **Usage descriptions**: `NSLocalNetworkUsageDescription`, for a game at an address on the player's own network,
  which iOS asks about before the first connection there; and `NSCameraUsageDescription`, for scanning the QR code that
  pairs with Mudlet on a PC, which iOS asks about at the first scan (a release opens no such screen yet). Their English
  is in `project.yml`, and their translations are in `App/Resources/InfoPlist.xcstrings`. The app asks for nothing else:
  - Notifications need the system's question, not a description.
  - Files come through the system's picker, which needs no permission.
  - Scripts' speech uses VoiceOver or the system's voices.
- **Export compliance**: `ITSAppUsesNonExemptEncryption` is `NO`. The app's encryption is the system's own TLS (Qt's
  Secure Transport backend) and the keeping of the player's own passwords. Both are exempt as
  Apple's export compliance questions describe them. A person confirms this in App Store Connect ("Open" below).
  This holds of a release alone. A debug build, and the one to try it with (`remote-play.md`), also link OpenSSL, for playing through Mudlet on a PC
  (`docs/architecture.md`): encryption of the app's own, which these answers do not cover. `App/Scripts/build-ipa.sh`
  fails if a release holds it.

## Open

- **The developer account.** Which Apple Developer Program membership publishes the app: one in the Mudlet project's
  name, an organization's (which needs a D-U-N-S number), or a maintainer's own. The app's seller name on the App Store
  is that account's.
- **Signing.** Once the account exists:
  - `DEVELOPMENT_TEAM` in `project.yml`, which is empty now.
  - A distribution certificate, and a provisioning profile for `org.mudlet.mudlet`. Xcode's automatic signing, or
    profiles kept as CI secrets.
  - An App Store Connect API key for CI to upload builds.

  None of these is ever committed (`docs/ai-instructions.md`).
- **App Store Connect.**
  - The app's record.
  - Its name, subtitle, description, keywords and screenshots. The UI tests' screenshots are a start (`ci-test.sh`).
  - A support URL, and a privacy policy URL. Android's
    [`privacy-policy.md`](https://github.com/Mudlet/android/blob/main/docs/privacy-policy.md) says the same things and
    could be adapted.
  - The App Privacy answers ("Data Not Collected", as the manifest says).
  - The age rating. Games are other people's servers, where players chat with strangers, and scripts can open web
    pages.
  - The answers to the export compliance questions.
- **Playing through Mudlet on a PC in a release.** Before the `#if REMOTE_PLAY` goes from `Packages/MudletRtc` and the app, a
  person settles whether OpenSSL's DTLS is exempt, and what Apple asks for if it is not: the answer is
  `ITSAppUsesNonExemptEncryption`'s. The App Privacy answers and the privacy policy are read again too: the
  introducing server sees the device's internet address and the ones in its offer, a public STUN server of Google's its
  address, and the camera's picture leaves the device to neither.
- **TestFlight.** Whether to have an internal group only, or external testers too, who need a beta review. Also who
  uploads, and from where: CI on a tag, as Android does, or Xcode by hand.
- **The licence.**
  - The app is GPL-3.0 (`LICENSE`), and Mudlet, whose engine it links, is GPL-2.0-or-later. Whether the App Store's
    terms of use are compatible with the GPL has been disputed. Apple has removed GPL apps before, when a copyright
    holder objected, and other projects ship with every contributor's consent. The Mudlet project, which holds the
    copyright with Mudlet's contributors, decides whether, and on what terms, a store build is made.
  - Qt for iOS is linked statically. Under the LGPL-3.0, a static link means giving players what they need to relink
    the app with another Qt, as
    [`CONTRIBUTING.md`, "Relinking with your own Qt"](../CONTRIBUTING.md#relinking-with-your-own-qt) says how to do.
    Under the GPL-3.0, the whole app is under the GPL anyway. Otherwise a commercial Qt licence is needed. Which of
    these applies is the same decision.
  - The app icon's licence is open too ([`app-icon.md`](app-icon.md)).
- **The engine.** The app runs the live engine (`LiveEngineControl`), built from CI's `mudlet-engine-xcframework`,
  which follows Mudlet's `development`: a store build needs a fixed Mudlet commit to build it from, as Android's
  release does.
