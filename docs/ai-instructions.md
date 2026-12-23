# Mudlet for iOS

Mudlet native on iOS. The app is SwiftUI, in `App/`, and its Xcode project is generated from `project.yml` by
XcodeGen; this file, `CONTRIBUTING.md` and the skills set the ground rules, and each section below grows with the code
it describes. `CLAUDE.md`, `AGENTS.md` and `.github/copilot-instructions.md` link to this file; its paths are from the
repository's top.

Mudlet/android is the sister app and was here first: where this file is silent, its `docs/ai-instructions.md` and
`CONTRIBUTING.md` show how the same question was settled there. Follow it where iOS allows, and say why where it does
not.

## Commands

From the repository's top; `CONTRIBUTING.md` says what to install first. CI runs each: the app's in
`.github/workflows/app.yml`, MudletCore's in `.github/workflows/core.yml`, MudletRtc's in `.github/workflows/rtc.yml`.

- `cd Packages/MudletCore && swift build --jobs 2 --build-tests && swift test --skip-build`: builds and tests
  MudletCore on Linux or macOS. Needs Swift 6.0 or later (on Linux, a toolchain from swift.org), and github.com the
  first time, to fetch ZIPFoundation at the version `Package.resolved` pins. CI runs it on Linux
  (`.github/workflows/core.yml`).
- `export TEST_RUNNER_MUDLET_FAKE_GAME_PORT=$(scripts/start-fake-game.sh /tmp/fake-game.log)`, then
  `cd Packages/MudletCore && xcodebuild test -scheme MudletCore-Package -destination 'id=<an iPhone simulator's UDID>'
  -jobs 2`: the same tests on the iOS Simulator, as they ship, against the fake game the first starts on the Mac (the
  Simulator cannot start it; `kill $(cat /tmp/fake-game.log.pid)` ends it). Needs Xcode on macOS; CI runs it in
  `app.yml`'s test job, on the iPhone the app's tests use, so one macOS runner serves both.
- `Packages/MudletRtc/Scripts/build.sh`, then `cd Packages/MudletRtc && swift build --jobs 2 --build-tests && swift
  test --skip-build`: builds libdatachannel, and builds and tests MudletRtc on Linux, which needs cmake, ninja and
  OpenSSL 3's headers (`libssl-dev`). On a Mac the script builds it for iOS, and the tests run with `xcodebuild test
  -scheme MudletRtc -destination 'id=<an iPhone simulator's UDID>' -jobs 2`. With
  `MUDLET_INTRODUCER=$(Packages/MudletRtc/Scripts/start-introducer.sh /tmp/introducer.log)` exported, which needs Node 22,
  Linux's run goes through the introducing server too. CI runs all of it, and
  `Packages/MudletRtc/Scripts/check-fake-pc.sh`, in `.github/workflows/rtc.yml`.
- `python3 scripts/check-fake-game.py`: that `Engine/tests/fake_telnet.py` is Android's at the commit `docs/parity.md`
  pins, fetched from raw.githubusercontent.com; CI runs it first in `core.yml`'s Linux job.
- Engine scripts' lint, on Linux or a Mac (`pip install shellcheck-py pyflakes`):
  `shellcheck -x scripts/*.sh && python3 -m pyflakes scripts/*.py scripts/tests/*.py .github/scripts/*.py
  Engine/tests/run_engine_smoke.py Engine/tests/run_engine_restore.py`
