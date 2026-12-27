# Contributing

How to build, test and check the app, where things are, the rules the code keeps, and how pull requests are merged.
Coding agents' instructions are in [`docs/ai-instructions.md`](docs/ai-instructions.md), which `CLAUDE.md` and
`AGENTS.md` link to, and their longer procedures in `.agents/skills/`, which `.claude/skills` links to.

## Where things are

| Where | What |
|---|---|
| `project.yml` | XcodeGen's spec for `Mudlet.xcodeproj`: the app, which depends on the local `Packages/MudletCore` and the engine's `Engine/Swift`, its unit tests and its UI tests, and the `Mudlet` scheme. The project is generated, never committed |
| `App/Sources/` | The app: SwiftUI, iPhone and iPad, iOS 18 and later (Qt 6.12's floor: "Support the oldest iOS" in `docs/ai-instructions.md`). `Engine/`: `AppEngine`, the app's side of the engine; `Profiles/`: the start screen and editor, the games it offers and the hidden games; `Game/`: the game screen ([`docs/architecture.md`](docs/architecture.md), "The app") |
| `App/Resources/` | `Localizable.xcstrings`, the app's text; `Assets.xcassets`, the app icon ([`docs/app-icon.md`](docs/app-icon.md)) and the accent colour; `Games/`, the games the start screen offers ([`docs/listed-games.md`](docs/listed-games.md)); `PrivacyInfo.xcprivacy`, the privacy manifest, and `InfoPlist.xcstrings`, the system's questions' text ([`docs/release.md`](docs/release.md)) |
| `App/Tests/` | The unit tests (Swift Testing), run in the app |
| `App/UITests/` | The UI tests (XCTest): each screen in the largest text size, double-length strings and right to left, with an accessibility audit and a screenshot; on the fake engine but for `EngineUITests`, the real one against the fake game |
| `App/Sources/Debug/` | Debug builds only: `UITestScreens`, the screens a UI test opens by name with `-uiTestScreen <name>`, over a fake engine with one game connected |
| `App/Scripts/` | `lint.sh` and what it runs: `check-strings.py` with its tests; `ci-test.sh`, which runs the tests on one simulator as CI does; `copy-android-games.sh`, which copies the games the start screen offers from Mudlet/android; `import-android-translations.py` with its tests, which fills the app's text with Mudlet/android's translations of the same English; `build-ipa.sh`, the unsigned `.ipa` to sideload; `lost-touches.py` with its tests, which finds the failed UI tests in which the simulator lost a touch, for `ci-test.sh` to run again; `ui-test-shards.py` with its tests, which splits the UI tests into CI's shards by `App/Scripts/ui-test-timings.json` |
| `.github/workflows/app.yml` | The app's CI: the lint on Linux; on macOS the `build` job, which compiles the app and its tests (with the engine `scripts/fetch-engine.sh` fetches) in minutes with main's build restored, then with what it built the unit tests and MudletCore's on an iPhone simulator; on `main`'s pushes and by hand, the unsigned `.ipa`; and the UI tests: those a run by hand names in the test job, all of them, every four hours if the app on `main` has changed or in a run by hand that names none, in the `ui` job's four shards side by side, on an iPhone or an iPad, which `ui-summary` sums up |
| `Packages/MudletRtc` | The WebRTC data channel to Mudlet on a PC, over libdatachannel, which its `Scripts/build.sh` builds ("Playing through Mudlet on a PC" in `docs/architecture.md`). The app links it in debug builds and in the one to try it with (`docs/remote-play.md`), for now. Its CI is `.github/workflows/rtc.yml` |
| `docs/` | [`ai-instructions.md`](docs/ai-instructions.md), [`divergences.md`](docs/divergences.md) (where the app differs from Mudlet desktop on purpose), [`app-icon.md`](docs/app-icon.md), [`listed-games.md`](docs/listed-games.md), [`release.md`](docs/release.md) (what a TestFlight or App Store release has, and what is still open) |

## Setting up

A Mac with Xcode 26.5 (CI's, `XCODE` in `app.yml`) and its iOS 26.5 simulators (CI's runner has no iOS 18 runtime,
the deployment target's, so the oldest iOS is tested on a device or a Mac that has it), and from Homebrew or their
releases:

- [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.0, which makes the Xcode project;
- [xcbeautify](https://github.com/cpisciotta/xcbeautify), which `ci-test.sh` reads `xcodebuild`'s output with;
- Python 3 with the lint's tools: `python3 -m venv .venv && .venv/bin/pip install -r App/Scripts/lint-requirements.txt`,
  then `.venv/bin` on `PATH`.

The lint also runs on Linux, with a Swift 6 toolchain's `swift format`, or Docker and
`SWIFT_IMAGE=swift:6.4.3-noble` (CI's). Nothing is signed: the app builds for the simulator with no team set.
`DEVELOPMENT_TEAM` stays empty in `project.yml`; to run on your own device, set it in the generated project, which
is never committed, and never commit a certificate, profile or key.

## Build

The app links the engine, `Engine/Swift/MudletEngineCore.xcframework`, which is not in git. Fetch the one CI built
from `main` first, and again when the engine changes, with [gh](https://cli.github.com) signed in (`gh auth login`)
and `unzip`, or build it ("Building the engine"). It compares the bridge at the commits CI's engines were built at, so
it needs a clone that has them: not a shallow one, and fetched (`git fetch`) since they ran:

```sh
scripts/fetch-engine.sh                 # main's newest Engine run of this bridge; or name a branch, and a commit
```

Its header says which engine it takes. It fails while no engine of the checkout's bridge has been kept, as until
`main`'s Engine run of a change to the bridge has passed: wait for that run, or build the engine.

The engine's simulator slice is arm64 and x86_64, so the app builds and runs natively on the simulator of an Apple
silicon Mac or an Intel one. A generic simulator destination builds both; CI, on Apple silicon, adds
`ARCHS=arm64 ONLY_ACTIVE_ARCH=NO` to build only its own.

A debug build, and the one `App/Scripts/build-ipa.sh --remote-play` makes, link libdatachannel and OpenSSL too, for
playing through Mudlet on a PC, and no build goes without their XCFramework, which is not in git either. Build it from
their sources once, and again when what it is built by changes (`Packages/MudletRtc/Scripts/build.sh`,
`Packages/MudletRtc/Native/CMakeLists.txt` or `scripts/ios-platform.sh`). It needs cmake and ninja (`brew install cmake ninja`); CI does it with `.github/actions/rtc`:

```sh
Packages/MudletRtc/Scripts/build.sh
```

Then:

```sh
xcodegen generate     # again after changing project.yml, or adding or removing a file in App/
xcodebuild build-for-testing -project Mudlet.xcodeproj -scheme Mudlet \
  -destination "generic/platform=iOS Simulator" -derivedDataPath build/DerivedData -jobs 2
```

## Test

The `Mudlet` scheme's tests are the unit tests and the UI tests; in Xcode, Product > Test. The UI tests run the fake
engine (`-fakeEngine YES`), but for `EngineUITests`, which needs the fake game running on the Mac,
`scripts/start-fake-game.sh <log>`, and the port it prints exported as `TEST_RUNNER_MUDLET_FAKE_GAME_PORT` for
`xcodebuild`, and fails without it; `ci-test.sh` starts it. In Xcode, set `MUDLET_FAKE_GAME_PORT` to that port in
Product > Scheme > Edit Scheme, Test, Environment Variables: an edit to the generated project, which `xcodegen
generate` overwrites, and which `project.yml` cannot carry, as the port is new at each start.
`FirstUseUITests` walks a new player's first use through real games over the internet (Aardwolf, from the games list,
and Discworld, added by its address), making a character on Aardwolf each run: it runs only with
`TEST_RUNNER_MUDLET_REAL_GAMES=1` (`MUDLET_REAL_GAMES` in Xcode's scheme), which CI sets when `only-testing` names it,
and is skipped otherwise, so `main`'s runs do not make a character at each push.
From the command line, after `build-for-testing`, as CI runs them, with the results in `build/<name>.xcresult` and
the UI tests' screenshots in `build/screenshots/<name>`:

```sh
App/Scripts/ci-test.sh iphone "platform=iOS Simulator,name=iPhone 17,OS=26.5"
App/Scripts/ci-test.sh ipad "platform=iOS Simulator,name=iPad (A16),OS=26.5"
App/Scripts/lint.sh
```

A screen nothing opens yet, or one deep in a flow, is reached in a UI test through `UITestScreens`: add one line to
its `screens`, the screen's name and its view made from the fake engine and its connected game, then
`try checkScreen(uiTestScreen: "<name>", ready: "<the start of a label on it>")` in `ScreensUITests` checks it as it is,
at the largest text size, in double length and right to left, each audited and photographed. Reduce Motion and
Increase Contrast cannot be set from a UI test, so those are checked by hand.

The same screens are checked in the unit tests too, in seconds, in the app's own process (`App/Tests/ScreenChecks`):
`ScreenHost` shows a screen of `UITestScreens` in a window of its own, plain, at the largest text size and right to
left, and `ScreenAudit` reads what VoiceOver reaches on it and checks that each element has words, each control is at
least 24 points across (WCAG 2.2's 2.5.8), the screen has a heading, and no two controls lie over each other. A screen
is added to `ScreenChecksTests.theScreenPassesEachCheck`'s list. Clipped text and contrast only the system's audit
sees, so the UI tests keep those.

A pull request's CI, and a push's to `main`, run the unit tests and MudletCore's, not the UI tests, which take over four
hours on one of CI's simulators: a run on `main` every four hours takes them all, in four shards on runners side by
side, of an hour or more each, on an iPhone in one run and an iPad in the next, as `ui-summary` says. While the app has
not changed since they last ran on either, it takes none, and fails if they failed then. A scheduled run that passes on
one device is red all the same (`ui-other-device`) while the other's last did not on the same app. A new failure there
is from any of the pull requests merged since they last ran. `App/Scripts/ui-test-shards.py` splits them by each test's
time on the device in `App/Scripts/ui-test-timings.json`, a new test taking the median; when the shards drift apart,
replace that file with the `ui-test-timings` artifact of the newest scheduled run on that device. A pull request that
changes what a UI test covers runs those tests for its branch by hand, naming them in the `only-testing` input as
`xcodebuild -only-testing` takes them, and says so in its description:

```sh
gh api -X POST repos/Mudlet/ios/actions/workflows/app.yml/dispatches -f ref=<branch> \
  -f "inputs[only-testing]=MudletUITests/AboutUITests MudletUITests/ScreensUITests/testTheMap"
```

They run on an iPhone; with `-f "inputs[device]=ipad"` added, on an iPad, as a pull request that changes an iPad's layout
runs them. CI uploads the screenshots as the `app-screenshots` artifact, and each shard's as
`app-ui-<device>-<shard>-screenshots`, so a pull request that changes a screen shows it before and after. Failures are annotations
on the check run, with the counts in the job's summary.

### A tap that did nothing

Where a UI test fails as if a tap was never made, `build/<name>-touches.log` says what became of it: the simulator's own
log of the touches it was sent, which `ci-test.sh` keeps when the tests fail, and CI uploads with the logs. Find the tap
by its time, which `build/<name>.log` gives from the test's start. XCTest makes a touchscreen for each tap and takes it
away about a tenth of a second after the finger lifts, so a tap that went well reads, from `backboardd` unless said:

- `digitizer attached`, then `contact 2 presence: touching`: the finger went down.
- `contact 2 presence: none`: it lifted.
- `service canceled`, from `testmanagerd`, `digitizer detached`, and `digitizer did disappear` with `contacts: []`: the
  touchscreen went, with no finger on it.

Typing makes a touchscreen too, which no finger touches. Without `presence: none` before the touchscreen goes, the lift
never came, and the touch was lost between XCTest and the simulator, not in the app.

`*** unknown digitizer` at the touch's time says the simulator set the touchscreen up twice for it. Most touches have no
such line, and one that has can still go well, but look for two ways it goes wrong:

- `didn't see a previous touch down or range-in event for pathIndex:2; skipping event`: the simulator refused the rest
  of the touch, its lift too.
- `presence: touching` some tenths of a second after `testmanagerd`'s `new virtual service`: a drag was under way by
  then, or over, so the app saw it start late or not move at all.

Neither is the app's, and no player meets it: a phone's touchscreen is there all along, not set up for each touch.
`App/Scripts/lost-touches.py` finds both, and where every test that failed has one, `ci-test.sh` runs those tests once
more and passes if they pass. The job's summary and a warning on the run still name each, the time of the touch and how
the second run went, and its files are `build/again-<name>*`. Where any test failed without such a touch, none runs
again.

A `cancel` between the first two is the system taking the touch from the app: `system gesture stealing the touches` for
the home gesture, `soft cancel` with `canceling paths` where another app comes to the front. A tap that reads as it
should was the simulator's to deliver, and it did, so look in the app: a window that came over the control, or a cancel
of the app's own, leaves no line here.

## Sideload

The app's CI on `main`'s pushes uploads `Mudlet-unsigned.ipa` as the `mudlet-ipa` artifact; pull requests don't build
it. Download it from the run's page (Actions, App, the latest run of a push to `main`, or "Run workflow" for a fresh
one), and install it on an iPhone or iPad with a tool that signs it with your own Apple ID, such as
[AltStore](https://altstore.io) or [Sideloadly](https://sideloadly.io); with a free Apple ID, the app stops opening
after 7 days until it is installed again. To build it on a Mac, after `xcodegen generate`:

```sh
App/Scripts/build-ipa.sh               # build/Mudlet-unsigned.ipa
```

The one to try playing through Mudlet on a PC with is built by hand only: `docs/remote-play.md`.

## Reading a crash report

A problem report made after Mudlet crashed on an iPhone or iPad holds iOS's report of it ("The last crash, as iOS
reported it"), whose stack is of offsets into the app. `App/Scripts/read-crash.py` names the functions, on Linux with
LLVM or Swift's toolchain, or on a Mac, given the app of the same build: unzip the `mudlet-ipa` artifact of the App run
of its commit, and the `.ipa` in it. The report's second line names the commit of the app that made the report, which
may be newer than the one that crashed. The crash's own is in the name of its symbols' artifact, with the UUID that the
crash's "Binaries" give Mudlet, if it was a build of `main`:

```sh
gh api --paginate "repos/Mudlet/ios/actions/artifacts?per_page=100" --jq '.artifacts[].name' | grep <the UUID>
```

Then, with the problem report in `report.txt`:

```sh
App/Scripts/read-crash.py Payload/Mudlet.app/Mudlet report.txt
```

It fails if the app is another build's. A run on `main` also keeps the build's symbols, as
`mudlet-dsym-<commit>-<UUID>`: given `Mudlet.app.dSYM/Contents/Resources/DWARF/Mudlet` from it, the script says the
lines of code too. iOS hands the app its report on a device alone, never the simulator; a debug build's self-test (at
the foot of the start screen) can crash the app to try it.

## Building the engine

The engine is Mudlet's own core, libmudlet (`mudlet_core` and `mudlet_headless`, through `THeadlessSession`), built
for iOS from a Mudlet checkout, with the patches in `scripts/mudlet-patches/` applied to it. On a Mac with Xcode 26,
Homebrew's `ninja` and `lua`, and Python 3:

```sh
git clone --depth 1 --branch development https://github.com/Mudlet/Mudlet ../mudlet
eval "$(scripts/install-qt.sh ~/Qt | tail -n 2 | sed 's/^/export /')"   # QT_IOS and QT_HOST_PATH
scripts/build-mudlet-deps.sh deps/device
scripts/build-libmudlet.sh ../mudlet build/libmudlet-device deps/device out/libmudlet-device
```

`IOS_PLATFORM=simulator` before the last two builds for the x86_64 simulator instead, into folders of its own. The
last leaves in its `<out>` folder the static libraries, `THeadlessSession.h` with the Mudlet headers it includes, and
`libmudlet.cmake`, which defines the target `libmudlet::headless` for a CMake build with Qt for iOS's toolchain:
`include(<out>/libmudlet.cmake)`.

Qt for iOS has no arm64 simulator libraries, so for the arm64 simulator Qt and the FFmpeg it plays sound through are
built from their sources first, about half an hour, with the host's Qt Shader Tools:

```sh
~/Qt/.aqt-3.3.0/bin/aqt install-qt mac desktop 6.12.0 clang_64 --outputdir ~/Qt -m qtshadertools
scripts/build-qt-ios-simulator.sh ~/Qt/6.12.0/ios-simulator-arm64
export QT_IOS=~/Qt/6.12.0/ios-simulator-arm64 IOS_PLATFORM=simulator IOS_SIMULATOR_ARCH=arm64
```

and the last two commands above then build for it. CI builds all three and uploads them as the artifacts
`libmudlet-ios-device`, `libmudlet-ios-simulator-x86_64` and `libmudlet-ios-simulator-arm64`
(`.github/workflows/engine.yml`), from Mudlet's `development`, and nightly.

The engine host (`Engine/`, `docs/architecture.md`, "The engine") builds against that folder, and its smoke test runs
on the simulator against a fake game; a simulator build of libmudlet comes first:

On an Apple silicon Mac, Xcode 26's simulator runs an x86_64 app only with the universal iOS platform, as Qt's iOS
page says: `xcodebuild -downloadPlatform iOS -architectureVariant universal`; an arm64 build needs none. CI runs each
on a Mac of its own architecture.

```sh
IOS_PLATFORM=simulator scripts/build-engine.sh out/libmudlet-simulator build/engine-simulator
python3 Engine/tests/run_engine_smoke.py simulator build/engine-simulator/tests/EngineSmoke.app
```

The Swift app takes the engine as the package `Engine/Swift` ("The bridge" in `docs/architecture.md`), over
`MudletEngineCore.xcframework` and, beside it, the five FFmpeg XCFrameworks the engine links, which the sound plays
through ("Sound" in `docs/architecture.md`): none is committed. After the device's and the simulator's engine builds, each with its tests:

```sh
python3 scripts/merge-engine-lib.py build/engine-device out/engine-device
python3 scripts/merge-engine-lib.py build/engine-simulator out/engine-simulator
python3 scripts/make-xcframework.py out/engine-device out/engine-simulator Engine/Swift/MudletEngineCore.xcframework
```

Given a simulator build of each architecture, merged into folders of their own, the last makes them one universal
slice, as CI does: `make-xcframework.py <device> <simulator-x86_64> <simulator-arm64> <xcframework>`. It writes
`MudletEngineCore.xcframework` and `libavcodec.xcframework` and the other four beside it, of each build's slice, and
writes `MudletEngineInfo.plist`, the Mudlet version and commit the engine was built from, beside them and into
`Engine/Info`, which the app bundles. CI uploads the same as the artifact `mudlet-engine-xcframework`, which
`scripts/fetch-engine.sh` unpacks there instead ("Build"). Run `xcodegen generate` after either: the project takes
`Engine/Info` only if it was there.

CI also builds the engine and the Swift side on Linux against libmudlet built for the host, and runs both smoke
tests there (`engine.yml`'s `engine-linux`, in Swift's `swift:6.2.3-noble` image): the same checks as the
simulator's but for what only iOS has, back in minutes. It runs on a pull request that changes the engine, its scripts
or `Packages/MudletCore`, as it builds MudletCore's sources too, against Mudlet's latest `development`: when that has
moved since the nightly it rebuilds libmudlet first, and a failure inside Mudlet's own build is upstream's, which the
nightly shows too.

Qt for iOS 6.12.0 decides four things:

- Qt for iOS's simulator libraries are x86_64 alone, and so is its FFmpeg: the arm64 simulator build is against Qt
  and FFmpeg built from source (`scripts/build-qt-ios-simulator.sh`), configured as Qt for iOS is.
- iOS 18.0 is the lowest the engine deploys to: Qt's objects are built for it.
- TLS is Qt's Secure Transport backend, which Qt for iOS has built in, so the engine needs no OpenSSL of its own,
  unlike Android's.
- FFmpeg, which the sound plays through as on Android, is Qt's own build of it, as five dynamic frameworks the app
  embeds: everything else the engine links is static.

### Relinking with your own Qt

Qt is under the LGPL-3.0, and the engine links it statically: `scripts/merge-engine-lib.py` merges Qt's static
libraries for iOS and its plugins into `libMudletEngine.a`, with libmudlet, its dependencies and the bridge, and that is
the library inside `MudletEngineCore.xcframework` the app links. Only Qt's FFmpeg is linked dynamically, as the five
FFmpeg XCFrameworks beside it.

To run the app with another Qt, a modified one among them, rebuild the engine against it and build the app again. Every
source that goes into it is public:

- This repository (the app, `Engine/` and the scripts) at the commit the app you have was built from: a release's
  tag, once releases are tagged (`docs/release.md`, "TestFlight"), or for an IPA from CI ("Sideload") the commit of
  the run that built it. Its patches in `scripts/mudlet-patches/` are applied to Mudlet as it builds.
- Mudlet's, at the commit `MudletCommit` in the engine's `MudletEngineInfo.plist`, which the app carries in its
  bundle (`Payload/Mudlet.app/MudletEngineInfo.plist` in the IPA, which is a zip). The clone of "Building the
  engine" has `development` alone; take that commit into it, and its submodules to theirs, dropping the patches a
  build applied there, which the next build applies again:

  ```sh
  git -C ../mudlet fetch --depth 1 origin <MudletCommit> && git -C ../mudlet checkout --force --detach FETCH_HEAD \
    && git -C ../mudlet submodule update --force
  ```

- The dependencies `scripts/build-mudlet-deps.sh` fetches, each checked against its sha256 (`FETCH_ONLY=1
  scripts/build-mudlet-deps.sh /tmp/deps` fetches them alone). None is built with Qt, so a prefix it already made for
  this repository's commit serves any Qt; it is built again only for a Qt that bundles another PCRE2 (below).

The scripts take Qt from two variables, not from where `scripts/install-qt.sh` puts it:

- `QT_IOS`: a Qt for iOS, static as Qt's own iOS builds are, with the modules `scripts/install-qt.sh` installs
  (qtbase, qtsvg, qt5compat, qtmultimedia and qtspeech), and FFmpeg's XCFrameworks in its `lib/ffmpeg`, where
  `Engine/CMakeLists.txt` links them from.
- `QT_HOST_PATH`: the macOS Qt of the same version it cross-builds with (moc, rcc, and lrelease for Mudlet's
  translations).

With them set instead of from `scripts/install-qt.sh`, the commands of "Building the engine" build it all again, for
the device and the simulator each: `scripts/build-libmudlet.sh` (libmudlet is compiled against Qt's headers, so it is
built again too), `scripts/build-engine.sh`, `scripts/merge-engine-lib.py` and `scripts/make-xcframework.py`, which
leave `Engine/Swift/MudletEngineCore.xcframework` holding your Qt, and `Engine/Info` its `MudletEngineInfo.plist`.
Then `xcodegen generate` and the app's `xcodebuild` ("Build"), or `App/Scripts/build-ipa.sh` for a device, link the
app against it. That unsigned IPA installs on an iPhone or iPad as CI's does, signed with your own Apple ID by the tool
that installs it ("Sideload").

A Qt of another version than the one pinned (Pinned versions) may need the scripts changed too: the deployment target,
PCRE2's version and FFmpeg's are Qt's, and `scripts/build-libmudlet.sh` and `scripts/build-engine.sh` check what they
link.

## Pinned versions

These are pinned to the exact version, and some must move together; each is bumped by hand.

| What | Version | Where |
|---|---|---|
| Qt for iOS and the macOS host Qt | 6.12.0 | `scripts/install-qt.sh` |
| aqtinstall | 3.3.0 | `scripts/install-qt.sh` |
| Xcode and the iOS SDK | 26, the SDK Qt 6.12.0 for iOS is built with | `engine.yml` checks the SDK |
| The engine's deployment target | iOS 18.0, Qt 6.12.0's | `scripts/ios-platform.sh` |
| PCRE2 | 10.47, the one Qt 6.12.0 bundles | `scripts/build-mudlet-deps.sh` |
| FFmpeg | 7.1.3, the one Qt 6.12.0 for iOS ships | Qt for iOS's `lib/ffmpeg`, which `Engine/CMakeLists.txt` links |
| Swift on Linux (the engine's Linux CI) | 6.2.3 | `engine.yml`'s `engine-linux` container |
| Mudlet's other dependencies | in the script | `scripts/build-mudlet-deps.sh`, each with its sha256 |

**Bumping Qt** moves the iOS deployment target, the Xcode the SDK needs and PCRE2 with it: read the new Qt's minimum
iOS (`QMAKE_IOS_DEPLOYMENT_TARGET` in its `mkspecs/qconfig.pri`), the SDK its libraries were built with and the PCRE2
it bundles (`strings` on `libQt6BundledPcre2.a`), change every place in the table in one pull request, and let CI
build both platforms. The caches are keyed on the scripts' hashes, so a bump rebuilds them.

## Translations

The app's text is translated as Mudlet for Android's is (its
[`docs/translations.md`](https://github.com/Mudlet/android/blob/main/docs/translations.md)): developers write the
English in `App/Resources/Localizable.xcstrings`, with a comment for translators ("The app's text" in
`docs/ai-instructions.md`), and translators translate it on [Crowdin](https://crowdin.com), which sends the
translations back as a pull request, "Improve: New Crowdin updates", squashed into `main` once CI is green as any
other. A String Catalog keeps every language in the one file, so Crowdin writes into the file it reads
([`crowdin.yml`](crowdin.yml)). A string not translated yet shows in English. A language is one the app offers once
the catalog has it, as Android offers each `values-<code>/` folder; iOS lists the app's languages in Settings, Apps,
Mudlet, Language.

**Android's translations come first.** Until this app's Crowdin project is set up, and for any string Android had
translated before it, `App/Scripts/import-android-translations.py` fills the catalog from a checkout of
[Mudlet/android](https://github.com/Mudlet/android): where an iOS string's English is Android's word for word (its
escapes and format specifiers read on each side), it takes Android's translation, in the iOS code for each of
Android's language folders (`de-rDE` is `de`, `iw-rIL` is `he`, `zh-rCN` is `zh-Hans`, both Arabic folders `ar`; the
script lists them). It never guesses: a string with no Android twin stays in English, and so does one whose English
Android has under several names translated differently. `App/Scripts/android-translations.json` says which strings to
leave out though their English matches (`skip`), or which Android string one means where the English differs only in
form (`match`). It never overwrites a translation made for iOS; what it wrote is kept in
`App/Scripts/android-translations-imported.json`, so a run updates its own to Android's. Its `android` is the commit
of Mudlet/android the catalog is up to date with, which only CI's lint enforces: it checks that commit out and fails
while a run there would change the catalog or `android-translations-imported.json`, as it does for a new string whose
English Android has translated. So a pull request adding strings runs it, and one moving to Android's newer
translations runs it on a newer checkout and sets `android` to that commit (`git -C ../android rev-parse HEAD`); commit
what it changes in a commit of its own:

```sh
git clone https://github.com/Mudlet/android ../android             # or: git -C ../android fetch
git -C ../android checkout "$(jq -r .android App/Scripts/android-translations.json)"
App/Scripts/import-android-translations.py ../android              # --check: exit 1 if it would change anything
ANDROID_TRANSLATIONS=../android App/Scripts/lint.sh                # the lint as CI runs it
```

Its output is mechanical, so where the catalog conflicts in a rebase, take either side and run it again.

**Setting up Crowdin**, once, by a maintainer, as Android's was (its `docs/translations.md`, "Setting up Crowdin"):

1. **GitHub**: in the Mudlet organisation's Crowdin app (Settings, GitHub Apps, Crowdin, Configure), give it access to
   `Mudlet/ios`.
2. **The project**: on crowdin.com, a public project "Mudlet for iOS", source language English, with as target
   languages those that have a translator ready.
3. **Shared wording**: in its Settings, add Mudlet for Android's and desktop's translation memories and glossaries, so
   what they translated is offered here, and Crowdin's pre-translation from the memory brings Android's translations
   over as the import script does.
4. **The repository**: its Integrations, GitHub, "Source and translation files mode", `Mudlet/ios` and `main`, with
   the configuration file `crowdin.yml`, and "Skip untranslated strings" where it offers it.
5. **Check the upload**: its Sources lists `App/Resources/Localizable.xcstrings` as a String Catalog, each string with
   its translator's comment. Upload the catalog's translations once (`crowdin upload translations
   --auto-approve-imported`), so Android's are Crowdin's starting point rather than replaced by its first pull request.
6. **After that**, a wrong translation is fixed on Crowdin, as on Android: its next pull request would overwrite one
   fixed here. The import script then fills only strings Crowdin has not translated.

The [Crowdin CLI](https://crowdin.github.io/crowdin-cli/) reads the same file, with the project and a personal access
token from the environment, never a file:

```sh
export CROWDIN_PROJECT_ID=<the project's numeric id> CROWDIN_PERSONAL_TOKEN=<a token from your Crowdin account>
crowdin upload sources --dryrun    # what it would upload
crowdin download                   # the translations, into the catalog
```

## Merging

As in Mudlet's own repository ([its CONTRIBUTING.md](https://github.com/Mudlet/Mudlet/blob/development/docs/CONTRIBUTING.md#git-commit-guidelines-for-core-team)),
the preferred order of merging pull requests is:

1. Prefer _squash and merge_ for a clean history and added PR numbers for details of discussion for future comparison.
2. Else _rebase and merge_ if you'd like to keep the history, but know this will not link to the PR in public test
   builds' (PTB) changelogs, etc.
3. Avoid creating a _merge commit_.

Update a branch by rebasing it onto its base, not by merging the base into it, and push it with
`git push --force-with-lease`. A squash leaves one commit per pull request, so its title and description are what
explains the change later: keep them true to what is merged.

Stacked pull requests: once the lower one is squashed into `main`, rebase the next onto `main`, leaving out the lower
one's commits (`git rebase --onto origin/main <the lower branch as it was before the squash> <the next branch>`), and
set its base to `main` before pushing the rebase, if GitHub has not already: changing the base alone starts no run, so a
push made while the base is still the lower branch leaves the macOS jobs unrun. The macOS jobs, the organization's
scarcest runners, run on a pull request once it is ready for review and based on `main`, and it is merged only once they
pass. Build on Linux what can be (`Packages/MudletCore`), and run a workflow by hand on a branch ("Run workflow") for a
draft that needs a Mac first. A pull request that changes `Engine/bridge` has no engine of its bridge until the Engine
workflow has been run by hand on its branch, as the Engine workflow's macOS jobs do not run on pull requests: run it,
then the App workflow's failed run again. A fork's branch cannot be run that way: a maintainer takes its change onto a
branch of this repository and opens the pull request from there.
