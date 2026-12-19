# Contributing

How to build, test and check the app, where things are, the rules the code keeps, and how pull requests are merged.
Coding agents' instructions are in [`docs/ai-instructions.md`](docs/ai-instructions.md), which `CLAUDE.md` and
`AGENTS.md` link to, and their longer procedures in `.agents/skills/`, which `.claude/skills` links to.

## Where things are

| Where | What |
|---|---|
| `project.yml` | XcodeGen's spec for `Mudlet.xcodeproj`: the app, which depends on the local `Packages/MudletCore`, its unit tests and its UI tests, and the `Mudlet` scheme. The project is generated, never committed |
| `App/Sources/` | The app: SwiftUI, iPhone and iPad, iOS 18 and later (Qt 6.12's floor: "Support the oldest iOS" in `docs/ai-instructions.md`). `Profiles/`: the profile list, the games it offers and the hidden games |
| `App/Resources/` | `Localizable.xcstrings`, the app's text; `Assets.xcassets`, the app icon ([`docs/app-icon.md`](docs/app-icon.md)) and the accent colour; `Games/`, the games the profile list offers ([`docs/listed-games.md`](docs/listed-games.md)) |
| `App/Tests/` | The unit tests (Swift Testing), run in the app |
| `App/UITests/` | The UI tests (XCTest): each screen in the largest text size, double-length strings and right to left, with an accessibility audit and a screenshot |
| `App/Scripts/` | `lint.sh` and what it runs: `check-strings.py` with its tests; `ci-test.sh`, which runs the tests on one simulator as CI does; `copy-android-games.sh`, which copies the games the profile list offers from Mudlet/android; `build-ipa.sh`, the unsigned `.ipa` to sideload |
| `.github/workflows/app.yml` | The app's CI: the lint on Linux, the build and the tests on an iPhone simulator on macOS, and on an iPad one while its `IPAD_TESTS` is `"true"`, and, on `main`, the unsigned `.ipa` |
| `docs/` | [`ai-instructions.md`](docs/ai-instructions.md), [`divergences.md`](docs/divergences.md) (where the app differs from Mudlet desktop on purpose), [`app-icon.md`](docs/app-icon.md), [`listed-games.md`](docs/listed-games.md) |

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

```sh
xcodegen generate     # again after changing project.yml, or adding or removing a file in App/
open Mudlet.xcodeproj # or from the command line, as CI does:
xcodebuild build-for-testing -project Mudlet.xcodeproj -scheme Mudlet \
  -destination "generic/platform=iOS Simulator" -derivedDataPath build/DerivedData -jobs 2
```

## Test

The `Mudlet` scheme's tests are the unit tests and the UI tests; in Xcode, Product > Test. From the command line,
after `build-for-testing`, as CI runs them, with the results in `build/<name>.xcresult` and the UI tests' screenshots
in `build/screenshots/<name>`:

```sh
App/Scripts/ci-test.sh iphone "platform=iOS Simulator,name=iPhone 17,OS=26.5"
App/Scripts/ci-test.sh ipad "platform=iOS Simulator,name=iPad (A16),OS=26.5"
App/Scripts/lint.sh
```

CI runs the iPad's tests only while `IPAD_TESTS` in `app.yml` is `"true"`; while it is off, run them on a Mac before a
change to a layout. CI uploads the screenshots as the `app-screenshots` artifact, so a pull request that changes a
screen shows it before and after. Failures are annotations on the check run, with the counts in the job's summary.

## Sideload

The app's CI on `main` uploads `Mudlet-unsigned.ipa` as the `mudlet-ipa` artifact; pull requests don't build it.
Download it from the run's page (Actions, App, the latest run on `main`, or "Run workflow" for a fresh one), and
install it on an iPhone or iPad with a tool that signs it with your own Apple ID, such as [AltStore](https://altstore.io)
or [Sideloadly](https://sideloadly.io); with a free Apple ID, the app stops opening after 7 days until it is installed
again. To build it on a Mac, after `xcodegen generate`:

```sh
App/Scripts/build-ipa.sh               # build/Mudlet-unsigned.ipa
```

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

`IOS_PLATFORM=simulator` before the last two builds for the simulator instead, into folders of its own. The last
leaves in its `<out>` folder the static libraries, `THeadlessSession.h` with the Mudlet headers it includes, and
`libmudlet.cmake`, which defines the target `libmudlet::headless` for a CMake build with Qt for iOS's toolchain:
`include(<out>/libmudlet.cmake)`. CI builds both and uploads them as the artifacts `libmudlet-ios-device` and
`libmudlet-ios-simulator` (`.github/workflows/engine.yml`), from Mudlet's `development`, and nightly.

The engine host (`Engine/`, `docs/architecture.md`, "The engine") builds against that folder, and its smoke test runs
on the simulator against a fake game; a simulator build of libmudlet comes first:

On an Apple silicon Mac, Xcode 26's simulator runs an x86_64 app only with the universal iOS platform, as Qt's iOS
page says: `xcodebuild -downloadPlatform iOS -architectureVariant universal`. CI's Intel runners need none.

```sh
IOS_PLATFORM=simulator scripts/build-engine.sh out/libmudlet-simulator build/engine-simulator
python3 Engine/tests/run_engine_smoke.py simulator build/engine-simulator/tests/EngineSmoke.app
```

The Swift app takes the engine as the package `Engine/Swift` ("The bridge" in `docs/architecture.md`), over
`MudletEngineCore.xcframework`, which is built, not committed. After the device's and the simulator's engine builds,
each with its tests:

```sh
python3 scripts/merge-engine-lib.py build/engine-device out/engine-device
python3 scripts/merge-engine-lib.py build/engine-simulator out/engine-simulator
python3 scripts/make-xcframework.py out/engine-device out/engine-simulator Engine/Swift/MudletEngineCore.xcframework
```

CI uploads the same as the artifact `mudlet-engine-xcframework`, which can be unpacked there instead.

CI also builds the engine and the Swift side on Linux against libmudlet built for the host, and runs both smoke
tests there (`engine.yml`'s `engine-linux`, in Swift's `swift:6.2.3-noble` image): the same checks as the
simulator's but for what only iOS has, back in minutes.

Qt for iOS 6.12.0 decides three things:

- The simulator build is x86_64 alone. Qt has no arm64 simulator libraries, so on an Apple silicon Mac the simulator
  runs the app under Rosetta, and an app's simulator build leaves out arm64 (`EXCLUDED_ARCHS[sdk=iphonesimulator*]`).
- iOS 18.0 is the lowest the engine deploys to: Qt's objects are built for it.
- TLS is Qt's Secure Transport backend, which Qt for iOS has built in, so the engine needs no OpenSSL of its own,
  unlike Android's.

## Pinned versions

These are pinned to the exact version, and some must move together; each is bumped by hand.

| What | Version | Where |
|---|---|---|
| Qt for iOS and the macOS host Qt | 6.12.0 | `scripts/install-qt.sh` |
| aqtinstall | 3.3.0 | `scripts/install-qt.sh` |
| Xcode and the iOS SDK | 26, the SDK Qt 6.12.0 for iOS is built with | `engine.yml` checks the SDK |
| The engine's deployment target | iOS 18.0, Qt 6.12.0's | `scripts/ios-platform.sh` |
| PCRE2 | 10.47, the one Qt 6.12.0 bundles | `scripts/build-mudlet-deps.sh` |
| Swift on Linux (the engine's Linux CI) | 6.2.3 | `engine.yml`'s `engine-linux` container |
| Mudlet's other dependencies | in the script | `scripts/build-mudlet-deps.sh`, each with its sha256 |

**Bumping Qt** moves the iOS deployment target, the Xcode the SDK needs and PCRE2 with it: read the new Qt's minimum
iOS (`QMAKE_IOS_DEPLOYMENT_TARGET` in its `mkspecs/qconfig.pri`), the SDK its libraries were built with and the PCRE2
it bundles (`strings` on `libQt6BundledPcre2.a`), change every place in the table in one pull request, and let CI
build both platforms. The caches are keyed on the scripts' hashes, so a bump rebuilds them.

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
scarcest runners, run only on a ready pull request into `main`: a stacked or draft one gets the Linux checks alone until
it is both, so build on Linux what can be (`Packages/MudletCore`) and expect the macOS jobs' findings then.