- The scripts' own tests, on Linux or a Mac with cmake, ninja, git, jq and unzip: `for test in scripts/tests/test_*.py;
  do python3 "$test"; done`. CI runs them in `engine.yml`'s lint job.
- The engine's sources, fetched and checked against their sha256s, on Linux or a Mac:
  `FETCH_ONLY=1 scripts/build-mudlet-deps.sh /tmp/deps`
- The engine the app links, CI's newest from `main` of this checkout's bridge, unpacked into `Engine/Swift`, with `gh`
  signed in and `unzip`: `scripts/fetch-engine.sh`. Run it before building the app.
- libdatachannel and OpenSSL, which debug builds link, as `build-ipa.sh --remote-play` does, and no build goes without,
  on a Mac with cmake and ninja: `Packages/MudletRtc/Scripts/build.sh`, once before building the app, and again when it,
  `Native/CMakeLists.txt` beside it or `scripts/ios-platform.sh` changes. CI's `.github/actions/rtc` caches it.
- libmudlet for iOS, on a Mac with Xcode 26 only: the four commands in `CONTRIBUTING.md`, "Building the engine"; CI
  runs them in `.github/workflows/engine.yml`.
- The engine and its smoke test on Linux, which needs a desktop Qt 6.12.0 with qt5compat, qtmultimedia, qtspeech,
  qtsvg and qtdeclarative, and the packages `scripts/build-libmudlet-host.sh` names:
  `QT_HOST_PATH=<qt>/gcc_64 scripts/build-libmudlet-host.sh ../mudlet build/libmudlet-host out/libmudlet-host`, then
  `cmake -S Engine -B build/engine-host -G Ninja -DCMAKE_PREFIX_PATH=<qt>/gcc_64 -DLIBMUDLET_DIR=out/libmudlet-host`,
  `cmake --build build/engine-host` and
  `python3 Engine/tests/run_engine_smoke.py program build/engine-host/tests/engine_smoke`.
  The same build's restore of the session after a kill:
  `python3 Engine/tests/run_engine_restore.py build/engine-host/tests/engine_restore`.
- The Swift side of the bridge on Linux, with the same host build and a Swift 6.2 toolchain from swift.org: the same
  `cmake` with `-DMUDLET_ENGINE_SWIFT=ON -DCMAKE_Swift_COMPILER=<swift>/usr/bin/swiftc`, then
  `python3 Engine/tests/run_engine_smoke.py program build/engine-host/LiveEngineSmoke`.
- The same on the simulator, on a Mac, after libmudlet for it:
  `IOS_PLATFORM=simulator scripts/build-engine.sh out/libmudlet-simulator build/engine-simulator`, then
  `python3 Engine/tests/run_engine_smoke.py simulator build/engine-simulator/tests/EngineSmoke.app`.

The app:

```sh
App/Scripts/lint.sh                    # swift-format, the strings checks and tests, ShellCheck, actionlint, pyflakes
ANDROID_TRANSLATIONS=../android App/Scripts/lint.sh
                                       # and Android's translations imported, as CI: CONTRIBUTING.md
xcodegen generate                      # Mudlet.xcodeproj from project.yml, after any change to it or to App/'s files
xcodebuild build-for-testing -project Mudlet.xcodeproj -scheme Mudlet \
  -destination "generic/platform=iOS Simulator" -derivedDataPath build/DerivedData -jobs 2
