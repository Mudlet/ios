# Contributing

How to build, test and check the app, where things are, the rules the code keeps, and how pull requests are merged.
The repository holds no app code yet: the sections on building, testing and where things are come with it. Coding
agents' instructions are in [`docs/ai-instructions.md`](docs/ai-instructions.md), which `CLAUDE.md` and `AGENTS.md`
link to, and their longer procedures in `.agents/skills/`, which `.claude/skills` links to.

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
`MudletEngineCore.xcframework` and, beside it, the five FFmpeg XCFrameworks Qt for iOS ships, which the sound plays
through ("Sound" in `docs/architecture.md`): none is committed. After the device's and the simulator's engine builds, each with its tests:

```sh
python3 scripts/merge-engine-lib.py build/engine-device out/engine-device
python3 scripts/merge-engine-lib.py build/engine-simulator out/engine-simulator
python3 scripts/make-xcframework.py out/engine-device out/engine-simulator Engine/Swift/MudletEngineCore.xcframework
```

The last writes `MudletEngineCore.xcframework` and copies `libavcodec.xcframework` and the other four beside it. CI
uploads the same as the artifact `mudlet-engine-xcframework`, which can be unpacked into `Engine/Swift` instead.

CI also builds the engine and the Swift side on Linux against libmudlet built for the host, and runs both smoke
tests there (`engine.yml`'s `engine-linux`, in Swift's `swift:6.2.3-noble` image): the same checks as the
simulator's but for what only iOS has, back in minutes.

Qt for iOS 6.12.0 decides four things:

- The simulator build is x86_64 alone. Qt has no arm64 simulator libraries, so on an Apple silicon Mac the simulator
  runs the app under Rosetta, and an app's simulator build leaves out arm64 (`EXCLUDED_ARCHS[sdk=iphonesimulator*]`).
- iOS 18.0 is the lowest the engine deploys to: Qt's objects are built for it.
- TLS is Qt's Secure Transport backend, which Qt for iOS has built in, so the engine needs no OpenSSL of its own,
  unlike Android's.
- FFmpeg, which the sound plays through as on Android, is Qt's own build of it, as five dynamic frameworks the app
  embeds: everything else the engine links is static.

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
one's commits (`git rebase --onto origin/main <the lower branch as it was before the squash> <the next branch>`),
and set its base to `main` if GitHub has not already.