App/Scripts/ci-test.sh iphone "platform=iOS Simulator,name=iPhone 17,OS=26.5"   # after build-for-testing
App/Scripts/ci-test.sh ipad "platform=iOS Simulator,name=iPad (A16),OS=26.5"
App/Scripts/build-ipa.sh               # build/Mudlet-unsigned.ipa for devices, unsigned, to sideload
App/Scripts/build-ipa.sh --remote-play # the same with playing through Mudlet on a PC: docs/remote-play.md
```

`lint.sh` needs Python 3 with `App/Scripts/lint-requirements.txt`, and `swift format` (Xcode, or a Swift 6 toolchain) or
Docker with `SWIFT_IMAGE` set to the image `app.yml` names. `ci-test.sh` runs the unit and the UI tests, or only the
`-only-testing` identifiers given after the destination (`MudletUITests/AboutUITests`), and puts their screenshots in
`build/screenshots/<name>`. A pull request's CI runs the unit tests and MudletCore's alone, as the UI tests take hours
on CI's simulator (`main` runs them every four hours, in shards, `App/Scripts/ui-test-shards.py`): one that changes what
a UI test covers runs those by hand ("Test" in `CONTRIBUTING.md`).

Xcode, `xcodebuild` and the Simulator run only on macOS. On Linux, run what does not need them (`lint.sh`, scripts,
tests of plain Swift or C++ code), and say in the pull request what was left for CI or a Mac.

## Skills

Procedures too long for this file are in `.agents/skills/<name>/SKILL.md` (Claude Code reads them through the
`.claude/skills` link). Read the one for the task before starting it:

- `review-own-change`: reviewing a change you wrote before its pull request: the review plugin, its findings
  verified by running them, fixed, repeated
- `open-pr`: publishing a branch and opening its pull request, with the title and body this repository uses

A procedure that takes more than a few lines here (running on the Simulator or a device, bumping Qt or Xcode, a
release) becomes a skill of its own, added to this list.

## Rules

- The machine may be shared: cap parallel builds at two jobs (`xcodebuild -jobs 2`, `JOBS=2` for scripts that take
  it) rather than every core.
- Before a commit: the lint and the tests for what changed. Formatting-only changes go in a commit of their own.
- A new test must fail without the fix: run it on the base first. A green run proves nothing until it has been red.
- Docs change with the code they describe. Keep a doc's facts true: run what it tells others to run.
- Support the oldest iOS the toolchain allows. The deployment target is the highest of the floors Xcode and Qt set,
  and nothing else: Qt 6.12 needs iOS 18 ([its iOS page](https://doc.qt.io/qt-6.12/ios.html)), while Xcode 27
  deploys to iOS 15 ([Apple's table](https://developer.apple.com/support/xcode/)). Never raise it for a convenience:
  an API newer than the target goes behind `if #available` with a fallback, or waits. A Qt choice that lowers the
  floor is worth weighing against staying on Android's Qt.
- Do not bump Qt, Xcode, the iOS deployment target or the Swift toolchain on their own: one pull request moves the
  ones that are tied together, and says which floor moved and why.
- Changes Mudlet needs go upstream to Mudlet/Mudlet, and are carried here as patches until merged there. Each carried
  patch names its Mudlet/Mudlet pull request once it is open.
- `Engine/tests/fake_telnet.py`, the fake game the tests connect a real engine to, is Mudlet/android's
  `native/tests/fake_telnet.py`, copied unchanged: change it there first, never here (`docs/architecture.md`,
  "The fake engine").
- Mudlet desktop is the reference for anything a script or a game can see. Close a gap upstream or in the app's
  renderer; never add an iOS-only Lua function or event. A deliberate difference goes in `docs/divergences.md`, with
  why matching desktop would be worse.
- Every screen and control works with VoiceOver alone, with Dynamic Type at its largest sizes, and with a hardware
  keyboard. The app's own text comes from its localized strings, never literals in code. Check a layout in Xcode's
  double-length and right-to-left pseudolanguages.
- A keyboard shortcut goes in `docs/keyboard-shortcuts.md` before it goes in code, checked against the keys there
  and the ones iPadOS keeps.
- The app's text is in `App/Resources/Localizable.xcstrings`, each string added by hand with a lowerCamelCase key and
  a comment for translators, and used through the symbol Xcode generates for it (`Text(.profilesTitle)`), so a
  missing one fails the build. `Text(verbatim:)` is for text that is not the app's own: what a game sends, a
  profile's name. `App/Scripts/check-strings.py`, in the lint, finds literals, unused keys and missing comments.
- Stored names are the player's data: renaming one alone orphans what players already have. Rename one only with a
  migration that runs before the first read, and a test that reads the old name. List each here as it lands: the
  bundle id, `UserDefaults` keys and the values they hold, Keychain services and accounts, the files and folders the
  app and the engine keep, notification categories.
  - The engine's files under `QStandardPaths::AppDataLocation`: `mudlet/` (the profiles, `Mudlet.ini`, Mudlet's
    credential store `credentials/`, and `profile-order.json`, the profiles' names, the last opened first, which the
    list follows: `Engine/host/ProfileStore.cpp`), `engine-session.json` and `engine-stopped`, named in
    `Engine/host/MudletEngine.cpp` as on Android.
  - `on-this-device` beside them (`BackupScope.markerName`), empty and in no backup: a start that finds it missing
    forgets this device's state (`BackupScope.forgetIfRestored`). Renamed, every device forgets its state once.
  - The bundle id, `org.mudlet.mudlet` (`project.yml`), as Android's application id.
  - Notification categories `tells`, `newText` and `away` (the warning that iOS is about to pause the app), a game's
    "new game text" notification's identifier `newText.<the game's name>`, the warning's `away.<a UUID>`, the
    `profile` key of a notification's `userInfo`, and its `expires` key, when a tell or the warning goes, in seconds
    since 1970 as a `Double` (`GameNotificationNames`).
  - `UserDefaults` `notificationsDeclined`, true once the player turned down the notifications' explanation with Not
    now (`GameNotificationNames.declinedKey`), Android's preference of the name.
  - `UserDefaults` "packageUiShown:" + a profile's name in lower case: the names of the packages whose interface the
    player shows on a phone anyway, as Android's preference of the same name (`PackageInterfacePreferences`).
  - `UserDefaults` "mapAutoDownload:" + a profile's name in lower case: `true` once the profile's first offered map
    was decided, downloaded by itself or kept, as Android's preference of the same name (`MapAutoDownloadStore`).
  - A profile's command suggestions and pinned commands (`MudletSuggest`'s `SuggestFile`): `<profile>.txt` and
    `<profile>.pins` in the folder the app gives (`Application Support/suggest`, `CommandSuggestions.folder`), the
    profile's name encoded as Java's `URLEncoder` does, in the formats `mudlet-suggest 1` and `mudlet-pins 1`.
    Android's names and formats, so a profile's files move between them.
  - The sizes a profile starts with (`StartSizes.storedKey`): `UserDefaults` key `startSizes`, holding
    `StartSizes.encode()`'s JSON (`window`, `mainW`, `mainH`, `columns`, `rows`, and `device` with `pointer`, `hover`,
    `dpr` and `pixelScale`). Android's key and JSON.
  - The test build's update check (`PtbUpdateCheck.Store`): `UserDefaults` keys `ptbLastCheck` (milliseconds since
    1970), `ptbNewestVersion` and `ptbDismissedVersion` (versionCodes), each an `Int64`, 0 for none. Android's keys.
  - How the app's last run ended (`AppRuns`): `UserDefaults` keys `appRun`, holding `front`, `away`, `awayConnected` or
    `ended`; `appRunBoot`, when the device started as that run read it, in seconds since 1970, a `Double`; and
    `engineStoppedAnswered`, a `Bool`, whether the player answered the notice that iOS stopped Mudlet, Android's key.
  - iOS's report of the app's last crash (`CrashReports.fileName`): `last-crash.json` in `Application Support`, marked
    for no backup. The app's own; Android's report has the system's list of exits.
  - Feature callouts (`StoredCallouts`): `UserDefaults` keys `callout:<id>:dismissed` (a `Bool`) and
    `callout:<id>:shown` (an `Int`, the times it appeared), each `id` a `Feature`'s raw value (`gameSwitching`).
    Android's keys.
  - The game screen's tour (`GameTourShown`): `UserDefaults` key `gameTourShown`, a `Bool`, whether it has shown since
    the app was installed or `takeAgain()` last cleared it. Android's key.
  - `UserDefaults.standard`: each `AppSetting` by its key, which is Android's (`theStoredNamesAreAndroidsAndUnchanged`
    lists them), holding a `Bool`, an `Int` (a colour as `0xRRGGBB`), a `String`, or for a `SettingChoice` its raw
    value, Android's constant name; and `gamesAwaitingDefaults`, the names of the games added in the app not yet given
    the app's settings, as an array of strings.
  - The values of `consoleFont`: `device`, `bitstreamVeraSansMono`, `ubuntuMono` (`ConsoleFontChoice`) and `added:`
    before the id of a font the player added, the 16 hex digits that name its file `<id>.font` in
    `Application Support/fonts` (`FontStore`). Android's values and file names.
  - `UserDefaults` `installRun` (`AppEngine.installRunKey`), a `Bool`, true once this install has run with its engine
    started: before that, a run with no profile forgets the Keychain's passwords, which an earlier install left. The
    app's own; Android's passwords go with its uninstall.
  - The self-test's profile, `Self-test` (`SelfTest.profile`), Android's name, in debug builds.
  - Keychain: the profiles' passwords are generic passwords under the service `org.mudlet.mudlet.profiles`, each
    account the profile's name in lower case, `proxy:` before it for the proxy's (`PasswordStore.account`, Android's
    keys). The pairing with Mudlet on a PC, its secret in it, is `remote:pc` beside them (`PasswordStore.Kind.remote`
    and `RemotePlay.storedAs`), Android's key too. All are kept on this device only
    (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
  - `UserDefaults` `lastProfile` (`AppEngine.lastPlayedKey`): the name of the profile last opened, which the start
    screen offers first, Android's preference of the name.
  - `UserDefaults` `hiddenGames`: the names of the games the player hid from "Find a game", an array of strings
    (`HiddenGames`), as Android's preference of that name.
  - A profile's backup and copies (`Packages/MudletCore/Sources/MudletCore/Profiles`), desktop's and Android's
    names: profiles in `mudlet/profiles/<name>/` under the engine's data folder, its saves in `current/*.xml` and
    its maps in `map/`; an export is `<name>-<yyyy-MM-dd>.zip` holding one folder `<name>/`; a settings-only copy's
    save is `current/Copied profile (settings only).xml`, beside the items `url`, `port`, `ssl_tsl`, `login` and
    `description`. The secrets and sign-ins no export, import or copy takes, at the top of the folder: `password`,
    `irc_password`, `encryption_key`, `reconnect` and the folder `passwords/`.
  - Mudlet's package repository index, `mpkg.packages.json` in the profile's folder `mudlet/profiles/<name>/`
    (`PackageRepository.indexFileName`), where desktop's Package Manager and the mpkg package keep it, as Android.
  - `UserDefaults` "consoleZoom:" + a profile's name in lower case + ":" + a script console's name, both encoded as
    Java's `URLEncoder` does: the text size the player pinched that console to and its scripts' size, as
    "chosen,scripts" (`ConsoleZooms`), as Android's preference of that name.
  - `UserDefaults` of the movement pad beyond its `AppSetting`s (`PadSettings`), as Android's settings of the same
    names: `movementPadOverTextX` and `movementPadOverTextY`, Doubles from 0 to 1, once the pad is moved; and
    `movementPadDiagonals:` and the game's name lowercased, `false` only while that game's diagonals are off.
- Comment only a why the code cannot show: a Qt or iOS quirk, a workaround, an ordering or threading constraint, a
  file or wire format constraint, or why the obvious alternative is wrong. Never narrate the change ("previously",
  "now", "fixes #12"): that is the commit message's. Keep translators' comments and tool directives, and update them
  with what they describe.
- Squash (or rebase) into `main`, never a merge commit; update branches by rebasing: "Merging" in CONTRIBUTING.md.
- No signing certificate, provisioning profile, App Store Connect key or password is ever committed.
- Never commit build output or Xcode's per-user state (`.gitignore` lists it).

## Traps (do not fix)

Each looks wrong and is not. Add each as it is found, with what breaks without it and what, if anything, catches its
removal.

- The engine is built for the simulator twice, and the two are one slice of `MudletEngineCore.xcframework`
  (`scripts/make-xcframework.py`, with lipo): x86_64 against Qt for iOS 6.12.0, and arm64 against Qt and FFmpeg built
  from their sources (`scripts/build-qt-ios-simulator.sh`), as Qt 6.12.0 for iOS has no arm64 simulator libraries, so
  an arm64 simulator link against it finds none of Qt. `IOS_SIMULATOR_ARCH` picks one for every engine script
  (`scripts/ios-platform.sh`); x86_64, the default, needs Qt for iOS, arm64 that Qt as `QT_IOS`. `engine.yml` builds
  both, and its package job fails without either.
- Qt for the arm64 simulator is built with `-no-feature-libresolv`, as Qt for iOS's own build is: with libresolv,
  QtNetwork links `-lresolv`, which `Engine/Swift/Package.swift` does not, and `scripts/check-package-links.py` fails
  the package job.
- The app's CI builds for the simulator with `ARCHS=arm64 ONLY_ACTIVE_ARCH=NO` (`app.yml`'s build job), though the
  engine's simulator slice has x86_64 too: its runners are Apple silicon, and a generic simulator destination
  otherwise builds both, for twice the time, x86_64 for nothing. Nothing fails without it; the build takes longer. An
  engine fetched from before the simulator slice had arm64 fails the arm64 link: `scripts/fetch-engine.sh` again.
- The engine deploys to iOS 18.0, not lower: Qt 6.12.0's objects are built for iOS 18.0 (their `LC_BUILD_VERSION`),
  and a link for 17 only warns, then fails on a device running 17 where Qt calls what 17 lacks.
- Qt runs on a thread of its own (`Engine/host/EngineThread`), with `-platform offscreen`, though iOS has a platform
  of its own: Qt's iOS platform takes the app's `main()` and UIKit's main thread, which SwiftUI owns. Its "QApplication
  was not created in the main() thread" warning is expected. Nothing may make a `QObject` before `EngineThread` starts:
  Qt would take that thread for its main thread. `docs/architecture.md`, "The engine's thread".
- `mudlet_engine_target()` sets `qt_no_entrypoint` and `QT_DEFAULT_PLUGINS 0` on a program that links the engine:
  without them Qt's CMake links its iOS platform and an entry point that replaces the program's `main()`.
  `scripts/build-engine.sh` fails if the smoke test app carries Qt's iOS platform.
- `MudletEngine` (`Engine/Swift`) and what imports it build with C++ interoperability, though its C++ imports are
  `internal`: Swift records them in the module all the same, and a client without it fails with "cannot load
  underlying module for 'CxxStdlib'". The Linux build of `LiveEngineSmoke` shows it.
- `scripts/merge-engine-lib.py` leaves Qt's loose resource initialisers (GUI shaders, PDF writer, Multimedia's video
  shaders) out of the engine's library: a static library cannot carry them, and the engine reads none. A Qt feature
  that does read one (Qt Quick, video) needs them linked as objects into the app.
- `scripts/build-mudlet-deps.sh` builds PCRE2 10.47, not the newest: it is the one Qt 6.12.0 bundles, and a static
  link keeps one of the `_pcre2_ckd_smul` both define. Move it with Qt.
- `Packages/MudletRtc`'s sources are each inside `#if REMOTE_PLAY`, and so is what in the app imports it. Debug builds
  have it, and the .ipa `App/Scripts/build-ipa.sh --remote-play` makes to try it (`docs/remote-play.md`): a release is not to
  hold OpenSSL until its export is settled (`docs/release.md`, "Export compliance"), and Swift keeps a linked package's
  classes though nothing uses them. `App/Scripts/build-ipa.sh` alone fails if its build holds OpenSSL.
- FFmpeg is five dynamic XCFrameworks beside `MudletEngineCore.xcframework`, not merged into it, and
  `Engine/CMakeLists.txt` links their slices by path rather than with Qt's `qt_add_ios_ffmpeg_libraries()`: Qt for
  iOS ships FFmpeg only as dynamic frameworks, which a static library cannot hold, and that function embeds them only
  with the Xcode generator, not this Ninja build. An app without them in its `Frameworks/` fails to launch.
  `scripts/build-engine.sh` fails if the smoke test app lacks one, and `scripts/check-package-links.py` if
  `Package.swift` does. `docs/architecture.md`, "Sound".
