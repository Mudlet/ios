# Architecture

Mudlet for iOS runs in one process. The engine, libmudlet with Qt as on Android, runs in the app itself, on a
thread of its own, and the Swift app talks to it through direct calls: there is no socket and no JSON between them, as there is
on Android, where the system can freeze the UI's process but not the engine's.

| Where | What |
|---|---|
| `App/` | The Xcode app: SwiftUI screens, the console renderer, settings and the profiles' passwords. Its section here comes with it. |
| `Packages/MudletCore/` | A SwiftPM package that builds and tests on Linux and macOS: the contract between the app and the engine (`MudletCore`), the fake engine (`MudletCoreTesting`), the input line's suggestions (`MudletSuggest`), and the other logic that needs neither (the parts of Android's `:protocol` not tied to the wire, as they are ported). |

| `App/` | The Xcode app: SwiftUI screens, the console renderer, settings and the profiles' passwords ("The app" below). |
| `Packages/MudletCore/` | A SwiftPM package that builds and tests on Linux and macOS: the contract between the app and the engine, the fake engine, and the logic that does not need either (Android's `:suggest` and the parts of `:protocol` not tied to the wire, as they are ported). |
| `Engine/` | libmudlet and Qt for iOS, and the C++ side of the bridge that implements the contract. Its section here comes with it. |

```
App (SwiftUI) ── codes against ──> MudletCore's IEngineControl, IEngine
      ^                                     ^
      | implements IEngineHost, IFrontend   | implemented by
      |                                     |
      └──────── called back by ──────── Engine (Swift over C++ interop -> native/api -> libmudlet)
```

Tests, SwiftUI previews and the app launched with `-fakeEngine YES` put `MudletCoreTesting`'s `FakeEngineControl` and
`FakeEngine` where the engine goes.

`Packages/MudletCore` declares the app's deployment target, iOS 18, and macOS 15, where its tests run besides Linux.

## The contract

`Packages/MudletCore/Sources/MudletCore` mirrors Android's `native/api` ([Mudlet/android](https://github.com/Mudlet/android/tree/main/native/api)),
the boundary between a host and libmudlet:

- `IEngineControl`: the whole engine, its profiles and the app's state. The app holds one.
- `IEngineHost`: what the engine tells the app of its profiles opening and closing, the clipboard, file picking, web
  pages and speech. The app implements it.
- `IEngine`: one open profile's session, which `IEngineHost.profileOpened` hands the app.
- `IFrontend`: what one profile shows: lines, statuses, windows, maps. The app returns one from `profileOpened`.

The structs of `IFrontend.h`, `IEngine.h`, `Link.h` and `Profile.h` are Swift value types of the same names and
fields, `Sendable` and `Hashable`. A port of Android's code that reads them stays mechanical. Where Swift differs:

- **Threads.** The four protocols are `@MainActor`: the app calls the engine and is called back on the main thread.
  Qt's event loop runs on the engine's own thread ("The engine's thread" below), so the bridge carries each call
  across: to the engine's thread for `IEngineControl` and `IEngine`, and to the main actor for `IEngineHost` and
  `IFrontend`.
- **Refusals.** The C++ returns why it did not do something, as a `QString` that is empty once done or the `QString`
  side of a `std::variant`. Swift throws it as `EngineRefusal` (typed throws), and returns the other side.
  `EngineRefusal.check(_:)` turns the C++ form into a throw for the bridge.
- **Out parameters** are return values: `IEngine.link(window:id:)` returns the `Link`, `setTextBoxText` the text the
  box then holds, `setSettings` the keys it refused, with why.
- **Nested types.** Swift protocols cannot nest types, so `IEngine::Proxy`, `RoomEdit`, `KeyPress`, `MapTarget`,
  `ScriptItemKind`, the script search's and the variables' types, `LuaProblem` and `IEngineHost::ProfileState` are
  top-level under the same names. `IEngine`'s constants are `EngineLimits`'.
- **Qt's types.** `QString` is `String`, `QStringList` `[String]`, `QByteArray` `Data`, `QRect`, `QSize` and
  `QPointF` the package's `Rect`, `Size` and `Point` (whole pixels for the first two, as Qt's), a `QVariant` in a
  `QVariantMap` `Variant`, `QDateTime` an optional `Date`, `std::optional` an optional, `qint64` `Int64`, `quint16`
  `Int`. `ColorRun`'s attribute bits and `Link.styles` are the `TextAttributes` option set over the same bits.
  Positions in a line's text (`ColorRun.start`, `.length`) count UTF-16 code units, as `QString`'s do.
- **Names Swift reserves or SwiftUI takes.** `PointerEvent::Type` is `PointerEvent.Kind`, its field `kind`. `Link` is
  `ConsoleLink` and `IEngine::KeyPress` is `KeyPressResult`, as SwiftUI has a `Link` and a `KeyPress`, and a file
  that imports both would have to qualify every use.
- **Argument labels** follow the C++ parameter names, the first one left unlabelled where the method's name says it
  (`send(_:)`, `line(_:runs:isPrompt:time:lineId:)`).

What `IEngine` and `IFrontend` do is described where the C++ declares them, and in Android's
[`docs/protocol.md`](https://github.com/Mudlet/android/blob/main/docs/protocol.md), whose messages they mirror;
the status keys `IFrontend.status` carries are its "Status keys".

## The fake engine

`MudletCoreTesting` is a product of its own, for the app's previews and UI tests and the package's tests, never the
shipped app:

- `FakeGameServer` is the fake game a test connects the real engine to: `Engine/tests/fake_telnet.py` on 127.0.0.1,
  with its banner (telnet offers, ANSI and 256-colour text, a GA prompt) and its commands (`echo`, `flood`, `password`
  with ECHO, `naws` and `size`, `negotiation`, `gmcp`, `mssp`, `identify`, `mxp`, `map`, ...). On Linux and macOS it
  runs `python3` on a free port of its own, through fake_telnet.py's `serve()`, so a test chooses the banner and the
  maps' base. The iOS Simulator cannot start a program but shares the Mac's 127.0.0.1, so there it is the one the Mac
  started (`scripts/start-fake-game.sh`), whose port xcodebuild hands the test in `MUDLET_FAKE_GAME_PORT`:
  `App/Scripts/ci-test.sh` and CI start it. What a client sent stays in the server: a test asks with `negotiation`
  and `size`.

  The fake game is Mudlet/android's `native/tests/fake_telnet.py`, and the copy here is never edited: a change, a new
  command among them, goes to Android first, and comes here unchanged with the Android commit `docs/parity.md` pins:
  `scripts/check-fake-game.py`, in `core.yml`, fails on any difference, with the command that refreshes the copy.
  One server serves both apps' tests, so a test written against one reads the same against the other.

- `FakeEngineControl` keeps profiles in memory and opens each as a `FakeEngine`, telling its `IEngineHost` as the
  engine would: `profileOpened` with `starting`, then `loaded`, then a connect if asked. Opened again alongside, an
  open profile takes the passwords given (`passwordsGiven`) and tells `profilePasswordGiven`. Each game's engine
  starts with its `settings`, which `AppEngine.make()` fills with Mudlet's defaults so the settings take changes.
- `FakeEngine` plays a `FakeGame` to its frontend, synchronously: a greeting on `connectTo`, a login that hides input
  for the password, an answer to each command (echoed in Mudlet's command colour), lines into script windows, a
  button bar whose buttons send their names, links (`FakeLink`) whose tap and menu items send commands, as MXP's
  `<send>` does, and a game that closes the connection. `FakeGame.demo` has one of each.
  What it does not model throws an `EngineRefusal` naming the call.
- `FakeText` builds a line and its `ColorRun`s from coloured parts.
- `RecordingFrontend` and `RecordingEngineHost` keep every call for a test to read back.

## The engine

`Engine/` is Mudlet's own core, libmudlet, behind the same boundary as on Android: `Engine/api/` (`IEngine`,
`IFrontend`, `IEngineControl`, `IEngineHost`) and the engine host in `Engine/host/`, which runs libmudlet's
`THeadlessSession`s for the profiles. `api/` and the host's `MudletEngine`, `MudletProfile`, `ProfileStore`,
`SessionStore` and `MapPng` are Mudlet/android's `native/api/` and `native/enginehost/`, copied at the commit in
`Engine/SOURCE`, with what iOS changes behind `#ifdef Q_OS_IOS`. Android's `SocketBridge`, `ControlBridge`, `LineJson`
and the engine's `main()` are left out: there is no second process to talk to, so no socket and no JSON. libmudlet
itself is built by `scripts/build-libmudlet.sh` ("Building the engine" in `CONTRIBUTING.md`).

### The engine's thread

iOS gives an app one process, and UIKit (SwiftUI with it) its main thread, whose run loop UIKit runs. The engine runs
in that process on a thread of its own, `EngineThread`:

- The thread makes a `QGuiApplication` with the `offscreen` platform (`-platform offscreen`) and runs its event loop
  with `exec()`. The engine's sockets, timers, Lua and saves all run there. UIKit's main thread never runs Qt, so a
  script busy for a second stalls the game's text, not the app's scrolling or typing, as the engine's process does
  on Android.
- Work goes to the engine with `EngineThread::post()` (queued, in order) or `call()` (waits for it to return). Every
  `IEngineControl` and `IEngine` call is made on Qt's thread, and every `IEngineHost` and `IFrontend` call arrives on
  it.
- Destroying the `EngineThread` quits the event loop, then destroys what it set up, the `MudletEngine`, on Qt's thread,
  which saves the open profiles, running an event loop of its own, before the `QGuiApplication` goes.

`Engine/tests/` proves it: `EngineSmoke.app` is a UIKit app whose main thread runs UIKit's run loop while the engine,
on its own thread, opens a profile against Mudlet/android's fake game (`fake_telnet.py`), shows its coloured banner,
sends a command and closes; a timer on the main run loop must tick throughout. It then opens a second profile over TLS
to the fake game on another port, whose certificate `run_engine_smoke.py` makes self-signed with `openssl`, and the
engine must refuse it as Mudlet's GUI does, with Mudlet's alert and the reason "self-signed" in its console and none of
the game's text, while the game sees the handshake fail: only a working TLS backend gets that far. CI runs it on the
simulator (`engine.yml`); the same test runs as a plain program on Linux. Both fail when the engine is broken: with
`MudletProfile::send()` sending nothing, the game's answer never comes and the run fails; with no TLS backend, Mudlet
says "TLS initialization failed" instead and no handshake is made.

Why not Qt on the main thread: Qt's iOS platform takes over the program's `main()` for its own `UIApplicationMain`
(`qt_main_wrapper`), which a SwiftUI app cannot give it, and serving UIKit's run loop from Qt without that platform
takes Qt's private `QEventDispatcherCoreFoundation`. And Lua on the main thread would stall the app with the game.

### Qt internals relied on

- **Qt's main thread is the first thread that makes Qt's thread data**, a `QObject` or anything that has one
  (`QThreadData::current()`), not the process's main thread. `EngineThread` must be the first: nothing in the app may
  make a `QObject` before it starts, or Qt takes UIKit's thread for its own and the application made on the engine's
  thread belongs to neither. Plain values (`QString`, `QList`) carry no thread data and are safe on any thread.
- **`QGuiApplication` off the process's main thread** works with a platform that needs no UIKit. Qt prints
  "WARNING: QApplication was not created in the main() thread." as it starts, and goes on: the warning is expected,
  not a fault. The `offscreen` platform brings
  Qt's generic Unix event dispatcher, whose `exec()` polls the engine's sockets and timers on whichever thread runs it.
- **Static plugins.** Qt for iOS is static, so `EngineThread.cpp` imports the platform with
  `Q_IMPORT_PLUGIN(QOffscreenIntegrationPlugin)`, as an Xcode app links the engine without Qt's CMake to import it.
  A program CMake links (`mudlet_engine_target()` in `Engine/CMakeLists.txt`) sets `qt_no_entrypoint` and
  `QT_DEFAULT_PLUGINS 0`: otherwise Qt's CMake links its iOS platform and `Qt6::EntryPointPrivate`, whose
  `-Wl,-e,_qt_main_wrapper` takes the program's `main()` for Qt's own `UIApplicationMain`. `scripts/build-engine.sh`
  fails if `EngineSmoke.app` carries Qt's iOS platform.
  The engine imports the others it uses the same way, each of which that part of Qt finds no backend without: TLS
  (`QSecureTransportBackend`), sound (`QFFmpegMediaPlugin`), scripts' speech (`QTextToSpeechDarwinPlugin`) and
  labels' JPEG, GIF and SVG images. `scripts/build-engine.sh` fails if the smoke test app lacks one.
- **TLS** is Qt for iOS's Secure Transport backend (`plugins/tls`), built into Qt; Android needs OpenSSL as Qt for
  Android has none.

### The bridge

The Swift app reaches the engine through `Engine/bridge/MudletBridge.h`, plain C++ with the standard library and no
Qt, which Swift imports with its C++ interoperability as the module `MudletBridge` (`bridge/module.modulemap`). Its
`mudlet_bridge::start()` starts the engine on its `EngineThread`; each call after it names the engine, and the open
profile where it is a session's, and returns once the engine's thread has made it. A refusal is native/api's: a string,
empty once done. What the engine tells the app comes as `mudlet_bridge::Event`s to one sink, in order, on the engine's
thread.

`Engine/Swift` is the Swift package over it: `LiveEngineControl` is MudletCore's `IEngineControl`, and the
`LiveEngine` it hands `IEngineHost.profileOpened` is its `IEngine`.

- **Calls** wait on the main actor for the engine's thread, as each of the protocol's calls returns what it did, and
  stall the app for as long as the engine takes, or is busy with another. So a connect opens its profile with
  `openProfile(answered:)` (the bridge's `openProfileLater`), which waits for nothing: the engine loads a profile
  within its open, and a first load installs Mudlet's default packages, seconds on a fast device and over a minute on
  CI's simulator. `AppEngine` shows the game as connecting meanwhile, and its screen once the `answered` event
  says the load is over, reading the profile list only then: the game's screen and the list both call the engine,
  which would wait for the load. `setFront` waits for nothing either, as it answers nothing. The engine's thread is
  still busy with the load, so any other call meanwhile waits for it, or for the load's next turn of Qt's event loop:
  the list and the switcher show and scroll, but another game's screen, a close or an Open offline waits. A switch by a
  swipe or a key goes past a game still loading (`AppEngine.loadingGames`).
- **Events** are copied into Swift values on the engine's thread (`BridgedEvent`), then queued to the main actor, which
  makes the `IEngineHost` and `IFrontend` calls, so they keep the engine's order. The engine's thread does not wait for
  them.
- **Host requests** are the `IEngineHost` calls a script waits on: `clipboardText()`, `openWebPage()` and
  `speakForScripts()`, and `setClipboardText()`, which waits for nothing but keeps its place before them. The
  engine's thread queues each in `HostRequests`, tells the sink (a `hostRequest` event), and waits in a `QEventLoop`
  of its own, so Qt goes on serving the engine meanwhile, as desktop's file dialog does: the answer may call into the
  engine (an app's host that reads `profiles()` to answer), which that loop runs. The app's thread, the one that
  called `start()`, answers through the `HostServer` given to `start()`, in order: at `serveHost()`, which
  `LiveEngineControl` calls at the event, and also while it waits in any call into the engine. The second is what
  keeps the two from deadlocking: a call of the main actor's can run a script that asks (`send()` running an alias
  that reads the clipboard), and that call's wait would otherwise hold the main actor from the event until the
  script's own wait gave up. So a bridge call from the app's thread posts its work to the engine's thread and waits
  on a condition variable that a host request also wakes, not on `EngineThread::call()`'s blocking connection.
  A request nothing has taken up in 10 seconds gets the answer for none (an empty clipboard, no page, the engine's own
  text to speech); one being answered is waited for as long as it takes.
  Once `stop()` begins, requests get the answer for none at once, and the application's quit ends any wait.
- **A script's file dialog** (`invokeFileDialog()`) is a request the app answers later, as Android's
  `EngineClient.filePick` and `answerFilePick`: iOS presents a document picker only once the main thread is free again.
  The engine's thread tells the sink (a `filePick` event, with an id, which `IEngineHost.filePick` gets) and waits in a
  `QEventLoop` of its own, with no time limit, so the game runs on while the player chooses, until `answerFilePick()`
  gives that id's path (empty for a cancel), from any thread. A newer pick replaces the one waiting, whose script gets
  an empty path once the newer's returns, as its wait is the loop the newer runs in; an answer for an id no longer
  waiting is ignored; `stop()` ends the wait with an empty path. A pick that ends so, unanswered, is told with a
  `filePickEnded` event (`IEngineHost.filePickEnded`), for the app to take down a picker shown for it: the replaced
  one's ahead of the newer's `filePick`; a stopped one's reaches the sink (`EngineSmoke` checks it), but
  `LiveEngineControl.stop()` drops it, as every event after the stop, so the app takes down any picker itself as it
  stops the engine (`LiveEngineSmoke` checks the host hears nothing of it). A close of the profile
  while its script waits is refused, as while any script of it runs, so the script's Lua state outlives the wait
  (`EngineSmoke` and `LiveEngineSmoke` ask for one and check it). A pick a script asks for during a call the app's
  thread waits in (an alias that `send()` runs) holds that call until answered, so while it waits the bridge hands the
  app's thread `awaitFilePick` requests, at which `LiveEngineControl` delivers the queued `filePick` and `filePickEnded`
  itself, and runs the main run loop once: the picker shows and answers as from a modal dialog. It runs from inside
  whatever main-actor code made the call, so the main queue may be the one waiting: the picker's answer must come from
  its own callback, not a `Task` or a block on the main queue, which would wait for the call, and so for good.
  `LiveEngineControl` logs a call that has waited 30 seconds for a pick, and again every 30. The other events queued
  stay queued, in order, until the call returns: that code may be the handling of one of them (a `profileOpened` whose
  frontend is not yet kept), and those after it would find no frontend or run out of order.
- **Stopping from inside a call.** The app may call `stop()` from inside a bridge call of its own: from the run loop
  `awaitFilePick` runs. The engine's thread may then be waiting in that call, and the call still reads the engine as it
  unwinds, so `stop()` only marks the stop, and the outermost call or answer still under way stops the engine as it
  returns (`Busy` in `MudletBridge.cpp`). An engine started before then would be a second Qt application, so `start()`
  gives none, and `stop()`'s `stopped` callback tells when another may start: a `LiveEngineControl` made meanwhile
  starts then, on the main queue once that call has returned, and tells its host `profilesChanged()` (`isRunning` says
  whether it has). `LiveEngineSmoke` stops from the picker while a call awaits its pick.
- **What it carries:** all of `IEngine`, `IFrontend`, `IEngineHost` and `IEngineControl`. A session call names its
  open profile, or none for `defaultSession()`, which the bridge asks the engine for at each call, as the role passes
  from profile to profile as they open and close. A `QVariantMap` (settings, a script item's fields) crosses as a flat
  list of nodes, each naming its parent's index as a bar's buttons do, and becomes `[String: Variant]`; a PNG (a map's
  frame, an image) as bytes, becoming `Data`.
- **Map files** load and save without the app waiting, as a large map takes seconds: the bridge's `loadMapFile()` and
  `saveMapFile()` post the work to the engine's thread, and an `answered` event follows the last of the
  `IFrontend.mapFile` frames that tell how it goes. `cancelMapFile()` marks the file to stop from any thread, and the
  engine's thread reads the mark between the steps of a load or save (`cancelAsked`), as Mudlet serves nothing else on
  that thread meanwhile. So does a `stop()`. Any other call would wait until the file is done, and hold the main
  thread and Cancel with it. So a window over each of the app's shows the file's progress and Cancel and takes
  every touch and key meanwhile, as desktop's dialog does (`MapFileWindow`). The engine gets the file only once that
  window is up (`MapFileRun`'s `onceShown`), so that a touch or a field's change it interrupts ends while the engine still
  answers. What the app asks by itself, as a frame comes, a window changes size, a notification or a link opens a game,
  goes through `IEngine.whenFree`, or `untilFree` after a pause, which keep it until the file is done. `setAppState`
  waits for nothing, as `setFront`. What is left waits: going to the background, which saves the profiles, and giving an
  open game its password.
- **C++ interoperability** is on for `MudletEngine`, and so must be for what imports it: Swift records in a module the
  C++ modules it was built with, though `MudletEngine` imports them `internal`. In Xcode that is the target's "C++ and
  Objective-C Interoperability" set to C++ (`SWIFT_OBJC_INTEROP_MODE = objcxx`).

The package takes the engine as `MudletEngineCore.xcframework`, a binary target: per platform one static library of
everything the engine links but FFmpeg, merged by `scripts/merge-engine-lib.py` from the link of the smoke test app,
with `MudletBridge.h`; `scripts/make-xcframework.py` puts the device's and the simulators' together, the arm64 and
x86_64 simulators' as one universal slice, and the FFmpeg XCFrameworks the builds linked beside it, made the same way,
which the package takes as binary targets of their own ("Sound"). Qt's resource initialisers for its GUI's shaders and
PDF writer and Qt Multimedia's video shaders are left out of it, as loose objects a static library cannot carry: the
engine draws with the raster paint engine and shows no video, so none is read. `Package.swift` lists the system
frameworks and libraries the engine's link needs, and FFmpeg's XCFrameworks, which `scripts/check-package-links.py`
holds to the XCFramework's `link.json`. `scripts/fetch-engine.sh` fetches CI's ("The app").

Which Mudlet the engine is goes with it as `MudletEngineInfo.plist`: `MudletVersion`, the version as desktop Mudlet
shows it (its `APP_VERSION` and the build's `APP_BUILD`, `5.1.0-dev-6c9a182`), and `MudletCommit`, the Mudlet commit
built. `scripts/write-engine-info.py`, run by `scripts/build-libmudlet.sh`, writes it into libmudlet's `<out>`;
`merge-engine-lib.py` copies it from the `LIBMUDLET_DIR` the engine was built against, and `make-xcframework.py` puts
it beside the XCFramework once the device's and the simulator's agree, where CI's package job uploads it in the
`mudlet-engine-xcframework` artifact; for an XCFramework made in `Engine/Swift`, the engine the app builds against, it
replaces `Engine/Info`'s too, as `fetch-engine.sh` does for CI's, so that one never names another engine's Mudlet. The
app bundles it from `Engine/Info` (`project.yml`, an optional folder, so a build without it still works), and
MudletCore's `EngineInfo.bundled` reads it, both strings empty without it.

`Engine/tests/EngineSmoke` drives the engine through the bridge alone, built without Qt's headers, which shows the
header needs none; `Engine/Swift/Tests/MudletEngineTests/LiveEngineSmoke.swift` makes the same checks through
`LiveEngineControl` on the main actor, and presses a key a script bound, follows a link it echoed, sees the button bar
it made, reads the device the profile started on, makes a mini console, label, command line, text box and user window
and uses each as the app would, makes a trigger the game's next line fires, changes settings and reads them back, sees a
script's error reach the error console and its global among the variables, makes a map through Lua that it finds, draws
in both maps, walks, edits, saves, loads (with scripts that ask for a file or the clipboard as it loads, and stopping the
load) and deletes, and the map the
game offers, which it fails to download, each reaching the game or the frontend. Its scripts read and set the app's
clipboard, from a call of the app's and from a timer, with an answer that itself calls into the engine; pick a file,
also as the profile opens, before the host has given its frontend, answered later or inside `filePick` itself; open a
page and speak through the app; and it records a replay and plays it, reads an image and drops a URL on the main
console. CI's `package` job runs the second on the simulator (`LiveEngineTests`); on Linux both run against a host build
(`docs/ai-instructions.md`, Commands).

`EngineSmoke` writes its report to a file in its data, which `run_engine_smoke.py` reads: what `xcrun simctl launch
--console` gives of an app's output can lack its end. In main's run 51373507494, on the arm64 simulator, the report
ended at the engine's last save, though the app had exited by itself with status 0, which it does only once all has
passed, and left no crash report. Run 51116982690, on the x86_64 one, likely ended the same way: its report stopped
short with no failed check, and it was long taken for a crash. Looking for that crash found nothing: the step repeated
some 2,200 times under AddressSanitizer and 4,200 under gdb on Linux, 80 times on an Intel Mac's simulator
(51175172986), and ThreadSanitizer on Linux (51133884153).

### Restoring the session

The engine restores the session as on Android (Mudlet/android's `docs/architecture.md`, "Restoring the session"),
with `MudletEngine` and `SessionStore` unchanged; only what kills the engine differs. iOS suspends an app a few
seconds after it leaves the screen, and then may kill it with no warning. The engine is in the app's process, so it
dies with the app.

- **What is kept.** `engine-session.json` names each open profile, the game it last connected to, whether the
  connection is wanted, and the front one (`setFront`). The engine rewrites it on each change, so it is up to date at
  a kill with no call from the app. Passwords are never kept: a restored profile opens with `passwordGiven` false,
  and the app gives it the one it stores with `openProfile(alongside: true, connect: false)`, from
  `AppEngine.profileOpened`, as it does any profile it did not open itself. Should the engine close that run before
  the passwords reach it, the engine opens a new run with them, which it tells after the old run's `profileClosed` with
  no `profilePasswordGiven` before it; the app closes that run again, unless a connect has asked for the game since.
- **When.** The next `mudlet_bridge::start()` (`LiveEngineControl.start(host:)`) after a kill: the front profile loads
  at once, opened with `profileOpened` and state `restoring`, and reconnects if its connection was wanted; the others
  follow 2 s apart. `restorePending()` is true until the last of them has begun, so with one profile it may already be
  false when `start()` returns: `profileOpened` is what to wait for. Status `restore` (an `engineStatus`) says how it
  went.
- **Not after an orderly stop.** `mudlet_bridge::stop()` (`LiveEngineControl.stop()`, or its release) destroys the
  `MudletEngine`, whose destructor removes `engine-session.json` before it closes the profiles, so a kill during the
  stop's save restores nothing either. The bridge writes no `engine-stopped` marker: Android's app writes it because
  its process can end before the engine's destructor runs, which cannot happen here. The app should stop the engine
  only when the player asks for it, and not from `applicationWillTerminate`: iOS kills a suspended app without
  calling it, so a stop there would make one way of ending the app forget the session and the other not.
- **Leaving and coming back.** On `scenePhase` `.inactive` the app is to call `setAppState(active: false,
  minimized: false)`, which runs scripts' `sysApplicationFocusChangeEvent` and saves the profiles (`save()`); on
  `.background` `setAppState(active: false, minimized: true)`; on `.active` `setAppState(active: true, minimized:
  false)`. The save runs on the engine's thread and ends with `engineStatus` `save`; the app holds a background task
  (`UIApplication.beginBackgroundTask`) until then, or iOS may suspend it part-way. Each `save()`, and each leaving
  of the front, gets one `save` status, in the order asked, so the app can count its answers:
  - `saved` once the profiles are written: at once when no profile runs, loads or closes, unless a close since the
    last answer did not save; after a load ends; or once the closing ones, which save themselves, have closed.
  - `not saved: ` and why, the profiles still running being written all the same; the reasons, joined by `; `:
    - a close that did not write its profile, since the last answer or while the save waited or ran;
    - a profile a script opened with `loadProfile()` that closed unsaved since the last answer;
    - the save's own error, or why it ended unanswered.
  - `not saved: closing`, as the engine stops, for one still waiting, followed by the closes that did not write
    their profile, each after `; `.

  One asked while a save runs is answered after that one, by a save that follows it, as the running save may have
  written a profile before a change made since; the calls asked during one save share the next. A load that never
  ends leaves the saves waiting for it unanswered, as a profile stuck stopping does: neither has a deadline. A
  profile whose close failed can be named twice in one answer, for its close and in the save's own error, as
  Mudlet's `saveEach` lists it too. A close that failed while another profile loaded can be named again by a later
  answer, a profile's own close then as a script's, as the loading profile's session lists it too. The host must not
  call `save()` from within `engineStatus`, where the answers would come out of order; the Swift host, which hops to
  the main actor first, never does. A restore loads the profiles from what was last saved, so what a script changed
  after it is lost.

What iOS cannot do that Android does:

- **Keep the game connection in the background.** Android's engine is a foreground service that plays on with the
  screen off. iOS gives a backgrounded app about 30 s with a background task, then suspends it: no line arrives, no
  trigger or timer runs, and the connection is lost, to the game's timeout or to iOS taking back the socket. Keeping
  the app awake takes a background mode (VoIP, audio) that a MUD client does not qualify for.
- **Restart the engine by itself.** Android starts a killed engine again within a second, while the UI shows; on iOS
  the restore waits until the player opens the app again.
- **Reconnect after a suspension the app survives.** When the app is suspended but not killed, the engine sees the
  connection close as it resumes, as a loss: it stays connected only if the profile reconnects automatically
  (Mudlet's "Reconnect automatically"), as on Android after a lost connection. Only a kill brings the restore's
  reconnect. Each launch after such a kill counts towards the restore's crash-loop limit: the third within 10 minutes
  waits 30 s to reconnect, and a fourth restores nothing.

`Engine/tests/engine_restore_main.cpp` checks it through the bridge, in three runs that `run_engine_restore.py` makes
over one config dir against the fake game: a profile connected, then the process ended with `_Exit`, no stop; a new
engine that must report `restoring`, reconnect and get the game's answer, then stop in order; and one that must
restore nothing. It runs on Linux (`docs/ai-instructions.md`, Commands). The restore fails without
`engine-session.json`, and the last run fails when the destructor keeps it.

### Sound

Qt Multimedia plays the engine's sounds through Qt's FFmpeg backend (`QFFmpegMediaPlugin`), which `EngineThread`
imports, as Android does (Mudlet/android's "Sound: FFmpeg"): Ogg Vorbis, Opus, WebM and WMA, which games send, play as
there, besides MP3, AAC, WAV, AIFF and FLAC. Qt for iOS's own Darwin backend (`QDarwinMediaPlugin`, AVFoundation) plays
none of the first four, so it is not linked.

The engine smoke test plays a game's sound in Ogg Vorbis: the fake game sends MCMP's `Client.Media.Play` of
`Engine/tests/sounds/tone.ogg` (one second, looped), which `run_engine_smoke.py` serves over HTTP, and `EngineSmoke`
waits for Mudlet's `sysMediaStarted` twice. The first comes as Qt reports the player playing, which takes only the
file's headers; the second only once the first pass reached its end, which takes FFmpeg demuxing and decoding all of
it, into Mudlet's mixer (`TAudioMixer`, through a `QAudioBufferOutput`), which needs no sound device: on Linux, with
none, the output stays silent and the passes go on. Without the FFmpeg plugin, or with a file it cannot read, no second
pass starts and the test fails. The bridge's `sounds` event says only that a sound was asked for.

FFmpeg itself comes with Qt for iOS as five dynamic XCFrameworks in `lib/ffmpeg` (`libavcodec`, `libavformat`,
`libavutil`, `libswresample`, `libswscale`; 17 MB for a device), the only dynamic code the engine has. They have no
arm64 simulator slice: `scripts/build-qt-ios-simulator.sh` builds the same FFmpeg, with Qt's options, for the arm64
simulator's Qt, into the same place. Neither the
plugin's CMake package nor its `.prl` links them: Qt leaves that to the app (`qt_add_ios_ffmpeg_libraries()`), whose
embedding works with the Xcode generator alone. So:

- `Engine/CMakeLists.txt` links the slice of each for the build's platform into `mudlet_enginehost`, and
  `mudlet_engine_target()` copies them into an app's `Frameworks/` with an rpath to it; `scripts/build-engine.sh`
  signs each and fails if the smoke test app lacks one, does not load one, or has no such rpath.
- `scripts/merge-engine-lib.py` cannot merge a dynamic library: it copies each XCFramework the link takes a slice of
  into its `<out>` and lists it in `link.json` (`embedded_frameworks`), `scripts/make-xcframework.py` puts them beside
  `MudletEngineCore.xcframework`, and `Engine/Swift/Package.swift` takes each as a binary target of its own, which
  Xcode embeds in the app and signs with it. `scripts/check-package-links.py` holds the package to that list.

### The engine's files

The engine keeps, as on Android, under `QStandardPaths::AppDataLocation` in the app's container:
`mudlet/` (`MUDLET_CONFIG_DIR`: the profiles, `Mudlet.ini` and Mudlet's credential store in `credentials/`),
`engine-session.json` (`MUDLET_ENGINE_STATE`: what a restart brings back) and `engine-stopped`
(`MUDLET_ENGINE_STOPPED`). They are the player's data ("Stored names" in `docs/ai-instructions.md`). The app keeps
`on-this-device` beside them ("Backup and moving to a new phone").

Mudlet's Hunspell reads its dictionary from the app's own files: `App/Resources/Dictionaries`, a folder in the bundle,
which `MudletEngine` names to Mudlet (`THeadlessSession::setDictionaryFolder`), or `MUDLET_DICTIONARIES` where it is
set, as `Engine/tests/run_engine_smoke.py` does. It holds desktop's own `en_US.aff` and `en_US.dic`, copied unchanged
from Mudlet's `src/` so that scripts get desktop's answers, and `en_US` alone, the one a new profile uses: all of
Mudlet's are 45 MB. A profile set to another says at its start that its dictionary is missing, and Lua's
`spellCheckWord()` and `spellSuggestWord()` answer it `nil` and why.

## The script library's logic

`Packages/MudletCore/Sources/MudletCore/Scripts` is what the script editor, the Variables view and the error console
do apart from their screens, ported from Android's `ui/scripts/`, `ScriptItemsClient`, `VariablesClient` and
`ErrorConsoleClient` (Android's `docs/architecture.md`, "The script library" and "The error console"):

- `ScriptItem` is all of an item's fields as typed values: `ScriptItem(kind:fields:)` reads what `IEngine.scriptItem`
  gives, and `fields` is what `editScriptItem` saves, by THeadlessSession's names (Android's `docs/protocol.md`,
  `scriptItem`). A highlight's colours are `0xRRGGBB`, `#rrggbb` to the engine.
- `ScriptTree.swift` has the library's rules: what a row says (`rowStatus`), what is gone into as a folder
  (`holdsItems`), what can be added where (`ScriptAdds`: the buttons' top level and a package's folder take toolbars
  only, an item that is no folder takes nothing), where an item can move (`moveTargets`, `stepPosition`) and what keeps
  it where it is (`stays`, `inModule`), which part of a toolbar a button item is (`buttonPart`), the search over names
  and summaries joined with the engine's (`searchScripts`), and the item page's edits: patterns, colour patterns, Match
  all, a timer's four fields, the keys a binding takes.
- `LuaEditing` is the Lua field's edits: a new line indented as the one above it and a step deeper under one that
  opens a block, snippets, completing Mudlet's functions, and finding a line. Positions count UTF-16 units.
- `ScriptLibrary` keeps each kind's list, the items opened and the player's drafts of them. The engine answers each
  call at once, so there is nothing pending as on Android, where every request waits on the socket. Apply checks the
  Lua with `checkLua` and saves it whether or not it compiles, as the desktop's save does, and the problem shows
  until the code changes; Undo of an apply, and of a delete, which hides the item until `commitDelete`, are
  `ScriptNotice`s for the screen to offer one at a time.
- `LuaVariables` reads the Variables view's tables as they open, and `rows(query:)` lays them out. The engine gives a
  table's members all at once, so "Show more" pages them here, 500 at a time, as Android's engine does.
- `TriggerFromLine` makes a trigger's pattern from a line of the game's text, each word fixed, captured or optional:
  a substring or an exact match while every word is fixed, else a Perl regex of only what PCRE and ICU read alike,
  which `captures(_:)` tries here, as Mudlet will. `ScriptLibrary.addTrigger(name:pattern:)` makes it and saves its
  pattern at once, so it runs.
- `ErrorConsole` keeps the entries within the engine's caps, as the app's `IFrontend` passes on new ones, and counts the
  errors not yet seen for the library's badge. It drops a new one numbered no later than the newest it holds: the engine
  loads a profile just after `profileOpened`, so the console made then reads the load's errors before their
  `errorConsoleEntry` calls come, where Android's list and additions arrive in order on one stream. Whatever keeps one
  across the engine's restarts calls `attached(sameInstance:)` each time it attaches, as Android's `onAttached`: the
  console reads the engine afresh, and a new instance numbers its entries from 1 again, so it counts none of them as
  seen. The app needs none: the engine opening a profile, at its start or again after a restart, makes a new
  `GameSession`, whose console reads it afresh.

An item or a folder moves by "Move to…", last into a folder picked from a sheet, and by "Move Up" and "Move Down", past
the next item where it is, as Mudlet runs scripts and triggers in their order (`ScriptMoves.swift`, Android's
`ScriptMoves.kt`). The rules are Android's (its `docs/architecture.md`, "The script library"), and desktop's:

- A package's own folder moves as any other. A module's stays put, as the engine refuses it (`ScriptItemInfo.pinned`),
  and its page and its row's menu say why. It is the one folder not deleted here either.
- Mudlet's uninstall takes a package's folder at the top level only, so one moved into another folder stays, and an
  update adds a second copy. What changes in a module is kept only while the module is synced. The sheet says so.
- A step goes over an item deleted with its Undo offered, which the engine still counts, and over a module's folder, as
  Mudlet loads the modules after the profile's own items. One page lists folders after items, so there an item steps
  over items and a folder over folders.
- `ScriptLibrary.step` lists the items afresh first, where Android's does as the menu opens and has steps wait for the
  list after the last: here the engine answers at once.
- There is no drag, as on Android: a touch held opens the row's menu.

The screens are in `App/Sources/Scripts`, over those three models: `ScriptLibraryView` is the library in a navigation
stack of its own (the kinds, Variables and the error console, a search over every kind, each kind a folder at a time),
`ScriptItemView` an item's page (`ScriptKindFields`, a folder's too but for timers and keys, `LuaField`), with Apply in
its title bar, a back button that asks before a draft is lost and, in its menu and that question, Back to the game,
which keeps it, `TriggerFromLineView` a trigger made from a line of the game (a button for each word, `WrappingLayout`
laying them out in rows), and `ScriptNoticeBar` the notices with their Undo, read out by VoiceOver. The Lua field's
completions come from `LuaFunctions.json`, Android's copy of Mudlet's `lua-function-list.json`. `GameSession` keeps the
three models for its profile, and passes on the error console's entries, so they and the count of errors not seen are
kept while the library is closed. An error that names a line of an item's Lua opens the item with the cursor there
(`ScriptRoute.lua`), where Android's opens the item and desktop's console is text alone. The game screen presents the library over the whole screen, as Android's, from its
title bar's Scripts button, before the map's, and from the Game menu's Scripts item with Command-E, desktop Mudlet's key
on macOS. A line's Make a trigger from this line opens the library with the trigger page over it
(`ScriptRoute.triggerFromLine`, holding the game's lines as they were then), and Make puts the trigger's page in its
place, as Android's does; Back from either page is the library, where Android's is the game, as the library is one cover
here.

On an iPad, where the window is wide (regular width and height), an item's page, Variables and the error console open
beside the library rather than over it, as Android's `ListDetail`, though not the page that makes a trigger from a line,
with "Pick an item to edit it." until one is, and the row of the one open marked and read as selected (`ScriptLink`,
`ScriptsBeside.swift`). A page open stays where it is as the window is resized, as moving it would lose what was done in
it; the layout follows once none is. The pages open are one path (`[ScriptRoute]`) in both: the folders gone into are
the library's (`inLibrary`), the rest what is beside it (`besideLibrary`), in a stack of its own, so that a page's Back
and Discard close it as they do over the library. A delete closes the pages of what it takes at once, its list among
them, and picking One page closes them all, or unfolds the item in the list. One page keeps the whole width, as its
items unfold in the list.

`Scripts/Windows` is the script windows' logic the game screen draws them by, from Android's `:protocol`
`ScriptWindows.kt`, `Gauge.kt`, `LabelLink.kt` and `PackageUi.kt`: `ScriptWindows` holds what `IFrontend.windows` and
`mainArea` last gave, whole each time, with an MXP frame's tab title, a console's command line and the Geyser gauges
among the labels (`Gauge`, read from its labels' sizes for VoiceOver where Mudlet gives no accessible value).
`LabelLink` says who follows a label's link: the browser for a web link, else the engine.
`drawn(shownAnyway:largeWindow:)` leaves out the windows and borders of packages that do not declare an interface
fitting a phone (Android's `docs/architecture.md`, "Packages' interfaces on a phone"), which scripts still see as drawn;
`compactMainWindow` is Mudlet's size class that decides it, and `offersShowAnyway` the installed packages the package
manager gives a switch that shows their interface anyway, as Android's `PackagesScreen`: one that declares no such fit,
while a window or border of its is left out, or once the player shows it anyway. `WindowLayout.of(_:_:)` places the
console and the windows in the game area's points (Android's `WindowLayout.kt`): fitted, the main window's area scaled
as on the desktop, docks beside it; stacked, the top and bottom borders above and below a console as wide as the screen
and the sides' consoles and maps as pages; with what to tell Mudlet (`mainWindowSize`, `placements`, `device`) as though
every window were drawn. `CharWidth` narrows Mudlet's character width down from the grids `mainArea` gives, which sets
the scale. Unlike Android's, a scroll box's content is not capped: SwiftUI has no limit like Compose's `Constraints`;
and two fixes are here ahead of Android's: stacked, Mudlet's main window is the area in landscape whichever way it is
turned, where Android's swaps its sides; and a mapper a package made stays though its package declares no fit for a
phone, as the frame holding it does, unless it is the starter UI's, standing aside. `paneHeader` is the pane's title
row, a header tall whatever is below it, naming `openPage`. `ConsoleFollow` is whether a console's view follows its new
rows (Android's `ScriptWindowsArea`): a scroll the player starts stops it, and where the scroll ends decides whether it
starts again; a script's scroll back stops it until the script scrolls to the end. A mouse wheel's turn is the player's
scroll too (`wheelTurned`): it moves the view by desktop's rows, and follows again once it reaches the end, which the
view tells by its points, as a row wider than the view wraps. A script's scrolls the engine does not report as a change
of `scrolledBackTo`, as one to the end of a console the player scrolled back, or a clear, leave the view where it is, as
on Android. The view keys each row by its number in the console (`WindowText.rowIDs`), so the newest row's id changes
with each new row though the rows sent are capped, and shows a script's scroll back with its row at the bottom, as
desktop does; one older than the rows sent shows nothing more, as on Android. A view scrolled back keeps its top row as
rows come and go, and as Mudlet numbers them anew when it trims its oldest lines (`rowKept(atTop:from:)`). Any change of
the row a script scrolled back to is a scroll of the script's (`scriptScrolled(from:to:)`), as on Android: the engine
reports neither a trim nor a script's scroll as such, and a trim moves that row with the rows sent, so the view goes
back to the same row, also when the player had scrolled from it. A window moving between the game area and the pane is
drawn anew, following, as on Android.
`ScriptWindowsSession` is the game screen's model of them (Android's `ScriptWindowsClient`): the app's `IFrontend`
passes on `windows`, `windowText`, `mainArea`, `windowCommandLine`, `buttonBars`, `commands` and `keyBindings`, and the
screen calls it for what the player does: the main window's size and device and the user windows' places, sent only when
they change; text boxes' typing, sent before anything that may run a script, and once the player leaves a box
(`textBoxEntered`, `textBoxLeft`), what it is to show: what the engine keeps of it, or what a script set while the
player was in it, else nothing, leaving what the player typed should the engine refuse it, to be sent again with the
next typing sent unless a script sets the box first (`pendingTyping`, which the box shows meanwhile); label links (the
browser for a web link); buttons and commands; images, kept for the labels that show them. The packages the player shows
anyway are kept for each profile by `PackageInterfacePreferences`, and the sizes the player pinched its consoles to by
`zooms` (`ConsoleZooms`), which each console's reported size goes through as the windows come, and which runs its
`setFontSize()` through `IEngine.runLua`, told whether it reached the engine.

The game screen hosts them as Android's `GameScreen` does. `GameSession` owns the profile's `ScriptWindowsSession` and
passes those calls on to it. `ScriptWindowsArea` (`App/Sources/ScriptWindows`) is the game area: the button bars round
it (`ButtonBarsView`), and in what they leave the console, placed by `WindowLayout` with the windows round and over it
(`ScriptWindowsView`), the movement pad and the map's notices over them at the console's place, and along the bottom,
while there are pages, the window switcher's row, whose tab opens a page in the pane over the console and closes it
again. It lays out fitted from 600 points wide (`LayoutMode.auto`) or while the main area is adaptive, at the width of a
character of the console's font at the player's text size, and gives the session the main window's size and device (a
fine pointer that hovers while `GCMouse` finds a mouse or trackpad) and the user windows' places, laid out with every
window drawn. In a right-to-left language the area is mirrored, windows and map corner alike, as Android's is, while
scripts are told their places from the left. VoiceOver reads the console, then the windows, then the bars, as TalkBack
does on Android. What the windows, bars and borders draw round or over the console goes to `GameMapLayers`
(`WindowsOverConsole`), whose map in the console's corner keeps clear of it, and which, while a script's mapper window
is drawn (`ScriptMapperDrawn`), is in neither the corner nor behind the text; one shown, drawn or waiting as a page,
keeps it from beside the text, as on Android, so the area is wide enough to dock it. A label's web link opens in the app
the system gives it to; a `prompt:` link gives the input line the focus (`GameInputArea`). The packages' commands are
the title bar's Extensions menu (`CommandsMenu`), before the map's button, as on Android. A script's console
(`ConsoleWindowView`) is sized by a two-finger pinch, drawn at the size reached until the engine reports the size it
set, and by VoiceOver's actions on it and on each of its rows, Larger text, Smaller text and, once the player chose a
size, Reset text size; a two-finger double tap resets it too, as on Android. The main window's size a profile with no
windows would have there, and its device, are kept for the next game opened (`StartSizesPlace`).

`Scripts/Packages` is the package manager's logic (Android's `PackagesClient`, `PackageRepositoryClient` and
`data/PackageRepository.kt`): `PackageManager` lists, installs (a file, or a repository download replacing the
installed one) and removes the profile's packages over `IEngine`, the app's `IFrontend` passing on `packagesChanged`
and `packageInstalled`; `PackageRepositoryBrowser` reads Mudlet's repository index `mpkg.packages.json` from the
profile's folder, where desktop and the mpkg package keep it, downloads it when there is none or on Refresh, and keeps
a download only when it is a JSON object with a `packages` array. An installed package is the repository's when its
name and author match, as desktop's `matchesRepositoryPackage`, and has an update when the repository's version is
later as `QVersionNumber` compares them. `PackageRepository.https` fetches over HTTPS only from
`raw.githubusercontent.com` and `github.com`, each redirect checked before it is followed, with no cache or cookies,
the User-Agent `Mudlet` and `Accept-Language: *`, within desktop's timeouts and a size cap; tests give the browser a
fake fetch, so they never reach GitHub. The app's `PackagesView` (`App/Sources/Packages`) draws them, and, given the
profile's `ScriptWindowsSession`, that switch under each installed package `offersShowAnyway` names. The game menu's
"Packages of …" opens it over the whole screen, as Android's game menu opens its own screen, for the game in front.
Each `GameSession` keeps its profile's `PackageManager` and `PackageRepositoryBrowser`, the index in the profile's
folder under the engine's `profiles`, passes its `IFrontend`'s `packagesChanged` and `packageInstalled` on to the
manager, and gives it `finished` as `PackageRepository.removeDownload` in `GameSession.packageDownloads`, the caches'
`packages` as Android's, which the view's and the browser's `downloads` name: picked files are copied into it
(`PackageRepository.copyIn`) and repository packages downloaded to it, each in a folder of its own. The fake engine's
games, the UI tests' and the previews', are given `AppEngine.noRepository`, which refuses every request, so the
repository shows as not available there. Android gives the package manager no key, and neither does the app's Game
menu.

`PackageRepository.found`, run over the whole index at each letter typed into a search, and the sort by
`PackageRepository.ordered` take as long as the packages are many, and the search as long as it and the fields are
long, not the two multiplied: `PackageRepositoryTests` holds each to under 24 times the time for 8 times the input, as
the labels' tests below. On a Linux x86_64 runner (Swift 6.1, a 2.1 GHz Xeon), built for release, a search takes
0.8 µs a package (7 ms for 8,192) and the sort 2.6 µs (22 ms for 8,192); the tests' debug build, 22 and 10 µs. Android
gives no figures for its own.

`MudletCoreTesting`'s `FakeScripts` is a profile's items and variables for the fake engine: it adds, edits, switches,
moves, deletes and searches them as THeadlessSession does, as far as the library tells the difference, and
`luaCheck` says what `checkLua` finds.

## Qt and the oldest iOS

The app's deployment target is the highest of Xcode's floor and Qt's (`docs/ai-instructions.md`), and Qt's is the
higher. Each Qt's iOS page (`doc.qt.io/qt-6.<n>/ios.html`, "Supported Configurations") gives its floor:

| Qt | Oldest iOS | Devices that adds over iOS 18 | Open-source releases |
|---|---|---|---|
| 6.12, Android's | 18 | none | current |
| 6.10, 6.11 | 17 | none: iOS 17 and 18 run on the same iPhones (XS, XR and later) | 6.11.3 is the newest |
| 6.8 LTS, 6.9 | 16 | iPhone 8, 8 Plus and X | 6.8.3 is the last; later 6.8 releases are for Qt's commercial licensees |
| 6.5 LTS | 14 | more | none Mudlet can use: it needs Qt 6.8.2 or later (`find_package(Qt6 6.8.2)`) |

Every one of them builds its simulator libraries for x86_64 alone: the engine's arm64 simulator build is against Qt
built from source, by `scripts/build-qt-ios-simulator.sh`, which would move with Qt.

Would the engine build with an older Qt? Mudlet's `development` (6c9a182) with the patch carried in
`scripts/mudlet-patches/`, and the engine host and its smoke test from Mudlet/ios#13, built and passed against
Qt 6.8.3 on Linux, as they do against 6.12.0. Qt for iOS 6.8.3 itself has not been tried: what differs between Qt's
platforms, as its fonts and its TLS backend, would only show there. Mudlet's own CI builds the core with 6.11.3.

**What staying on Android's Qt 6.12 keeps:**

- One Qt for both apps: the same engine behaviour, text measuring included, and the patches in
  `scripts/mudlet-patches/`, copied from Android, tested against the Qt they run on. A difference between the apps is
  then the app's, never Qt's.
- Qt's fixes: 6.12 gets open-source patch releases, and the next Qt after it. 6.8.3 gets none any more; its fixes,
  TLS's among them, go to commercial licensees only.
- Mudlet's floor: Mudlet raises its minimum Qt over time, and 6.8.2 is already its lowest.
- Nothing ties the iOS engine to 6.12 by private API: Android's engine uses Qt's private API (`AndroidServiceSetup`),
  the iOS engine none, so a different Qt here costs no rewrite, only the build scripts' versions, the CI caches
  (keyed on the scripts, so rebuilt once) and the PCRE2 that Qt bundles (`scripts/build-mudlet-deps.sh`).

**What an older Qt would give:** Qt 6.10 or 6.11 gives no device that iOS 18 does not reach, only players who have
not updated. Qt 6.8.3 adds the iPhone 8, 8 Plus and X (2017), for a Qt with no more open-source fixes and a split
from Android's engine. The engine stays on 6.12 until the user decides otherwise.

## Notifications

`Packages/MudletCore/Sources/MudletCore/Profiles/GameNotices.swift` decides the "new game text" notifications, as
Android's `GameNotices` does: while the app is away, a game that asks for the player (Mudlet's "Notify on new data", a
script's `alert()`, the game's bell, each an `IFrontend.attention`) gets one notification, which then follows its
unread count, with its newest line only when the player allows game text on notifications; coming back takes them all
away. A script's `showNotification()` (`IFrontend.notify`) is a tell. `GameNotificationNames` has the categories,
Android's channels' ids, and the identifiers, which iOS keeps.

`App/Sources/Notifications/GameNotifications.swift` posts them through `UNUserNotificationCenter`, whose delegate it is
from launch (`AppDelegate`), so a tap that launches the app reaches the game it names (`opened`, which keeps a tap until
a screen sets it and its game is open, unless the app goes to the background or another tap comes first). A tell is
filed under its game (its thread and subtitle), and makes no sound while the app is active, as Android's is silent
there. One the script gave a time goes after it: it carries its deadline in its `userInfo`, as iOS may end the app
before then, and the delivered tells past theirs go as the app launches or comes back. A game's "new game text" is one
notification per game, replaced as its count changes, passive (no sound), and on a locked screen that hides previews
says only "New text in a game", never the game's text. It is made only while the app is in the background
(`GameAlerts`); one iOS delivers with the app in front goes to the list if the app is not active (Notification Center or
a call over it), and nowhere while it is, where the game screen shows the text. Taking a notification away takes it
whether or not iOS has delivered it yet, so a count the player has come back to never arrives after them. Android's
ongoing "Keeping 3 games connected" notification belongs to its foreground service, which iOS has none of
(`docs/divergences.md`).

`GameAlerts` (beside `GameNotices`) gives `GameNotices` what `OpenGames` counts each time a game gets a line or asks
for attention while unseen, as Android's engine tells its `EngineNotifications`; `AppEngine` makes it, with the
player's "game text in notifications" read from its `AppSettings`, and tells it of a game closing. `BackgroundSession`
tells it of the app's scene phase (away is the background, as `OpenGames` counts it) and tells `GameNotifications`
whether the app is active, from every window's phase together, as both are the app's. `RootView` is
`GameNotifications`'s `opened`: a tapped notification brings its game to the front, or waits for it to open, as on a
launch from the tap. What the start screen or the game has up over it closes (`putAwayForAGame`), as for a link in
another app. What holds something typed stays (`staysForAGame`): over the game, as a game's editor from the start
screen, or, where it is over a game's screen and could go with it, with the tapped game waiting until it is closed, or
the player goes to a game themselves. The form says so meanwhile, but for an alert, the line to a game on a PC and a
share sheet, in which a message may be under way. A game that has loaded meanwhile, or comes to the front in another
window, waits for it too. Once it is closed, what it was over closes too. The game's own questions stay up over it, and
the iOS screen that asks where to save a map. A game's `IFrontend.notify` is a tell under its name; the engine's own
(`controlFrontend`) one under none; both through the `GameNotificationPosting` `AppEngine` is given. As the app starts,
`RootView` explains why it would notify before iOS asks, as Android's `MainActivity` does, while iOS has not asked; Not
now keeps it from showing again on this phone (`notificationsDeclined`), but not on a new one.

With VoiceOver, being passive keeps a game's new text from waking a locked screen and speaking over the player's
silence, as Android's low-importance channel does; it waits in Notification Center, where VoiceOver reads its title,
count and line. A tell, which a script asks for, wakes the screen and is spoken. Opening a game from a notification
brings it to the front through `opened`, and nothing more: VoiceOver's focus moves into the game only once the game
screen moves it as a game comes to the front, which is the app's game screen's to do and not wired yet.

## Command suggestions

`MudletSuggest` is Android's `:suggest`, ported whole: what it ranks, how, and how the app's session around it loads,
learns, answers and saves are in Android's
[architecture.md, "Command suggestions"](https://github.com/Mudlet/android/blob/main/docs/architecture.md#command-suggestions),
which holds here too. The port keeps Android's behaviour where a player could see it:

- Positions and lengths count UTF-16 units, as Kotlin's strings do: `suggest(_:cursor:limit:)`'s cursor, a
  `Suggestion`'s cursor, the longest command (256). A SwiftUI text field's selection converts with
  `String.utf16`.
- Characters are classed as Kotlin's `Char` and Android's (ICU's) regular expressions class them (`TextUnits`), so a
  game line gives the same key and the same words on either. `ObserveLineTests` holds this to `NSRegularExpression`,
  which is ICU's.
- The saved files are Android's: the same names (`SuggestFile.forProfile`, `pinsForProfile`) and formats
  (`SuggestCodec`, `PinnedCommands`), so a profile's files can move between them. A file's history lines are in the
  order first sent, where Android's are in its hash map's; a reader takes them in any order.
- `SuggestionSession` and `PinnedCommands` run on a `Worker`, `QueueWorker` in the app (a serial dispatch queue), and
  call their listeners there; the app hops to the main actor itself. A store's `load` and `save` take and give the
  whole text, where Android's stream it.

## The console's text

`MudletCore/Console` holds what the app's console needs to draw the engine's lines, without SwiftUI:

- `ConsoleText.spans` turns a line's `ColorRun`s into `ConsoleSpan`s, each a UTF-16 range with its colours and style,
  as Android's `ui/AnsiText.kt` draws them: the ANSI palette with black lifted to dark grey, xterm's cube and greys
  (`ansiColor`), the console's own colours from status `consoleColors` (`ConsoleColors.of`) where a run sets none,
  text in the console's background colour lifted so it shows, concealed, and blinking text pulsing (`blinkOpacity`)
  or, with blinking off, italic, as on the desktop. Reverse and overline follow desktop's `TTextEdit` rather than
  Android's: reversed text in its background's colour keeps its colour, on white, or on black where that colour is
  light (`resolveRunColors`), except a run with no background of its own: the lift has already changed its colour, so
  it is swapped as usual; and an overlined span (SGR 53, until 55) has `overline`, for a line along the top in its
  foreground as drawn (`overlineColor`, `drawCustomDecorations`). SwiftUI's text has no overline, so the app's
  `ConsoleTextRenderer` draws it as desktop draws a link's by hand: 1 point thick, 1 point below the top of the
  line of text, across each overlined run; desktop draws other text's with its font's overline. The app makes an
  `AttributedString` of them, and draws its own lines, as a reconnect's, in `ConsoleText.markerColor`. A line pulses
  only while the game's "Blinking text" (`ProfileSettings.value(AppSetting.blinkText)`) is on and Reduce Motion is off
  (`ConsoleText.pulses`).
  `GameSession` owns the game's `ProfileSettings`: it gives a game added in the app the app's settings as its profile
  loads, and reads them again as the game screen shows and the connection changes. Closed captions for sounds and the
  echo of sent commands need nothing here: Mudlet writes them into the console itself (`TMedia::printClosedCaption`, the
  `showSentText` setting) as lines like any other, as on Android.
- `ConsoleCells.end` counts the grid cells of a row as the desktop's console does, wide characters and emoji as two,
  marks as none, by Swift's graphemes.
- `ConsoleZoom` keeps the text size the player pinched a script console to against the size its scripts set.
- `ConsoleZooms` is one profile's: the sizes kept across restarts under Android's stored names, each sent to the
  engine as `setFontSize()`, set back when a script changes it, and given back to the scripts on a reset.
- `ConsoleLine` is a main console line as `IFrontend.line` sends it, with its `lineId`; `LineUpdated` is what
  `IFrontend.lineUpdated` says of one. `LineUpdates.applyLineUpdates` puts each update in place of the line of its
  `lineId`, only among the lines of the engine instance in use, and a deleted line keeps its place, drawn as nothing,
  as each line's number is its place.
- `ScrollbackSearch` is the search of the main console's scrollback, as desktop's search box: `matchStarts` where a
  query is in a line, overlapping and case ignored, `matchedRanges` the stretches it matches, in whole characters
  and with none of what the game conceals, and `nextMatchingLine` the line found going up or down from the last one.
  `ConsoleText.marked` puts those stretches in the search's colours, black on yellow as desktop's.
- `LineSelection` is a selection of whole lines by their numbers, so it stays on its lines as new ones come.
  `copiedLines` joins them as desktop's copy does, a line feed between two and a deleted line left out, and gives
  nothing past `mostCopiedChars`; `selectionItems` is what its toolbar offers, `commandLineText` what "Put on command
  line" gives, and `selectedSpan`, `lineUnder` and `edgeScroll` place the toolbar and drag the handles.
- `ConsoleLinks` reads a line's links from its runs (`linkSpans`), names a link by its tool tip (`linkLabel`), and
  paints and blanks one as `IEngine.link` last said it looks (`linkRuns`, `concealed`), after `linksChanged`. What the
  game conceals, by a link or by the text's own attribute, is blanks to VoiceOver too, in a line read, in the new text
  it says and in a script's console, where TalkBack reads the attribute's.
- `ScrollThumb` is a console's scroll bar thumb: its place and size, how far a drag moves the rows, and whether it
  is white or black on the console's colour, as desktop picks.
- `ScrollbackBudget.maxLines` is the most lines a console keeps, from the device's memory, as on Android.
- `ScrollbackTrim` is how many of a game's lines the game screen keeps, as Android's `ProfileSession`: `maxLines` the
  game's Scrollback length (`ProfileSettings.screenLines`), from `ScrollbackBudget.least` up to
  `ScrollbackBudget.maxLines`, and all of that with "Use maximum lines possible"; `excess` the oldest to drop, none
  until `batch` more have come, as dropping them moves the rest of the array (below).
- `JumpSpot.jumpSpot` is where the jump to the newest line goes: the bottom end corner, else right above the
  movement pad, else the bottom start corner, else as high above the pad as it goes.
- They measure text in UTF-16 units, as `ColorRun` does, and compare case as Kotlin does, a unit at a time
  (`KotlinText`), so a search finds and a copy cuts what it does on Android.

### What a line costs

MudletCore parses no ANSI: the engine does, and sends runs (`ColorRun`), which `ConsoleText.spans` turns into what is
drawn. Measured on Linux (x86_64, Swift 6.1.2, a release build) with `ConsoleTimingTests.fightLine`, 89 UTF-16 units
in four runs, at 100,000 lines:

- Taking a line in: its `ConsoleLine` 0.35 µs, `ConsoleText.spans` 0.2-0.6 µs, `ConsoleLinks.linkSpans` 0.1 µs, and
  `ConsoleCells.end` of a row, by graphemes, 2.9 µs. None grows with the scrollback.
- Memory: about 460 bytes a line on the heap (`/proc/self/statm` over 100,000 lines): the 56-byte `ConsoleLine`, its
  text's storage and its runs', 48 bytes a `ColorRun`. `ScrollbackBudget.bytesPerLine`, Mudlet's estimate of the
  engine's line, is 1600; Android's UI keeps 2000 lines in about 0.5-1 MB, 250-500 bytes a line.
- `LineUpdates.applyLineUpdates` reads back from the newest line and stops once each update's line is found, as a
  script edits the lines it was just given: 2-4 µs an edit, where reading every line took 16 ms. An update for a line
  no longer held still reads back to `from`.
- A search compares units case-folded through a table of all 65,536 (`KotlinText.folded`, 128 KB, made in 4 ms on the
  first search), so 100,000 lines that do not match take 37-41 ms, about what reading their UTF-16 units takes, where
  asking Unicode each unit's case took 1.4 s; `matchingLines` 65-80 ms.
- Dropping the oldest of 100,000 `ConsoleLine`s from the front of a Swift array moves the rest: 0.24 ms a line. A
  console that keeps its lines in one array drops them in batches, as `GameSession` does (`ScrollbackTrim.batch`), or
  keeps them in a ring.

`ConsoleTimingTests` time the thread's own CPU, the fastest of five runs taken in turns, and hold the growth: 8 times
the lines in under 24 times the time; an edit of a new line in under 3 times the time with 8 times the scrollback (13
before); a search under 60 times reading the lines (170 before the table, 16-21 after, in the debug build the tests
run in; 2 in a release build). Android's figures, from its `docs/architecture.md`: the engine's CPU 2.65-4.05 µs a
line, and the UI's read of a line's frame 0.3-0.7 µs and 565 bytes.

## The game screen's rules

`MudletCore/Game` holds rules of the game's screen that need no engine:

- `CalloutRules` are desktop's rules for feature callouts (`TFeatureCallout.cpp`): one at a time, each once a
  session and at most two a session, at most five times in all, never again once the player engages with it. A
  `CalloutStore` the app gives keeps what the player did with each across sessions.
- `ScriptFiles` copies the file a script asked the player for into the game's folder: under its last path part, never
  over a file there (`map (2).dat`, as downloads are named), whole or not at all, and only into a folder within the
  app's own files.
- `ScriptWebPages` decides a script's openUrl() and openWebPage(), as Android's: only web and mail links, handed over
  with the scheme in lower case, only while the game's screen is in front (the app gives an opener then, and none
  otherwise), and one page each time the player comes back to the app, so a script in a loop opens one; the script gets
  false for the rest, as for a page the desktop could not open.

## Labels

`MudletCore/Labels` reads what scripts give labels and buttons as the desktop's Qt reads it: `LabelStyle.parse` a
label's, text box's or command line's style sheet into its `LabelFill`, border, `Edges`, font and alignment, with
`CssColor` for Qt's colours; `RichText.parse` a label's rich text into `Block`s of styled `Span`s, images and links,
whose `LabelLink` (`Scripts/Windows`) says who follows a tapped one; and `ButtonStyle.of` a bar's button from its own
sheet over its bar's, in a `ButtonState`, with its room and the colour its text reads in, and `ButtonStyle.barBorder`
the border a bar's own sheet draws, shrunk as a button's room is.

Scripts rewrite labels many times a second and some echo long HTML, so `LabelStyle.parse` and `RichText.parse` take as
long as what they read is long: their tests read input 8 times as long and hold the time to under 24 times, where a
square would be 64, by the least of five runs of the thread's own CPU time (`threadSeconds()`), a ratio as the
Simulator in CI is far slower than Linux. On a Linux x86_64 runner (Swift 6.1, a 2.1 GHz Xeon), built for release, rich
text reads at 0.21 ms a KB (Geyser's echo, repeated to 132 KB) and a gauge's 56 bytes in 9 µs; the tests' debug build
takes 1.1 ms a KB. Android gives no figures for its own.

`LabelReading.of` is what a screen reader is told of a label that is no gauge's, as Android's `ScriptLabel.kt` reads it:
a button, a progress bar (`LabelInfo.AccessibleValue.percent`), a named or live label, text with images or links, or
nothing for one with no button, value or name, not live, no link to follow, and only a colour, white space, or a picture
with no tool tip; a link stays, to be followed, but for a click-through label's. A picture of its own is read by its
tool tip, as desktop reads a `QLabel` showing one, where Android reads nothing, and a raster image or movie, drawn in
place of the text, leaves its text unread and its links not followed, as desktop's `QLabel` does, where Android still
reads them.
A click-through label is no button, as its click callback never runs on the desktop either.
`LiveRegion.announcement` is what a live label's new text announces, and `LiveRegion.interrupts` whether it cuts off
what VoiceOver is saying: an assertive one's does, a polite one's waits.
`LabelInfo.liveText` is the text a live label announces, none while a raster image or movie is drawn in its place.
`Gauge.links` are the links of a gauge's labels, which VoiceOver offers on the gauge, read as one element, and
`Gauge.clicked` the part a click on it goes to, where one takes clicks: its text label, shown and not click-through,
which covers it, else its front or back, whichever has a click callback, whatever its value.
`RichText.lines` are a label's lines as they are drawn, each its text between its images, each piece with its link's
place in `RichText.hrefs`, an image's link too.
`LabelInfo.raster` is the image or movie frame shown in place of a label's text, `LabelInfo.fontPx` the size of its
text, and `FontKind.of` the device's kind of font nearest to a family a script names.

The app's `App/Sources/ScriptWindows/LabelView.swift` draws a label as Qt's `QLabel` does at its scale: the colour
`setBackgroundColor()` gave it where its sheet draws no box, the sheet's fill or gradient, `background-image` tiled and
`border-image` stretched, border, radius, margin and padding, then its raster image at its own size, or its SVG fitted,
tinted, sheared and turned under its rich text, unwrapped, a line for each block in its alignment, with its images in
the line. A tapped link, or linked image, goes to `ScriptWindowsSession.followLabelLink`, and each link is a VoiceOver
action, but a click-through label's, which takes no touches. A label that takes clicks is a button that VoiceOver,
Full Keyboard Access, and Return or Space on a keyboard's focus click (`ScriptWindowsSession.click`: the pointer's
entering, press and release at its middle, as Android's TalkBack sends them, and no leaving, which would start the
closing of a Geyser nested menu the click opened), with an action for the right button. It takes the keyboard's focus
with a hardware keyboard only (`PadConditions`), as the map does: with none, SwiftUI gives a view that can take it the
focus as a menu opens over the game, and iOS puts its keyboard up, which takes the movement pad and its menu away.

A finger or a mouse on a label is sent to it as the desktop's label gets a mouse
(`App/Sources/ScriptWindows/LabelTouches.swift`, whose logic is MudletCore's `LabelTouch`, Android's `labelGestures`): a
tap is the left button's press and release, a second soon after a double click, a finger held still the right button,
with the label's tool tip, and a drag the left button held as it moves; a mouse's buttons are its own, and its hovering
an enter, moves and a leave. After a click the label's hover begins again only with a move on it, so the game area's
tells of one straight off it (`ScriptWindowsSession.mouseMoved`). In a scroll box that scrolls, a drag the box takes is
the box's, and the label hears nothing of it. A clickable label takes touches within 44 points about its middle, but not
over another window that takes them, so that each row of a menu of small labels keeps its own (`LabelTouchArea`; on
Android the later one takes them); any other label where it draws. The recognizer is a `UIGestureRecognizer` of the
app's own, as SwiftUI's gestures tell neither a mouse's button nor a scroll view's pan taking over; a link in the
label's text is followed by a tap all the same, not by a finger held on it.

Its text is sized in the script's pixels at the label's scale, not by Dynamic Type, as on Android: the script laid the
label out for that size. A live label's new text is announced, an assertive one's at once and a polite one's after
what VoiceOver is saying. Each label is drawn from its own `LabelInfo` (and a gauge's back label from its gauge's), in
an `Equatable` view, so that a change to another label parses and decodes nothing of it again; while an image it
asked for is missing (`ScriptWindowsSession.retryImages(for:)`), it alone draws again as the windows change, to ask
for it, as a `QLabel` asks for a missing image each time it paints, in each of an iPad's windows that shows it: which
labels draw again is decided as the windows change, not as one copy draws, from the last change at which any copy
missed one: a copy not drawn at that change, or gone from the windows and back, draws again at a later one, and every
copy draws once more after a change at which one missed what another found.

## Maps and button bars

- `MudletCore/Map` places and reads the map: `MapFit` where a map frame is drawn in a `PxRect` and which `MapPoint`
  of it a touch lands on, and the scale to ask the engine for; `ZoomNotches` a pinch as Mudlet's wheel notches;
  `MapBehindText` how strongly the map shows behind the console's text, so that text stays readable.
- It also holds the rest of the map's logic from Android, whose
  [architecture.md, "The map"](https://github.com/Mudlet/android/blob/main/docs/architecture.md#the-map) and the
  sections after it say what each is for: `MapMoves` (a drag or pinch shown at once and sent as `moveMap`, the room a
  tap is on, a room dragged by whole places), `MapCorner` (a small mapper grown in its corner with its panel, and the
  app's map in the console's corner), `MapPlacement` (the map in front, beside the text or away), `MapLayers` (which
  of the app's maps the game screen draws), `MapWheel`, `MapSecondTouch` (whether a touch is a tap's second),
  `RoomSearch`, `MapAutoDownload` and `TextBehindMap` (how strongly the console's text shows behind the map in front,
  and the frame's background cut out for it, from a `CGImage`'s bytes as `.abgr`). Sizes Android gives in dp are
  points here.
- `MapFileStaging` copies a map file the player picked into the caches' `map-files` folder under the app's own
  name (`map.dat`, `map.json` or `map.xml`, by its extension, else how it begins), at most 256 MiB, as the engine
  reads and writes only a whole path; a saved map is written there and moved out.
- `MapEditing` is what editing a room by touch needs of the ways (the compass of places and exits, a place's step)
  and what it sends: the details' one `editRoom` of what changed, a room moved or dragged by whole places.
- `MapMover` and `MapRooms` are one map's state for SwiftUI (`@Observable`, on the main actor), as Android's
  `MapMover` and `MapRooms` are for Compose: its moves, and the room shown, the search, the areas and the edits. The
  engine answers at once here, so where Android waits for an answer by its `id`, these take the call's return or its
  `EngineRefusal`, which they throw for the map to show, having closed what it leaves nothing to show for. A frame
  comes from inside the engine's call to `IFrontend`, so what `MapRooms.onFrame` asks the engine waits until that call
  has returned.
- The app's map (`App/Sources/Map/`): `AppMapModel` decodes each frame off the main thread (`MapPixels`: its tones,
  and while the text shows behind the map in front its background cut out, from a `CGContext`'s red-first bytes),
  `MapScreen` is the map in front, `MapBehindTextView` the map behind the text and `TextBehindMapStyle` the text
  behind the map, and `MapCornerView` the map in the console's corner, in points as `MapCorner.ofAppMap` places it.
  `GameMapLayers` puts them round the game screen's console as `MapLayers` in MudletCore decides from the three
  settings, the screen's width and `MapPlacement`: one map to read at a time, beside the text on the trailing side,
  in front of it (Escape, or the title bar's map button, sends it back), or else behind the text or in its corner;
  while neither the map in front nor the one beside asks for the map at its size, it asks at the console's, as
  Android's `BackgroundMap` does. As it comes in front the on-screen keyboard goes down, as Android's, and a hardware
  keyboard's keys are the map's. Closed by the player, and not by an iPad turned upright, it shows no room and follows
  the player again, as Android's (`AppMapModel.shows`). `MapToggleButton` is the title bar's map button. Hiding the
  map in the corner from its panel turns "Map in the corner" off and shows `MapCornerHiddenNotice` over the text:
  where to turn it on again, with Undo, as Android's snackbar, read out by VoiceOver, going by itself after 10 s but
  not while VoiceOver runs.
  `AppMapModel` with target `.mapper` is the mapper window's map, which `ScriptMapView` draws wherever it is placed
  (in a corner with its panel on request, as a page of the dock, or under its panel), asking the engine to draw it at
  the scale shown (`setMapScale`), its rooms laid out in points. `GameSession.mapperModel` is the profile's, fed
  the engine's mapper frames; the game screen gives it to the script windows as `\.scriptMapper`, and
  `ScriptMapperWindow` draws it for the windows' host, telling the model the window's size in pixels. A mapper with
  room beside it for its panel, outside the pane and any scroll box, goes in its corner of the game area, less the
  window switcher's row, grown when small and stopping short of the other windows, docks' title rows and frames' tab
  headers, and is drawn after them (`WindowLayout.mapperArea`, `mapperCorner` and `drawn(mapperCorner:)`,
  `ScriptMapperCorner`, as Android's `ScriptWindowsArea`); its panel shows from the button over the map's top corner,
  against the map, and Escape, VoiceOver's escape or a touch elsewhere puts it away, while a refusal, the exit waiting
  for its room and the room card stay over the map's bottom (docs/divergences.md, "A script's small mapper"). While
  the console's search or the app's map in front is up, Escape is theirs, and neither the panel nor the exit's Cancel
  takes it (`escapeTaken`); a mapper's page of the dock takes no key while the app's map is in front of it
  (`appMapInFront`). A mapper that is a page of the dock fills the pane under the map's own search and buttons, with no
  map files menu, transfers or offer, which are the app's map's, as on Android;
  any other is drawn where it is, under its panel.
- `MapDownloadState` and `MapFileRun` are the map's download and its map files for SwiftUI, as `AppMapClient`'s
  download and `MapFileClient` are on Android
  ([architecture.md, "Downloading the map" and "Map files"](https://github.com/Mudlet/android/blob/main/docs/architecture.md#downloading-the-map)):
  the offer, the progress, Cancel while Mudlet can stop it, and how it ended, kept until dismissed or the next, with
  a `seq` that tells one end from the next. A download's end is read out once, as it comes after the download was seen
  running; the first one heard is shown unread, and not at all if the map loaded. `downloadMap` is asked once until
  the engine next says anything (`asked`), so a second tap sends nothing, and its refusal shows as the map's others
  do. A map file loads or saves on the engine's thread while the app goes on: its progress moves the bar, Cancel
  (`cancelMapFile`) stops a JSON map at its next step, and the engine's answer ends it, after the end `mapFile` told.
  Meanwhile (`engineBusy`) a card with the same progress and Cancel holds the whole app (`MapFileWindow`), as the engine
  answers nothing else, and what the maps ask by themselves waits (`IEngine.whenFree`). Each profile stages its files in a folder of its
  own under the caches' `map-files`, so one's save empties none of another's. A picked file is staged in off the main
  thread (`MapFileRun.stage`) and deleted once loaded; a saved map waits in the caches (`saved`) until the player
  chooses where it goes, and is deleted if they choose nowhere or it cannot go there; one to share waits there
  (`shared`) while the share sheet is up, and until the next map file, as the app it went to may still read it.
- The map screen (`App/Sources/Map`) shows them as Android's does: with no map drawn and a map offered, its middle says
  so with "Download the map from <host>" (`MapOffer`), scrolling where it has no room; under the search, the download's
  and the map file's bars (`MapTransfers`), each with Mudlet's progress label or the app's own, a progress bar VoiceOver
  reads as "Map download" or "Map file progress", Cancel, then how it ended, a failure in red, with its own dismiss
  button; "Map downloaded" goes by itself 5 s after it shows. VoiceOver reads each end out as it comes
  (`MapTransferAnnouncements`), a failure too without interrupting what it is saying, where Android's interrupts
  TalkBack. The folder menu beside the zoom buttons (`MapFilesMenu`) loads a map through `.fileImporter` and saves one
  as Mudlet's format or JSON through `.fileMover`, so the app asks for no storage permission; it waits while one runs.
  Share saves it as Mudlet's format and opens the share sheet, which says how that went itself. `MapAutoDownloader`
  downloads the offered map by itself as `MapAutoDownload` decides, once in a profile's life: it asks `mapAreas` after
  the engine's `mapDownload` call has returned, starts the download through the bar's `MapDownloadState`, keeps the
  profile as decided in `UserDefaults` under `mapAutoDownload:` and its lowercased name (`MapAutoDownloadStore`, whose
  `forget` goes as the profile is deleted, `AppEngine.delete`), and has the game screen's `notice` of it, a refusal of
  `downloadMap` as its failure. The profile's `GameSession` holds one and gives it each `mapDownload`; the game screen
  shows its notice over the top of the text while the map is neither in front nor beside (`MapAutoDownloadNotice`),
  where Android's is at the bottom, which the pad over the text and the jump to the newest line keep: Cancel while
  Mudlet can stop it, then how it ended, a load going by itself after 5 s (`Notice.goesByItself`), and its dismissal
  takes the end from the map's bar too, as on Android. It tells VoiceOver as the download begins and as it ends, as
  `MapTransferAnnouncements` does while the map is out, which is never while the notice is.
- `MudletCoreTesting`'s `FakeMap` is a map of rooms, exits and areas, with the player's room, and `FakeMapSession`
  answers the engine's map calls from it, as Mudlet would closely enough for tests and previews: the shortest walk
  through no locked room or exit, `findRooms`' order, the edits, and the app's map (`setAppMapSize`, `appMap`) drawn
  as a PNG of squares and lines with its `MapViewInfo`, moved, zoomed and centred as asked, the map the game offers
  and its download (`offer`, `downloadProgress`, `endDownload`), and map files loaded and saved, a JSON one's in steps
  that can be stopped. `FakeEngine.map` turns it on; the mapper window's map is a view of its own, drawn
  while `showMapper` places one (`setMapScale`, `map`), and a double-click on a room of either walks there.
- Big MUDs' maps have 20,000 to 50,000 rooms. libmudlet lays them out, draws them and searches them; what of them
  comes here takes only as long as there are rooms, which `MapScaleTests` and `FakeMapScaleTests` hold at 10,000 rooms
  and 80,000 by the ratio of the thread's CPU time (under 24 for 8 times the rooms, where their square is 64), as
  `LabelStyleTests` does. On a Linux runner, in a debug build, the least of five runs:

  | What | 10,000 rooms | 80,000 rooms | Ratio |
  | --- | --- | --- | --- |
  | `MapMoves`: a frame of all of them, a move and 20 taps (`roomAt`) | 21 ms | 177 ms | 8.3 |
  | `MapMover`: two frames of all of them, the second as the first | 7 ms | 66 ms | 9.4 |
  | `RoomSearch`: `roomAreas` and `matchRange` over results of all of them | 5.5 ms | 46 ms | 8.4 |
  | `FakeMap.find`, every room found | 45 ms | 420 ms | 9.4 |
  | `FakeMapSession`: a frame, most of it its PNG | 38 ms | 165 ms | 4.3 |

  `FakeMap.find` walks the map once for all the rooms it finds (`stepsToAll`): a walk for each (`steps(to:)`) took
  0.1 s at 250 rooms and 6.6 s at 2,000, 69 times as long. Android's docs give no figures for its map.
- `MudletCore/Buttons` lays out what packages add: `ButtonBarLayout` the side of the game area each `ButtonBar` is
  drawn on and its buttons' grid, as Mudlet's are, and a folder's menu; `CommandMenu` the added commands in their
  submenus. A command's keyboard shortcut is the engine's: `IEngine.pressKey` runs a key binding on a key first and
  the command after, as on the desktop. It works once the input line sends a hardware keyboard's keys there, which
  it doesn't yet (`docs/parity.md`, "Hardware keyboard keys"); the app adds no shortcut of its own, which would take
  such keys from a game's bindings.

## Game notices and packages

- `MudletCore/Game` holds what the game screen decides without drawing (the "new game text" notifications are
  `Profiles/GameNotices`, above): `SpeechEchoes` a game line and a script's speech of the same words, so the screen reader reads them once;
  `timeStamp` and `Lag` the desktop's timestamps and latency box; `LogNameFormat` how Mudlet names a game's logs;
  `ServerEncodings` the encodings `serverEncoding` takes; `MediaCache` the Lua of the desktop's "Clear stored media".

  `ServerEncodings` the encodings `serverEncoding` takes; `MediaCache` the Lua of the desktop's "Clear stored media";
  `ConnectionState` the connection as the player sees it, from status `connection` and what the app saw of its changes,
  which `ConnectionWatch` follows as Android's `ProfileSession` does; `EngineRestore` what status `restore` says of a
  profile brought back after the engine restarted, which the app tells where none came back; `StartSizes` the sizes the
  app gives `IEngineControl`'s `setStart` calls, and `StartSizesKeeper` keeps between runs; `fontFamily` the kind of
  the device's fonts a family a script names is drawn in. The words for each are the app's localized strings.

## About, reports and updates

- `MudletCore/About` holds the logic of the About screen, Report a problem and the test build's update check:
  `ReleaseNotes` each release's section of `docs/release-notes.md`; `Licences` the parser of the licence lists the app
  bundles (`notices.json`, `qt-third-party.json`; the lists themselves are not written yet); `Redactor`,
  `composeReport` and `newIssueUrl` a report with the player's passwords, logins, profile names and game addresses
  taken out, cut to fit a GitHub issue; `StoredProfiles` and `readQString` what is taken out, read from the engine's
  profile folders, with each saved file's proxy and the passwords an earlier Mudlet kept in a profile's folder;
  `reportRedaction` all of that with every password the app keeps (`KeychainSecrets.everySecret`, the engine's
  QtKeychain entries too) and what the engine lists now, and whether the log can go in; `PtbUpdateCheck` at most one ask a day for a newer test build, through a `Store` and a fetch the
  app gives it, so nothing here touches the network.
- `SelfTest` is the developers' self-test, Android's `SelfTestScreen`'s logic: it saves and opens a profile of its own
  (`Self-test`, a stored name) connected to any game, keeps the game's newest lines, sends commands and `lua ` code,
  and lists every status the engine and the profile give. The app's IFrontend passes on the self-test profile's lines
  and statuses, and its IEngineHost the engine's.

## Settings

`Packages/MudletCore/Sources/MudletCore/Settings` is the app's settings, ported from Android's `data/Settings.kt` and
the settings parts of its `ProfileSession` (Android's `docs/architecture.md`, "Settings"):

- `AppSetting` lists every setting as a `Setting`: its key, which is Android's and a stored name, its default, how a
  value is kept within what it takes (a range, a colour without alpha, a blank text as the default), and, for one
  Mudlet keeps with each profile (`isMudlet`), the same key's `getConfig()` value and what Mudlet starts a profile
  with. A colour is `0xRRGGBB` here and `#rrggbb` to Mudlet, a map line's thickness 1 to 11 here and 50 over it to
  Mudlet, an option of a few (`SettingChoice`) its Android constant's name here and Mudlet's word to Mudlet.
- `AppSettings` holds the values, kept in a `SettingsStore`: `UserDefaults.standard` in the app, a
  `MemorySettingsStore` in tests. It is `@Observable`, read and changed on the main thread, and stores a value only
  once it changes, so a player who never chose has the default of the version they run.
- A `Setting` with `isMudlet` is each game's own. `ProfileSettings` is one open game's: as the profile loads, a game
  added in the app (`AppSettings.awaitsDefaults`) is given the app's values that are not Mudlet's own defaults, once,
  then every one is read with `IEngine.settings`. A change goes to the engine and shows what it then holds, or throws
  why not; one Mudlet reads only as the game connects (`AppSetting.readAsItConnects`) sets
  `settingAwaitsConnection` while connected, until the screen has said so or the connection ends.
  `AppSettings.setForEveryGame` changes one for the games to come and each open one.

## Appearance

`Packages/MudletCore/Sources/MudletCore/Appearance` is what the app's look needs that SwiftUI does not decide:

- `MudletColourScheme` is Mudlet's sandstone, light and dark, by Material 3 role, as Android's `ui/theme/Color.kt`.
  The app follows the system's light or dark, as Android does, and its tint is the scheme's `primary`, or
  `increasedContrastPrimary` with iOS's Increase Contrast. Its tests check WCAG AA for each colour drawn on another,
  the tint on iOS's own backgrounds included, and AAA for the increased contrast tint.
- `ColourPreview` is what the colour dialog previews a colour setting against: the text on its background, or a
  background under its text, as Android's `seenWith`.
- `AppLanguages` names the languages the app ships, each in itself, in the order of those names, as Android's
  `AppLanguages`. On iOS the list is the bundle's localizations, which is also what the system's per-app language
  setting offers.

`App/Sources/Appearance` renders them. The asset catalog's `AccentColor` is the scheme's `primary`, and
`increasedContrastPrimary` with Increase Contrast, which an app test holds it to; the app's backgrounds are iOS's own.
`ColourSettingRow` is the settings' colour row, which opens `ColourDialog`, Android's colour dialog: the colour beside
what it is seen with and their contrast, the palette's quick picks with Mudlet's default, a saturation and brightness
square that VoiceOver steps by named actions and a hue bar it adjusts, both stepped by a hardware keyboard's arrows, the
colour typed as `#rrggbb`, and red, green and blue sliders, folded. Its logic is `ColourPicking` and `Hsb`
(`MudletCore/Settings`). `AppLanguageRow` shows the language the app is in, and opens the languages it has with the way
to iOS's Settings, where an app's language is chosen (`docs/divergences.md`).

## The game's font

Settings, Appearance, Font (`AppSetting.consoleFont`; `App/Sources/Console/ConsoleFonts.swift` and
`App/Sources/Appearance/FontRow.swift`, after Android's `ConsoleFonts.kt` and `FontRow.kt`) is the font the main console
draws in, for every game. It is one of:

- `device`, the default: iOS's own monospace, SF Mono.
- `bitstreamVeraSansMono` and `ubuntuMono`: Mudlet's console fonts, in `App/Resources/Fonts`, each in its regular, bold,
  italic and bold italic. They are the files of Mudlet's `src/fonts`, unchanged, 1 MB in all. The engine has the same
  files, but compiled into its library as Qt resources, which only Qt reads.
- `added:<id>`: a `.ttf` or `.otf` the player picked in the system's file picker, copied to
  `Application Support/fonts/<id>.font`, the id made from its contents (`FontStore`, in
  `Packages/MudletCore/Sources/MudletCore/Settings`). It is one face, so its italic is slanted and its bold drawn twice
  from it (`ConsoleMadeBold`), in the columns of the plain text.

The fonts are opened from their files' bytes and never registered with iOS, so none of them can take the place of a font
of the same name elsewhere in the app. The ligatures of all but the device's are off, as the desktop draws each
character by itself.

A file is copied first, up to 32 MB, then checked: that its first bytes are a font's, that its tables are all there and
within it (`FontFile`), and that iOS opens it and Latin letters come out in it, not in another font iOS draws in its
place, of a size text has (`FontFace.draws`). Any other is deleted again, and the list says why. A font not all of
whose letters are as wide is taken with a warning (`docs/divergences.md`, "The main console's font"). The log never has
a font's name or where it came from.

A font that is missing or no longer opens gives way to the device's: the setting's row says so, and so does the game
screen, once and not under a sheet or while the player is away (`LostFontNotice`), after which the device's is the
choice.

The console's cell is measured in the font (`ConsoleMetrics`), so a change of font sends `setScreenSize` again as a
change of size does, and the main window's size with it (`ScriptWindowsArea`), once a pinch of the text rests. A
character a font lacks is drawn in Menlo, or in another of iOS's fonts where that lacks it too. Bitstream Vera Sans
Mono has only Latin letters, no Greek, Cyrillic or box drawing; Menlo, made from it, has them exactly as wide, so they
stay in its columns. Ubuntu Mono, a sixth narrower, has them itself.

## The game's text: what the player does to it

`Packages/MudletCore/Sources/MudletCore/Input` holds, beside the console's own logic above, what the player's
search, mouse and links do, ported from Android's `:protocol` and `ui/game/` (Android's "The
main console's links", "A mouse on the text" and "Searching the game's text"):

- `ConsoleSearch` is the search bar's state over `ScrollbackSearch`: the query, the line last found, and whether the
  last step found nothing more that way.
- `ConsoleWheel` turns a wheel's turn into rows, and the offset those rows move a console to, and `RightClick` says what
  a right click on the text does, as desktop's console.
- `MainConsoleLinks` keeps what `IEngine.link(window:id:)` last said of each link the main console shows, asks again
  after `linksChanged`, and follows them; the engine answers at once, so there is nothing pending.
- `HardwareKeys` names a hardware keyboard's key as Qt does, so the profile's key bindings and `pressKey` see what a
  desktop player's keyboard gives: from the HID usage, modifier flags and character UIKit's `UIKey` has, Control as
  Control and Command as Meta, Option as Alt (no AltGr: UIKit does not tell the Options apart), a keypad key with the
  keypad's bit, and Num Lock taken as on, as iOS reports none. It also matches desktop's caret key, moves the console's
  caret (`caretTarget`; iOS drops deleted lines, which `caretStop` would skip, as Android's console must), and says
  which keys go from the caret to the input line.
- `BoundKeyCommand` is the way back from `HardwareKeys.of`: a profile's binding as a key command names its key (the
  character it types, a letter in lower case, or a named key, with the modifier flags and the number pad's), and what
  the key types for `pressKey`; `all` leaves out the keys a main window shortcut takes.

## The profiles' passwords

`PasswordStore` (`Packages/MudletCore/Sources/MudletCore/Profiles`) keeps each profile's game and proxy passwords, which
the app gives `IEngineControl.openProfile` and the engine never keeps, as Android's does. Android seals them with a key
in its KeyStore in a file its backups leave out; here each is a Keychain item (`KeychainSecrets`) kept on this device
only and readable after its first unlock, so a backup or a new phone does not carry them and a game reconnecting behind
the lock screen can still read its own. Unlike Android's file, the Keychain keeps them when the app is deleted, so the
app forgets them all (`forgetAll`) as it first runs with no profile of its own. It does so once the engine runs and
has listed its profiles: in `AppEngine.start()`, or, for an engine that waited for another to stop, in its
`profilesChanged()` once it runs (`AppEngine`'s `startEngine` says whether it runs, so the unit tests check this
without the real engine). It skips the step before then, as the list is empty while the engine starts or waits, and on
any later run, and a Keychain still locked forgets nothing, for the next launch to try again. `UserDefaults`
`installRun` records that this install has run with its engine, as deleting the app takes `UserDefaults` with it.
Android needs no such step: uninstalling the app deletes its file. The fake engine (`-fakeEngine YES`), whose profiles
are gone at each launch, keeps its passwords in memory. Names match ignoring case, as the engine's do; reading throws
while the Keychain is locked, which is not "no password".

## Several games at once

`Packages/MudletCore/Sources/MudletCore/Profiles/OpenGames.swift` is what the game switcher shows, as Android's
`openProfiles` has it (Android's `docs/multi-profile.md`): the open games in the order opened, of which the app opens
at most `OpenGames.most` (`AppEngine` refuses another; on Android the engine's control bridge does), each with its
state, last `connection` status, unread lines, newest text and whether it asks for the player. The last opened is in
front, but for one a restore reopens behind the front; when the front closes, the one to its right takes over, else
the one to its left, which the app tells the engine; next and previous stop at the ends. On Android the engine counts
the unread lines, as the UI may be detached; here the app counts what each game's `IFrontend` is given: a line, a
prompt too, is unread unless its game is in front with the app active, and `attention` is kept until the game is seen,
which bringing it to the front, or the app back, does. The newest text is the newest line left as a script deletes
lines (`lineUpdated`) or the console is emptied (`cleared`), as Android's engine takes it, so a notification posted
after a gag does not show the gagged line; one already posted keeps its text until its count changes, as on Android.

What changes with each line is kept out of what the title bar watches: iOS makes the bar's menus again with its title,
and a tap in one open then is lost. The newest text is not observed, and the title reads `gamesUncounted`, the games
without their unread counts, and `othersWaiting`; only its VoiceOver label (`TitleLabel`) reads the counts.

`AppEngine` keeps one `OpenGames` (`openGames`) from what the engine tells it, and `GameSession` counts each game's
lines, connection and calls for attention into it. `AppEngine.setFront` brings a game to the front there and in the
engine (`IEngineControl.setFront`), and a closed front game's successor is given to the engine the same way. The app
is active for it unless in the background, as `AwayFromScreen` counts an inactive app's lines as seen.

The switcher (`App/Sources/Games`, Android's `docs/multi-profile.md`, "The switcher") switches through RootView's
`GameNavigation`, in the environment: the way the start screen opens a game, so a switch shows the game beside the list
in a regular width and in place of the game pushed over it, with no push, in a compact one. The game shown follows
`OpenGames.front`, whose title the game screen shows: when the game shown closes, RootView shows the engine's new front
game in the same column, or the list once none is open.

Each game's screen is a view of its own, made as the game comes to the front, so what is to outlive a switch is kept
outside it, in the `GameScreenState` that RootView's `GameScreenStates` has for each open game, one for each of an
iPad's windows, as Android's `GameScreen` keeps it in a `SaveableStateHolder`: the line typed and not sent with its
place in the history (`TypedLine`), the search and its query, and where the player is in the text (`ConsolePlace`): at
the newest line, or scrolled back with a line at the top, which `ConsoleView` scrolls to as it is made, and the count of
the lines since. A game closed takes its own along. A password being typed is not kept, as on Android.
Where the map is, in front or put away beside the text, is the window's (`WindowMap`): a switch leaves it there, with
the new game's map, while a game come to from the list shows its text. With a hardware keyboard, a switch the
player makes gives the input line the focus, unless the map is in front, and so does a game opened from the list, once
the tour, an alert over it or a question for a password has gone, but not with VoiceOver; a close, after
which the player is still in the list or the switcher, does not (without one: `docs/divergences.md`, "A switch leaves
the on-screen keyboard down"). While an iPad's list is over the game it has the keys, and the line again after.

`App/Sources/Games` shows them, as Android's `GameSheet` and `GameTitle` do.

- `GameSwitcherTitle`, the game screen's title, is the front game's name and state, the state in a few words
  ("Reconnecting…", `ConnectionState.short`) and red while the banner shows, with a chip counting the games and a
  mark while another waits, and a red stop sign while the emergency stop holds the game's scripts. VoiceOver reads
  "Aardwolf, Connected, game 2 of 3, scripts stopped, 5 new lines in other games" as a heading, and offers Reconnect,
  Disconnect while there is a connection to end, and the next and previous games as actions, with no wrap-around, as
  Android's `GameTitle`. It keeps to the bar's height at the largest text sizes, a long press showing the name whole. A
  tap shows the switcher. A sideways drag is `GameSwipe`'s: the name follows the finger, the next game's name comes in
  from the right, or from the left right to left (`GameSides`), and a switch ticks. A key's switch slides the new game's
  name in from the side a swipe would have, unless Reduce Motion is on.
- `GameSwitcherSheet`, from the title or Games… in the game screen's menu and the app's Game menu, lists the open games,
  each with its state in words as its banner has it (`AppEngine.connectionState(of:)`: its session's `connectionState`,
  through Mudlet's reconnecting and retrying, and from its `connection` status alone while it has no session; a status
  it does not know as the engine sent it), its unread lines ("99+" past 99) and a bell for `attention`, which VoiceOver
  hears in the row's label rather than from the badges; a row brings its game to the front, its close button closes it,
  asking first while that would end a connection, one on its way, or Mudlet's reconnecting and retrying
  (`ConnectionState.live`), and "Open another game" shows the start screen, or says why not at the cap.
  RootView presents it with `.gameSwitcher` on the game's column, not on the game screen, which a close of the game in
  front replaces with the next: a popover pointing at the title at regular width and a sheet at compact width
  (`presentationCompactAdaptation(.sheet)`), saying over itself why the engine refused a close.
- A row closes its game from its close button or its context menu (a right click or a long press), both through the
  same question when it asks. Once it closes, VoiceOver hears "Achaea closed" and its focus moves to the next
  row, else the one before, else "Open another game" (`GameSwitcherSheet.focusAfterClosing`). The badges and the chip
  are bold numbers in white on the accent in light mode and black on it in dark mode, where the accent is light gold;
  the chip's mark that another game waits is an asterisk in a red disc, a shape as well as a colour.
- A hardware keyboard, from the app's Game menu (`GameCommands`, through `GameScreenActions`): Control+Tab the next
  game and Control+Shift+Tab the previous, none past either end, and Command and a digit the game of that number, as
  `GameShortcuts` has them. They are in the menu rather than on hidden buttons in the title, which UIKit may not take
  keys from, and the menu lists each only while it has a game to go to. Games… there takes desktop's ⌥⌘C.
  A popover leaves a hardware keyboard's keys with the field typed in under it, so RootView takes them from it before
  it shows the switcher, whose list has the arrows, Return and Delete then, and gives them back to that field once the
  switcher closes (`SwitcherKeyboard`).
  The map beside the text cannot take them meanwhile (`mapYieldsKeys`), from before the field gives them up: UIKit
  would hand them to the game's screen for it.
  GameView does the same for the scripts, the packages, the settings, Help and about, the game's
  extras and the certificate question, as each comes up (`GameView.listOverGame`). That question comes unasked, so with
  a hardware keyboard its Accept, its "Game settings" and Escape wait until no key is pressed for a moment, and the
  sheet says so: keys meant for the game are not to answer it. With VoiceOver, which leaves the line the
  keys, only Escape waits. Its button is below rows of text, which the arrows do not go to: a view in the list has the
  keys at first, so that they scroll it until the button is in view (`ListKeys`).

## The input line and the game screen's extras

`Packages/MudletCore/Sources/MudletCore/Input` is what the input line, the movement pad and the game screen's
smaller controls do apart from their screens, ported from Android's `ui/game/` (Android's `docs/architecture.md`,
"The movement pad" to "Timestamps and the lag", which hold here too):

- `HistoryPosition` is where the input line's up and down buttons are in the engine's `history()`, newest first, with
  the line being typed kept as the draft. Tab completion is the engine's `complete(_:fromHistory:)`, as on Android.
- `InputLineRow` is whether the input line's buttons go beside its field, while they leave it at least half the line,
  or on a row of their own under it.
- `LogFiles` lists a profile's `log` folder's `.html` and `.txt` logs, newest first, leaving out empty ones, copies
  one to share, as the game may still be writing it, and deletes one. Either takes only a name directly in the folder,
  never a path, a folder or a file there is not, and delete only a log, so a replay or a file outside stays. The folder
  is the engine's to name.
- `Sounds.buttonShown`, `allMuted` and `muteAllSettings` are the Sound button's: shown once the game played something
  or a mute is on, and a tap's `setSettings` of `muteMediaAPI` and `muteMediaGame`, both off when both are on.
- `GameFiles` copies a picked replay (as `replay.dat`), a saved one to share, and dropped files, each in a folder of
  its own under its name, where the engine reads them.
- `MovementKey` is the pad's twelve ways: a tap presses the profile's binding on the number pad's key for the way, else,
  or when the engine says no binding took it, sends the generic mapper's word for it (`MapperDirections`, read from
  `map.configs` at the tap, as the engine answers at once). `MovementPadLayout` has the rows, when the pad shows, the
  ways a list offers and a swipe's way, eight or four without the diagonals (`PadDiagonals`); `PadPlace` is where the
  pad is over the text, as a share of the room the console leaves it.
- `PlayerExits` is the ways out of the player's room for the Room exits pad: the room the app's map's frames name, or
  the mapper window's, and `roomInfo` of it, asked only while that pad shows, once the engine's call has returned, and
  again after an edit of another room, which can change it both ways; `roomKeys` the keys the pad then has.
- `GameShortcuts` is the game screen's keyboard shortcuts and the list the system shows of them, Android's
  `KeyboardShortcuts` with desktop Mudlet's macOS keys in place of its Alt ones (`mudlet.cpp`: Command where Qt's
  Control is, Control+Tab between games, Command and a digit to a game), as an iPad's keyboard is a Mac's and Option
  types there; but not desktop's ⌘M and ⌘W, which iPadOS 26's menu bar keeps for Minimize and Close Window. A key the
  front game's caret key takes is listed as the caret's alone.
- `GameSwipe` is what a drag on the game title decides: how far the game slides, the rubber band toward a side with
  no game, and whether a release or a fling switches; the app animates it.

## The app in the background

Android keeps its engine in a foreground service while a game is open; iOS has none (`docs/divergences.md`, "A game
stays connected only a short while once the app leaves the screen"). `AwayFromScreen`, in
`Packages/MudletCore/Sources/MudletCore/Profiles`, is what the app does as SwiftUI's `scenePhase` changes, as steps
for the app to take:

- Inactive (the app switcher, a call over the app): `setAppState(active: false, minimized: false)`, as desktop's
  window behind another; the games' lines still count as seen.
- Background: `setAppState(active: false, minimized: true)`, which Mudlet's "Notify on new data" goes by, and a save
  under background time, which is kept while a game is connected or the save runs, asked for again when a game connects
  while away, and given back once neither is. `IEngineControl.save` only starts the save. Each `save`, and each leaving
  of the front, gets one status `save` from the engine, in the order asked, with no game open too, each for the app to
  pass to `saveFinished`. `AwayFromScreen` counts the saves it asked for, so the time is kept until the answer to the
  last of them, not to an earlier one such as the engine's own save on leaving the front. The count outlives a return
  to the front: as the answers come in order, a later leaving's save is answered only after the ones still owed, and
  one never answered (a load that never ends, a profile stuck stopping) holds back every answer after it, so the time
  is then kept until it runs out. With no engine, or one stopped or not yet running, the app is to call
  `engineStopped`, and no save is waited for until `engineStarted`. A new engine starts as if in front: started away,
  it is told the app's state, which saves, as leaving the front does. A refusal of the time as the app leaves, or as
  an engine starts away, asks for no save of its own, the leaving's own following (`timeRefused` with `saveFollows`,
  which `AwayFromScreen.saveFollows` gives from the steps after the ask).
- The time running out: a save, a warning (`warnOfSuspension`) once a leaving naming the games that may lose their
  connection, and the time given back. Back to active: `setAppState(active: true, minimized: false)`, and the time
  given back.

iOS may end a suspended app without a word. The engine keeps what it had open and reopens it as it next starts
(`IEngineControl.restorePending`, then `IEngineHost.profileOpened` with `restoring`), as on Android.

`App/Sources/Background/BackgroundSession.swift` takes those steps: `MudletApp` hands it the app's `scenePhase` through
`.onChange` (every window's together, read in the `App`, so an iPad's second window leaving is not the app leaving), and
follows the `AppEngine` (`BackgroundSession.follow`): `AppEngine.gamesOnline`, the games connected or connecting,
through `AppEngine.onGamesOnline`, straight from the engine's calls, as SwiftUI need not update a scene in the
background; each status `save` through `AppEngine.onSaveAnswered`, to `saveFinished`; and whether the engine runs
through `AppEngine.onRunning`, to `engineStopped` and `engineStarted`: an engine not yet running, as nothing in the app
stops one (`LiveEngineControl.stop()`), so none is reported stopping. `LiveEngineControl` drops what it is told before
`AppEngine.start()` and while it waits for another engine to stop, so an engine not running answers no save, and none is
waited for: leaving with no game connected then asks for no time, and the time held for the games is theirs alone. A
`BackgroundSession` takes its engine as not running until an `AppEngine` it follows says it runs, as the answers reach
it only through one. An `error: …` leaves a game online: the engine sends one for a connect or disconnect it could not
do, and changes nothing. `BackgroundSession` tells the engine and saves, holds one `beginBackgroundTask` at a time and
ends it once, keeps it until the engine answers the last save asked for, or until it runs out, takes a refusal as the
time running out and asks again as the games change, and gives the warning to its `warn`:
`GameNotifications.warnOfSuspension`, a notification in a category of its own (`away`), with a sound, which expires as
it is posted, so it goes as the app is next in front, as an expired tell does, also after iOS ended the app. The UIKit
calls go through `BackgroundTime`, which the tests fake. It logs the time begun, given back, refused and run out, with
the saves still owed then, and `AppEngine` a save the engine reports it could not do (`engineStatus` "save"), under the
subsystem `org.mudlet.mudlet`.

## Profiles' backup and transfer

`Packages/MudletCore/Sources/MudletCore/Profiles` moves a profile to and from desktop Mudlet and makes its copies,
ported from Android's `data/ProfileArchive.kt` and `data/ProfileFolderCopy.kt`:

- `ProfileArchive.export` zips a profile's folder as one folder of its name, as desktop keeps it, so it unzips into
  desktop's profiles folder, and is named by the Gregorian day; each file keeps its time, by which Mudlet picks the
  newest save and map, as the wall clock where it was made, as desktop's unzip and Android read it (ZIPFoundation takes
  it as UTC: `wallClock`). The zip is ZIPFoundation's, the package's one dependency.
- `ProfileArchive.unpack` unzips one into a staging folder, refusing what is not one profile's folder with a save, a
  path that leaves it, a path that is both a file and a folder, a name that is not UTF-8, fewer entries read than its
  central directory lists (ZIPFoundation stops at the first it cannot read), or more than 2 GiB or 50,000 entries,
  counted as they unpack; a link is left out, as an export leaves it. A path is split at each `/` scalar, as the file
  system splits it, not by Swift's characters, which join a slash to the character beside it. `check` reads it the same
  way and writes nothing. `install` moves it in under a name no profile has, ignoring case, and only a `usableName`;
  `usableName`, `taken` and `freeName` are the names' rules, `freeName` desktop's for a copy.
- No export, import or copy takes the profile's secrets and sign-ins (`ProfileArchive.credential`): the passwords,
  desktop's credential store and its record of a GMCP sign-in, whatever the case of their names, as the file
  systems of a Mac and an iPhone ignore it. For the same reason an archive with two names that differ only in case
  is refused.
- `ProfileFolderCopy.whole` and `settingsOnly` are desktop's Copy and "Copy settings only": the second takes the
  connection details and the `Host` settings of the newest save, written as the copy's only save. Foundation's
  `XMLParser` does not keep an element's attributes in order, so that save has them by name, where desktop keeps
  the order they were in.
- `ProfileFiles` is what the screens do with these on the engine's folders: a copy or an import is made in a staging
  folder of its own in the caches and moved in whole, under a name no profile or folder has in any case
  (`NameProblem`), so the engine never lists half a profile; an export is written to the caches, the last one
  removed first.

## Help, reports and updates

`App/Sources/Support` holds the screens "Help and about" opens, as Android's `ui/about`, `ui/report` and
`ui/selftest`:

- `SelfTestView`, in debug builds only, is Android's `SelfTestScreen` over MudletCore's `SelfTest`: host, port and TLS,
  Connect and Disconnect, the game's text, a command line where `lua ` runs Lua, and behind "Show debug" the engine's
  and the profile's statuses and a button that crashes the app, to try the crash notice. It is given the engine's
  `IEngineControl` and the `Self-test` profile's session. Nothing opens it until the app's engine host feeds a
  `SelfTest` the profile's lines and statuses and offers it in debug builds.
- `ChangelogView` is desktop Mudlet's Help > "Show changelog": each stable release's section of
  `docs/release-notes.md`, which `project.yml` copies into the app, read by `ReleaseNotes.parse`, the newest first, a
  row a line. `ChangelogTests` checks the app carries the file.
- `AboutView` is Android's `AboutScreen`: under the app's version, the Mudlet the engine was built from
  (`EngineInfo.bundled`), its version and the start of its commit, or that the commit is not known; with the source
  links, "Source code of Mudlet" opens that commit's tree, and "How to rebuild the app with your own Qt",
  which Qt's LGPL asks for, CONTRIBUTING.md's "Relinking with your own Qt". An app built without the engine's details,
  as without a fetched engine, leaves the version line out and says the commit is not known.
- `UpdatesSection`, under the version in Help and about, is Android's `UpdateCheck`: where this copy's updates come
  from, by where StoreKit's `AppTransaction` says it came from (`UpdateSource`): TestFlight, the App Store, or its
  source code. It asks no server (`docs/divergences.md`, "A test build does not look for a newer one itself, yet").
- `ReportProblemView`, Help and about's "Report a problem", is Android's `ReportProblemScreen`, given the engine's
  profiles and the open games' proxies: the whole report, then Share, Copy and Open a GitHub issue; the app sends
  nothing itself. `ReportCollector` reads, off the main thread, every password in the app's Keychain under any service
  (`KeychainSecrets.everySecret`, so the engine's QtKeychain entries too) and the engine's profile folders
  (`StoredProfiles`, under Qt's AppDataLocation: Application Support/Mudlet/Mudlet/mudlet/profiles), and takes them out
  of the header and of this run's log, its newest 3000 entries of the last hour, which `OSLogStore` gives for the
  app's own process alone, the engine's lines among them. Where a secret could not be read, or the profile folders are
  missing while the engine lists a profile, the log is left out, and the report's header and the app's log say what
  could not be read; `FakeEngineControl` (`-fakeEngine YES`) writes no profile folders, so on it that is every report
  once a profile is listed. Mudlet's own credential store (`mudlet/credentials/`), which the engine encrypts, is not read:
  Mudlet logs nothing it holds.

## The app

`App/Sources/Engine/AppEngine.swift` is the app's side of the contract: the `IEngineHost` it hands the engine, which
keeps the engine's profiles for the screens, gives each profile that opens a `GameSession` (`App/Sources/Game`) as
its `IFrontend`, and keeps the passwords the engine does not (`PasswordStore`, in the Keychain).

- `AppEngine.make()` makes the engine: a `LiveEngineControl` (`Engine/Swift`, "The bridge"), then the `AppEngine` its
  host. `MudletApp` makes it once, in its `init()` after the UI tests' reset (which gives the engine an emptied folder
  of its own, so no profile or session of an earlier test is there to restore, and which a test's relaunch,
  `-keepUITestEngine YES`, takes as it is), and hands it to every window's
  `RootView`, and its control to `BackgroundSession`: a view's state may be made again, and Qt allows one engine in a
  process. `RootView`'s `.task` starts it (`AppEngine.start()`, `start(host:)`), once the first frame is up, as the
  start waits for Qt on its thread: the start screen welcomes a newcomer only once the engine runs, and fills in from it.
  Until then `LiveEngineControl` drops `BackgroundSession`'s `setAppState` and `save`. Launched with `-fakeEngine YES`,
  a debug build runs `MudletCoreTesting`'s `FakeEngineControl` instead, whose profiles last only as long as the app runs
  and whose games are all the fake one: the scheme's tests (`project.yml`) give it to the unit tests' host, and
  `UITestCase.launch()` to every UI test but those on the real engine. `EngineUITests` adds a game on the real engine
  against the fake game (`FakeGameServer`), which `App/Scripts/ci-test.sh` starts beside the simulator, and sees its
  coloured banner; it fails where no `MUDLET_FAKE_GAME_PORT` names the fake game's port.
- The app imports `MudletEngine`, so it and its unit tests build with C++ interoperability (`SWIFT_OBJC_INTEROP_MODE:
  objcxx`); its simulator build links the engine's universal simulator slice, arm64 and x86_64, and the app's CI, on
  Apple silicon, builds arm64 alone (CLAUDE.md, "Traps"). `MudletEngineCore.xcframework` is not in git:
  `scripts/fetch-engine.sh` unpacks CI's into `Engine/Swift`, only an engine of this checkout's bridge, and its
  `MudletEngineInfo.plist` into `Engine/Info` ("The bridge"), removing an older engine's where the artifact has none;
  its header says which run it takes, and its exit codes. `app.yml`'s `when` job runs it with `--check` first: a push
  with no engine of its bridge skips the tests while an Engine run of `main` of that bridge is under way, and fails
  while none is; the completion of an Engine run on `main` (`workflow_run`) tests `main`'s newest commit if its push
  skipped them and an engine of its bridge is there, or else the Engine run's own commit if its push skipped them; a run
  by hand on a branch takes that branch's engines, or `main`'s, and fails with neither; a scheduled run, `main`'s UI
  tests, skips them if the app's sources are as they last ran and passed on, or while such an Engine run is under way,
  and fails if they failed on them. That completion fails too where it leaves a skipped push untested and no Engine run
  of its bridge is under way. Each skip is a notice, written in the run's summary too, as is one of a commit from before
  `fetch-engine.sh`. The test job then fetches the engine, with its commit, and says in a warning when it takes the
  branch's newest instead of its commit's own. The script and the `when` job call GitHub through `scripts/gh-api.sh`,
  which tries again for a minute what a 5xx or a lost connection failed.
- `RootView` is one `NavigationSplitView` driven by the game in front, so a window resized across the widths keeps
  it: compact (an iPhone, or an iPad window as narrow), the game is pushed over the start screen; regular, the list
  is over the place of a game (`.prominentDetail`), beside "Pick a game to play it, or add one.", until a game is
  picked, which then has the room to itself: the button in its corner and Open another game bring the list back.
  With no game shown the list stays, without its button that puts it away, though iPadOS does for a tap beside it.
  The list marks the game in front as selected, for VoiceOver too.
  An iPad's window has its game's name (`WindowTitle`), which its menu bar's Window menu and the app switcher list it by;
  the menu bar has no View menu, as the app has nothing for it (`AppDelegate.buildMenu`).
- The start screen (`App/Sources/Profiles/ProfileListView.swift`, its rows in `StartScreenRows.swift`) is Android's, for
  picking up where the player left off. "My games" has the game in front large, or while none is open the one last
  played (`AppEngine.lastPlayed`, as the engine's order puts a profile only added first too), with Play, and Reconnect
  while it is open and not connected, or on the way to it; then the other games open, with the switcher's row
  (`OpenGameRow`) and an Edit; then the rest in short rows, in the engine's order (`StartGames` lays them out); and
  under them "Find a game", Add a game and Import a profile, whose shortcuts are in the app's Game menu
  (`GameCommands`). A new way to a game goes beside those (`StartWay`), not in the bar, whose title it would cut on an
  iPad. No row shows a profile's address: its editor has it. "Find a game" is a page of the games Mudlet lists
  ([`listed-games.md`](listed-games.md)), with a search, on which a player with no game starts, welcomed; a game that
  comes any way, by a tap there, the editor, an import or a link, goes back to "My games", as Back does, VoiceOver's
  scrub, and Escape with the keyboard's focus on a game. The page takes the place of the player's games in the same
  screen, as on Android, rather than being pushed over them: a newcomer's is not over anything. Android stands the large
  game beside the rest from 600dp; here an iPad has its games in a column beside the game, 380 points wide rather than
  iPadOS's 320, in which "Find a game" is cut.
- Play on the large game while it is open, or a tap on another open one, shows it, and its close asks first while it is
  connected or trying to connect, as the switcher's does (`closeGameQuestion`); VoiceOver's focus goes to the open game
  after it, else the one before, else the large one. Play on one not open opens its profile beside the games open
  (`openProfile` with `alongside`) with its stored passwords, connects it and shows its game once `profileOpened` says
  it has opened (`AppEngine.shown`), which the real engine tells after `openProfile` returns; Reconnect connects one
  whose connection has ended again (`AppEngine.connectAgain`), as a link's yes does.
  The engine refuses to open a profile while it closes, so a tap on one closing (`profileState` `closing`, or the app's
  own close before the engine says so, as of a run the restore's passwords opened that the app closes unseen) opens it
  once `profileClosed` comes, or shows it if the engine was refused the close. It is shown in the window whose list was
  tapped, as each of an iPad's windows has its own `RootView`, and an opened link's in the window it opened in. After a
  kill, the profile the engine restores first (`profileOpened` with state `restoring`) is shown, in any window, unless
  one already is; the app gives each restored profile its stored passwords, and a Keychain that cannot read them is said
  in an alert in any window (`AppEngine.lateRefusal`), as a tap's connect would say it. A tap on a listed game saves a
  profile of its name and connects it the same way. A game has a wheel in its Edit's place until its screen comes, which
  waits for the load, and is the large one at once if none is open. Its pencil, a swipe or the context menu edits a
  profile; a swipe or the menu deletes one that is not open. A hardware keyboard's arrows walk the rows, as iPadOS has
  them for a list whose rows are each a button in the list's own style (`rowButtonLabel`): one with another style, as
  `.plain`, is reached only with Full Keyboard Access on. Return does what a tap does, and Delete closes an open game
  (`closesOnDelete`, and on the list `closesFocusedGameOnDelete`, as a cell's keys go to the list and not to the row in
  it). The large game's Play and Reconnect and the welcome's two buttons, where a tap on the row does nothing, take the
  focus themselves (`ReachedByKeys`). So do the rows of the scripts' lists that are no links, the fonts, the command
  history, Select text and the rooms found on the map, each before its own style: the list's style would make the whole
  cell the tap's, and a tap on a row's small button could go to the row. And so do the buttons of a row that has several:
  the colour dialog's quick picks, a room's colours, the words of a trigger made from a line, and Install or Update
  on the page of a package of the repository. Select text's sheet
  takes the keys from the field under it while it shows (`SelectLinesPresenter`), and a search for rooms gives the first
  it shows the focus (`MapScreen`). A row that is a link to a page opens as the arrows come to it, as iPadOS has the list
  select what has the focus: `opensOnReturn` leaves that to Return. The settings' sidebar changes its page so, but not
  their list in a window too narrow for both.
- The first run with VoiceOver on asks over the start screen, once, whether to tell games a screen reader is in use
  (`ScreenReaderOffer`), as Android's `OfferScreenReaderSetting`: the answer is `advertiseScreenReader` for the games to
  come and each open now (`setForEveryGame`), and an answer or putting it away sets `screenReaderOffered`. The start
  screen is the first in every width, so it asks there rather than over the whole app.
- In a debug build, the developers' Self-test (`App/Sources/Support/SelfTestView.swift`, MudletCore's `SelfTest`)
  opens from a button under the games, or from its profile's Play, as on Android: `AppEngine` gives the `Self-test`
  profile a frontend that feeds the self-test's screen, not a game, and passes it the engine's statuses.
- The editor (`ProfileEditor.swift`, a sheet, on an iPad as large as a page, as a listed game's is,
  `pageSheet`) asks for what connecting needs: a new game's name, which cannot change
  later as the engine keeps the name a profile was created with, the address, port and TLS, then the character and
  password it logs in with and Reconnect automatically. The name is checked as the engine checks it
  (`Profile.newNameProblem`) and a refusal shows the engine's reason, in its English, as on Android. While Save is off,
  why is under the address and in Save's VoiceOver hint, and Return in a field saves, or says why it cannot. A stored
  password is never shown: a new one replaces it, Forget password removes it, and deleting the profile forgets it and
  its proxy's. A swipe down with changes not saved asks whether to discard them (`refusesSwipe`), where Cancel drops
  them. While Secure connection (TLS) is off, a line under the password says it goes to the game unencrypted, as
  on Android. Delete is off while the game is open, as the engine would refuse it; Close game above it closes the game,
  asking first while closing it would end a connection or Mudlet's retries (`AppEngine.connectionState(of:)`, as the
  switcher asks), or while the switcher does not list it, then VoiceOver goes to Delete. A Keychain that will not save,
  remove or read a password is said in an alert, and a game whose password cannot be read does not connect without it.
- The editor's Proxy section is Mudlet's setting, which the engine reads and changes only while the game is open and
  loaded (`AppEngine.proxy(for:)` and `setProxy(_:for:password:)`, through the game's `IEngine`), as desktop's profile
  preferences do; while it is not, the section says so instead of its fields. The proxy's password, kept in
  `PasswordStore` under `.proxy`, can be typed either way, as it reaches the engine only as the game opens, in
  `openProfile`'s `ProfilePasswords`. Open offline (`AppEngine.openOffline`) saves the editor's changes, opens the game
  beside those open without connecting, as desktop's Offline, and shows it; a game open already only comes to the
  front.
- Each status of a game is observed by itself (`GameStatuses`), as some change with every prompt: the game screen reads
  the console's colours, and as one dictionary it was made again, toolbar and all, for each change of the lag.
- The main console keeps lines by the ten thousand, so nothing a line from the game does may cost as many: `ConsoleView`
  reads the game once and gives each line's `ConsoleRow` what it shows, and a row is equal, and left alone, while that
  is. A row that reads the game itself observes it by itself, and one more line then updates them all
  (`ConsoleDrawingTests`). Only the lines within two screens of the view are drawn, in blocks of ten, and the newest;
  empty space stands in for the others (`LineBlocks`). A lazy stack goes through every line it has for each that comes,
  and guesses again how high those not drawn are, which moved the text being read. `LineBlocks` keeps those heights
  itself: guessed from the characters (`LineWrap`) until a block is drawn, then as drawn. What changes above the view, a
  guess put right or the oldest lines gone, it makes up for with space above the first line, taken away again between
  scrolls (`ConsoleView.settle`). The text stays as it was under a finger (`ConsoleTouch`) and while what its
  press opened is still open (`ConsoleView.held`), and goes on once both are over or the finger scrolls: the line pressed
  is otherwise gone from under the finger before iOS opens its menu. Android's opens on the line first touched, and its
  text goes on.
- The game screen (`App/Sources/Game/GameView.swift`) shows the main console (`ConsoleView`) and sends the input
  line, masked while the game hides input (`sendHidden`). The up and down arrows of a hardware keyboard walk the input
  history (MudletCore's `HistoryPosition`), newest first, and back to what was being typed. The title holds the game's
  name with its connection's state under it, read as one heading, kept to the bar's height at the largest text sizes
  with a long press showing it large, and switches games ("Several games at once"). Its menu has Reconnect, Disconnect
  and Games…, and so does the app's Game menu (`GameCommands`), beside Scripts and Settings, with desktop Mudlet's
  macOS keys ⌘R, ⌘D, ⌥⌘C, ⌘E and ⌘P (MudletCore's `GameShortcuts`) and the switcher's: a key on an item of the toolbar's
  menu works only while that menu is open. The Game menu's items do nothing while anything is presented over the game
  screen, its own sheets or the history's, a pad's, a launch notice's or the transfers' window's (`CoverProbe`, which
  asks UIKit as the item runs, as UIKit tells no one of a presentation): the keys are then for what is in front.
- A hardware key the profile binds goes to the binding (`pressKey`) before the input line, the search bar or the input
  line's arrows and Tab take it, as on Android (`App/Sources/Input/BoundKeys.swift`): each binding is a `UIKeyCommand`
  (`BoundKeyCommand`) on a view controller above the game screen's content, which has a hosting controller of its own
  for that, as a key command is matched before a focused text field types the key only from a responder above the
  field. SwiftUI's `onKeyPress` has the key before that, so those of the game screen, as the input line's, the
  console's caret's, the map's and a script label's, leave the bound keys and the caret key alone (`KeysAbove`). A key
  a main window shortcut takes (⌘R, ⌘D) stays the shortcut's, and a binding on Control+R takes it from the history, as
  Android's bindings come before its Control keys.
- The game's caret key (`AppSetting.caretKey`: Tab, Control+Tab or F6) is a key command of its own on that controller,
  before the bindings, as desktop's beats a binding on it, and before Tab's completion; the Game menu drops its
  Control+Tab while that is the caret key, as a menu's key would beat it. From iOS 26 it does not repeat while held, or
  after a short press the app is too slow to see the end of: each repeat would take the keys back. It moves the
  keyboard's focus from the input line to the main console (`ConsoleView`'s caret) and back. There a frame marks one
  line, the last until it moves, which VoiceOver's focus follows, and Up and Down, Page Up and Page Down, Control with
  Home or End, and Command with Up or Down move it (`HardwareKeys.caretTarget`); a key that types goes back to the input
  line and is typed there (`InputLine.Request.typed`), as Android's `Console.kt` does, and Esc goes back, as Android's
  Back; a binding on such a key runs instead. The focus is asked for until the console has it, as SwiftUI drops a
  request made while the input line is still giving it up; after a second without it, what covers the text aside, the
  caret goes back to the input line, or with no hardware keyboard by then just ends. On an iPad a UIKit view within what
  is focusable there (`KeysTaker`) takes the keys first: iPadOS leaves the focus in a field tapped with the keyboard
  already attached, and once the field alone has resigned it drops each request until the next key. What comes over the
  game takes them from that view as from a field typed in (`CoverProbe.keys`) or by a field of its own, as the commands'
  history does, which ends the caret: the map in front keeps them, and after anything else the input line has them, with
  the keyboard still attached, and with VoiceOver on only after the open games. On an iPhone SwiftUI's focus alone has
  the caret's keys, which the open games and Help and about do not take, so Esc closes neither there. Return or the
  keypad's Enter opens the caret's line's menu (`ConsoleLineMenu.Items`) in a popover, on the key's release as on
  Android, the caret keeping the keys once it closes, unless Make a trigger or Search takes the player elsewhere.
- The main console (`App/Sources/Console`, Android's `Console.kt` and `ConsoleLine.kt`) draws each line's runs in
  their colours and styles (`ConsoleRendering`, from `ConsoleText.spans`, a span that ends inside a character taking it
  whole) on the console's background colour (`ConsoleColors.of` status `consoleColors`), as Android's `AnsiText`; the
  screen around it keeps the system's colours. With Increase Contrast on, text under WCAG's 4.5:1 against what is
  under it is moved toward white or black until it reaches it (`ConsoleContrast`, `docs/divergences.md`). Blinking text
  pulses while the game's "Blinking text" is on, or with it off or Reduce Motion on stays still in italics. The console
  keeps the game's newest lines, as many as its Scrollback length allows on this device (`ScrollbackTrim`), each with
  its number since the game opened (`ConsoleLine.id`, under `GameSession.linesAdded`), so a search and a script's edit
  of a line keep to their lines as the oldest are dropped, or as a script deletes one, which the console removes, where
  `LineUpdates` keeps it empty, as it finds each line by its `id`. It follows the newest line until the player scrolls
  back; then a button counts the lines that came since (by `linesAdded`, as the count kept stays the same once lines
  are dropped) and jumps to the newest (⌘↓, which the input line passes on, as its field would take it as the end of
  its text), its fill see-through over the text at rest and opaque while the player is at it, VoiceOver runs or Reduce
  Transparency is on (`SeeThroughButtonStyle`, MudletCore's `SeeThrough`, Android's `SeeThrough.kt`). While status
  `timeStamps` is `true` each line starts with the time it came (`timeStamp`), in desktop's colour, and VoiceOver reads
  it first.
- Its links (`ConsoleLineView`) are kept by the game's `MainConsoleLinks`: a line asks about its links as it shows and
  again after `linksChanged`, and draws them as the answer says (`linkRuns`, `concealed`). SwiftUI draws a link in
  `AttributedString` in the tint, not its run's colour, so the line is drawn without links, and over it the same text,
  laid out alike, invisible and with a `mudlet-link:` URL on each link not concealed or disabled
  (`ConsoleRendering.linkLayer`): a tap on one comes to the console's `openURL`, which follows it, and VoiceOver reads
  the links as links, with following each and each item of its menu as actions. A long press, or a right click, opens
  the menus of the line's links, each under its title, then the line's own Copy line, Share and Search
  (`ConsoleLineMenu`, which alone is the menu of a line whose links have none), and a pointer over the line shows
  their tool tips. A SwiftUI `Text` does not say which character a point is on, so the menu and the tool tip are the
  line's, where desktop's and Android's are the link's under the finger or pointer (`docs/divergences.md`).
- The text is the "Text size" setting (`AppSetting.textSize`, the app's `AppEngine.settings`), scaled by Dynamic Type; a
  two-finger pinch changes the setting, as Android's `pinchToZoom` does. `ConsoleMetrics` counts the columns and rows of
  the font chosen ("The game's font") that fit, which the game is told with `setScreenSize` (NAWS) once they have held
  for 200 ms. Only the game on screen is told. They are kept too, with the main window's size and device, for the next
  game opened from a window of that size at that text size and in that font (`StartSizesKeeper`): `AppEngine` gives them
  to the engine as it starts, for a game it brings back, which may yet begin to load before it has them, and before each
  open, so a profile's scripts read them from their first line. They are the last game's screen as it was, so a banner,
  the keyboard, a map beside its text, its scripts' button bars and, for the columns and rows, their docks count, as on
  Android: the game's own screen puts it right as it shows. Unlike Android, each of an iPad's windows has its own, and
  none is kept while the app is away, when iOS lays its windows out at other sizes for its pictures of them.
- The status `connection`, as `ConnectionWatch` follows it with the profile's "Reconnect automatically", gives the
  game's `ConnectionState`, which drives the banner under the title (`ConnectionBannerView`), as Android's
  `ConnectionBanner`: a drop shows "Connection to … lost." with Reconnect, or, with "Reconnect automatically", says
  Mudlet is reconnecting with Stop and Reconnect now until it connects or the player acts; a connect that ends before it
  connected says what may be wrong for a player new to these games, with Try again, or, once Mudlet is seen trying again
  by itself, with Stop and Reconnect now, until no attempt follows a failed one within `ConnectionWatch.retryWait` or
  one comes with "Reconnect automatically" off; an `error: …` shows the engine's reason with Try again. Stop is the
  player's Disconnect, which the game screen's menu names "Stop connecting to …" while a connect is under way, as
  Android's does. On a phone its text stops growing at the first accessibility size, and scrolls where the keyboard and
  the input line leave it less room than its words need; the game's text gives it its own room first. Connecting, or the
  player's own action, takes the banner away, except for an attempt taken for Mudlet's own while it reconnects or
  retries (a script's `connect()` looks the same). VoiceOver goes to the banner's words as it shows, with its buttons
  next, each naming the game. Any other move to a new state is said with the game's name, "Aardwolf: Connected"
  (`GameSwitcherText.connectionAnnouncement`), as Android's game screen says it; a change of where to or why alone is
  not. A switch to a game from another, by the switcher, the title, a key or a close, says its name and state
  (`GameSession.appeared`, `switchedTo` set by `RootView`), as Android's does; a game opened from the list does not. A
  game behind the one shown that asks for the player, by a script's `alert()` or the game's bell, has VoiceOver say "New
  activity in Aardwolf" once until it is seen (`GameSession.saysAloud`), as Android's `ProfileSession` does. While the
  game is not connected and nothing is wrong, after the player's Disconnect or an Open offline, its address and Connect
  are in the banner's place (`NotConnectedBar`, `AppEngine.connectAgain`): Android has Connect in its title bar where
  that is wide enough, which a phone's here is not.
- The game's offer of its secure port (`IFrontend.secureOffer`) is asked in the app's own words: "Connect securely" and
  "No, don't ask again" answer it as desktop Mudlet's question does (`IEngine.answerSecureOffer`); "Not now" answers
  neither, and the game asks again with its next offer. A certificate a secure connection was refused for
  (`certificateRefused`) shows its names, expiry, serial number and Qt's reasons in a sheet (`CertificateQuestion`).
  "Accept and connect" turns on the game's setting for each error, `sslIgnoreExpired` and `sslIgnoreSelfSigned`
  (`RefusedCertificate.switches`, MudletCore's, Android's keys), and connects again; a certificate with any other error
  gets no such button, only "Game settings", which puts the question away and, once its sheet has gone, opens that
  game's settings and the app's (as Android's opened from a game) at the Security page's "Ignore all certificate
  errors" row (`RefusedCertificate.settingsRow`), so ignoring every error is never one tap away. A certificate put
  away, unanswered or accepted, is not asked about again until a later connection is refused, as on Android. An answer
  to the offer the engine refuses puts the offer away, as asked again at once a refusal that does not clear would loop;
  when the profile is busy as a profile loads, the engine offers it again once no profile loads. An "Accept
  and connect" it refuses leaves its question to be answered again, and is not put away.
- VoiceOver says the game's new text as it comes, while it runs, the app is not in the background and the game's "Read
  new text aloud" is on (`GameSession.announcer`): the game in front wherever the player is in the app, the list,
  Settings or Help up, as Android's `Announcer` has TalkBack say it (`FrontGameSpeech`, after what VoiceOver is saying
  of that screen, the lines that come before it ends said together), and another one an iPad's window shows (one for
  each screen, `setAnnouncer`, as windows can show the same game and one leaving keeps the other's). The lines of a
  burst are said together once the game pauses for 300 ms, and a game that never pauses every 2 s, so one is not cut off
  by the next; a burst of more than five as its count and its last three. Empty lines are skipped, and a line a script
  gags or rewrites before it is said is said as it now reads, if at all. A prompt with no line's end is said once it
  ends, as on Android. A script's `setConfig()` of "Read new text aloud" counts once the game's settings are read again,
  as on Android.
- The bottom of the game screen is `GameInputArea` (`App/Sources/Input`): the replay bar while a replay plays, the input
  line, the row of the folded Thumb pad's walking figure, the Sound button and the pinned commands, and the movement
  pad. The input line's buttons go beside its field while they leave it half the line, else on a row of their own under
  it (MudletCore's `InputLineRow`), as on a phone held upright. Return sends the line and leaves the keyboard up
  (`ReturnKeepsFocus`, as a SwiftUI field would give the focus up), so that the console keeps its height, and its place
  while it is scrolled back. What replaces the line's text puts it in the UIKit field as well (`FieldOfLine`), as
  SwiftUI leaves the field alone when its text was typed and replaced within one update, and the next key would join
  what was typed. The input line (`InputLine`) steps through the engine's
  history with its buttons and a hardware keyboard's arrows (`HistoryPosition`), completes with Tab or its button
  (`complete(_:fromHistory: false)`), a Tab with nothing to complete moving the focus on as Full Keyboard Access needs;
  with Shift, Control, Option or Command held these keys are left to what they make, such as a selection, the number
  pad's flag UIKit puts on every arrow not counting; ⌘↓ is Jump to newest while there is newer text. It shows the rest
  of the best suggestion greyed after the cursor while that is at the end of the line with nothing selected, drawn over
  the field rather than put in its text, so the keyboard and VoiceOver read only what was typed; the right arrow (the
  left one after text written from the right), a tap on it or VoiceOver's action accepts it. A line kept once sent is
  selected whole (`TypedLine.selection`), so typing replaces it, and so is a command brought back from the history while
  "Highlight history" is on. Esc selects the line too, or empties the password, then gives it up, unless something over
  the screen or on it takes Esc (`escapeTaken`: a sheet, the search, the map in front or a map's controls), as a focused
  field has a key before any key command. The History button or Control-R opens `HistorySheet`: the pinned commands and
  the history's, searched as typed, the search with the focus at once but on a phone on its side, whose on-screen
  keyboard would hide every command; a row puts its command on the line, its button sends it, and its swipes, context
  menu and VoiceOver actions pin, unpin or forget it. `CommandSuggestions` keeps one `SuggestionSession` and
  `PinnedCommands` per profile, in `Application Support/suggest`, saved as the app goes to the background. The movement
  pad (`MovementPad`: Swipe, Thumb, Classic, or Room exits, whose keys are the ways out of the player's room,
  `GameSession.roomExits`, every key while the map does not know the room, knows only ways the pad lacks or the player
  shows them all, and "no way out" for a room with none) is over the console's text by default (`MovementPadOverText`),
  where the player drags it or puts it with its move button's list or VoiceOver actions, kept as a share of the room the
  console leaves it (`PadPlace`), see-through at rest as the jump to the newest line is (`SeeThrough.padResting`),
  opaque under a finger or a pointer, with VoiceOver, Reduce Transparency or Increase Contrast, with the jump to the
  newest line kept clear of it (`JumpSpot`); or under the quick bar with "Movement pad over the text" off, while the
  console is too small to hold it whole, or while the map is in front of the text, as on Android. It hides while a
  hardware keyboard is attached, the on-screen keyboard is up, the game hides input or the window is too low
  (`PadConditions`). The Thumb pad folds into a walking figure under the input line until it is tapped, while the app
  runs. Each game's "Diagonal directions" is in the pad's design list; Game options has the pad's two switches, as the
  settings will.
- The game screen's menu brings the map and puts it away, as the title bar's map button does; it opens the search bar
  (⌘F, `ConsoleSearchBar`), which finds lines of the main console as desktop's search box does (`ConsoleSearch`; ⌘G and
  ⇧⌘G step, Esc closes it for the input line, and it opens empty), scrolls to each and says what it found to VoiceOver,
  with every match in the text marked while the bar shows (`ConsoleView.searchQuery`); and "Game options"
  (`GameExtrasSheet`):
  the game's address, the lag as desktop's latency box shows it, the emergency stop, replay recording, "Share the
  replay" once a recording is saved and while none runs (`GameSession.shareableReplay`: a copy of it from the log
  folder, made at the tap, to the share sheet, or an alert if the copy fails, as Android does), "Play a replay" (a
  picked file copied where the engine reads it, `GameFiles`) and timestamps, each switch following what the engine says,
  and an alert with why it refused a change. It lists the profile's logs (`LogList`), from its log folder in the
  engine's `profiles` folder (`GameSession.logFolder`, `LogFiles.folder`, as Android finds it), newest first, each
  opened in Quick Look or shared from a copy made at the tap, or deleted once the player confirms it, and an alert if
  the copy or the delete fails. A log deleted while the game is still writing it loses what the game writes after. The
  profile editor lists them too, under Open offline, so they are there while the game is closed, as Android's editor has
  them.
- The menu's "Select text" opens `SelectLinesSheet` (`App/Sources/GameExtras`) over the game's lines and its prompt not
  ended yet, a sheet of its own so it does not hang on how the console draws: whole lines are selected as Android's
  selection picks them (`LineSelection`, numbered by `ConsoleLine.id`, so a deleted line leaves a gap the copy skips,
  and the prompt by the id it takes once ended, as Android numbers its tail). A tap selects a line, then takes the
  selection to the line tapped; a line's context menu and VoiceOver's actions have Select from here, Select to here and
  Stop selecting. The bar copies (⌘C), shares, selects all (⌘A) and puts the lines on the command line on one line, off
  while the game hides input, and makes a trigger from the one line selected, as the line's own menu does. Copy, Put on
  command line and Make a trigger close the sheet, as they end Android's selection, and too much text for one copy says
  so and keeps the selection. The apps that take text in Android's toolbar are the share sheet's on iOS.
- A drag with a mouse's or a trackpad's button held selects whole lines of the main console, as Android's
  `mouseSelect` does (`ConsoleMouseDrag`, whose pan the scroll view's own waits for), and scrolls at the console's top
  and bottom (`edgeScroll`) once it is moved towards them. The lines say where they are only while the mouse is dragged,
  as places that change with each scroll would cost every scroll. `ConsolePlace` keeps the selection, so a game switched
  back to has it, and `LineSelectionBar` (`App/Sources/GameExtras`) stands for Android's floating toolbar, over the top
  of the text, so that the size told to the game and its scripts stays: it copies (⌘C), shares, selects all (⌘A), puts
  the lines on the command line, makes a trigger of one, but for a game played on a PC, and stops selecting (Esc), as a
  click or a tap on the text does. The input line passes its ⌘C on while lines are selected, as desktop's command line
  does. A finger selects in "Select text", as its drag scrolls. The game played through Mudlet on a PC
  (`RemotePlayView`) has the bar too.
- A right click on a line of the main console with a mouse or trackpad, or a long press, opens the line's menu
  (`ConsoleLineMenu`, `App/Sources/GameExtras`): Copy line, Share, Make a trigger from this line and Search the text, as
  desktop's console opens its menu off a link (`RightClick`), and on lines selected with the mouse Copy, of them all, in
  place of Copy line and Share; VoiceOver has Copy line and Make a trigger from this line
  as the line's actions, as TalkBack has. A mouse wheel's notches scroll the main console by desktop's rows
  (`ConsoleWheelScroll`, `ConsoleWheel`), the scroll view's own pan waiting for it to fail so a notch does not also
  scroll by UIKit's distance; a trackpad's scroll, which UIKit tells apart as continuous, stays the scroll view's, with
  its glide. A script's console scrolls by desktop's rows as well, by its rows' numbers (`ConsoleFollow`). Links' menus
  and tool tips wait for the console's renderer, which draws the runs `MainConsoleLinks` needs.
- A script's speech (`ttsSpeak()`, `IEngineHost.speakForScripts`) is said by VoiceOver while it runs and the game is in
  front or shows (`GameSession.scriptSpeech`), unless "Scripts speak through VoiceOver" is off, so it does not talk over
  VoiceOver in a second voice; a game line and speech of the same words are read once (`SpeechEchoes`), and lines
  waiting before the one it says go first. Otherwise, and in the background, the engine's own text to speech says it.
- A script's `announce()` (`IFrontend.announce`) is posted to VoiceOver from any open game while the app is not in the
  background, wherever the player is in the app (`GameSession.announce`), as Android's screen reader is told it: an
  assertive one at high priority, interrupting what VoiceOver is saying, and any other at low priority, after it, as
  Android's assertive and polite announcements are. One from a game other than the one in front starts with that
  game's name ("Avalon: …", `gameAnnounce`, Android's `game_announce`) and is never assertive, so it does not cut off
  the front game (`ScriptAnnouncement`). One that reaches the engine's control frontend, from a profile not yet given
  its game or one closed, is not said, as on Android: without its game's name it would pass for the front game's.
- Files, links and text dragged onto the main console from another app (`ConsoleFileDrop`, `ConsoleDrop`) are given to
  `dropOnMainConsole`, the files copied where the engine reads them and the first link or text as the drop's text, for
  `sysDropEvent` and `sysDropUrlEvent`, as desktop's console does; an alert says a drop was not read, or why the
  engine refused it. The game menu's "Drop files on the game…" picks files and drops them the same way at the
  console's middle, for a player who cannot drag.
- Copy, Export and Import (`App/Sources/Transfer`, Android's `ProfileCopy.kt`, `ProfileExport.kt` and
  `ProfileImport.kt`) work on the engine's files through `ProfileFiles` ("Profiles' backup and transfer" above), off the
  main actor, and `ProfileTransfers` keeps each one's state for the app, so the editor's sheet can close while a large
  profile is still written. The engine's data folder is Qt's AppDataLocation, Application Support's `Mudlet/Mudlet`
  (`AppFiles.engineData`); staging goes in a folder of the caches for each window, as an iPad's windows each have their
  transfers. The editor's Copy and "Copy settings only" ask the copy's name first, offering desktop's, and copy the
  stored password only when asked, never the proxy's. Export writes `<name>-<yyyy-MM-dd>.zip` to the caches, then offers
  the share sheet or Files (`fileMover`), so the app needs no access to the player's folders. Import picks a `.zip` in
  Files (`fileImporter`), unpacks it, and asks the name. Copy and Export are off while the game is open, as it is still
  writing its profile. Until the live engine is there, the fake engine keeps its profiles in memory, with no folders to
  copy or export. An import, and a game a link adds, forget any password a profile of the same name left in the
  Keychain, as a copy does, before its folder is in place, and refuse when that fails.
- What other apps open with Mudlet (`ProfileTransfers.opened`, from the root view's `onOpenURL`): `project.yml`
  registers the `telnet` and `telnets` schemes and `.zip` files (`public.zip-archive`, as an alternate handler). A
  `.zip`, shared or opened from Files or Mail, is moved out of `Documents/Inbox`, which backups would take
  (`AppFiles.adopt`; one that cannot be moved, or arrives while another import runs, is removed from there once done
  with), read through with the import's checks, writing nothing, and offered for its name in the import's sheet. One
  dropped on the start screen (`profileFileDrop`, Android's `ProfileFileDrop`) goes the same way, copied as the drop
  arrives into a folder of its own under the staging folder (`AppFiles.copyDropped`), removed once the import is done
  with it; a drop of more than one .zip takes none (other files dropped with one are not seen, where Android takes
  none), and one while another import runs says so. A link
  goes as desktop's handleTelnetUri (`TelnetLink.parse(_:)` reading a host iOS may hand over percent-encoded, then
  `TelnetLink.target`): to the player's profile at its address, else to one of Mudlet's games they have not added, each
  after a question that names the address; else to a new game's editor filled in from the link, which says so; one
  Mudlet cannot read as an address opens nothing and says so. The questions, alerts and sheets these raise, and the
  list's Import's sheet, show in a window of their own over the scene's (`OverlayWindow`), shown only while it has one
  up: a sheet, cover or alert already up in the scene's window, from any screen, would cover what the app's screens
  presented. In that window the root, the import's sheet and a link's editor each present while in front
  (`transferHost`). A game a link shows closes the start screen's sheets and covers (`linkShown`), which would hide it,
  and the editor when nothing in it is unsaved. A sheet raised replaces an alert showing, after a moment with nothing
  presented (`hold`), as SwiftUI drops a presentation made while another goes; the window lets a touch outside what it
  presents through, and what it holds but could not show it presents afresh once, then drops (`dropUnshown`).
- Backups (`AppBackup`, "Backup and moving to a new phone" below): `MudletApp` forgets a restore's device-only state and
  marks what no backup takes as it starts, once a launch and before any window makes the engine, and marks again as
  the app leaves active, inactive under the app switcher included, once for all its windows. The suggestions
  (`CommandSuggestions.folder`) mark their own files as they save them, and the log and credential folders keep their
  marks. A file the engine replaces as it saves away from the screen, its session or a new sign-in file, is marked
  again as that save ends, at its status `save` (`BackgroundSession.saved`), the save as the time runs out included.


## Backup and moving to a new phone

iOS's backups (iCloud Backup, and a Mac's or PC's) take all of the app's `Documents` and `Library` but
`Library/Caches`, and a new phone set up from one, or from the old phone directly, gets what a backup has.
`UserDefaults` is one file in `Library/Preferences`, and goes whole. A file or folder marked `isExcludedFromBackup` goes in none. Android tells a
cloud backup from a transfer to a new phone and sends some data to the new phone alone (its `docs/architecture.md`,
"Backup and transfer to a new phone"); iOS has one list for both, so that data goes nowhere here
(`docs/divergences.md`, "A backup and a new phone take neither the logs nor the command suggestions").

`BackupScope`, in `Packages/MudletCore/Sources/MudletCore/Profiles`, is what goes, after Android's
`data/BackupScope.kt`:

| Data | Backup and new phone | Android: cloud / new phone | Why |
|---|---|---|---|
| `mudlet/`: profiles, scripts, packages, maps, media, `Mudlet.ini`, fonts | yes | yes / yes | the player's games |
| a profile's older dated saves in `map/` and `current/` | yes | no / yes | Android's cloud keeps 25 MB an app; an iCloud backup has no quota of its own |
| `fonts/`: the fonts added for the game's text (`FontStore`) | yes | no / yes | the player's choice. Android's cloud keeps 25 MB an app, which one font can be more than |
| `mudlet/profiles/<name>/log/` (logs and replays) | no | no / yes | the game's text, and what the player sent |
| the suggestions' folder but the `*.pins`: `<profile>.txt` | no | no / yes | learned from what the player typed and the game's lines |
| `<profile>.pins` (pinned commands) | yes | yes / yes | the player's own choice |
| `UserDefaults`: each `AppSetting`, `gamesAwaitingDefaults` | yes | yes / yes | the player's settings: Android's `settings` |
| `UserDefaults`: `startSizes`, `packageUiShown:<profile>` | forgotten | no / no | this device's screen and engine: Android's `engine` |
| `UserDefaults`: `ptbLastCheck`, `ptbNewestVersion`, `ptbDismissedVersion` | forgotten | no / no | what this device asked: Android's `ui` |
| `UserDefaults`: `notificationsDeclined` | forgotten | no / no | Not now to this device's notifications: a new phone asks again, as its iOS has no answer either. Android's `ui` |
| `UserDefaults`: `appRun`, `appRunBoot`, `engineStoppedAnswered` | forgotten | no / no | how this device's last run ended, and the answer to the notice of it (`AppRuns`). Android's `ui` has the answer |
| `UserDefaults`: `hiddenGames`, `movementPadOverTextX`, `movementPadOverTextY`, `movementPadDiagonals:<game>`, `consoleZoom:<profile>:<console>` | yes | no / no | the player's own choices (`docs/divergences.md`). Android's `ui` and `engine` |
| `UserDefaults`: `mapAutoDownload:<profile>` | yes | no / no | the profile's first map, already decided: the map goes with the profile, and the game's offer is not to be decided anew. Android's `engine` |
| `UserDefaults`: `callout:<id>:dismissed`, `callout:<id>:shown`, `gameTourShown` | yes | no / no | what the player has been shown: the same player has it once. Android's `ui` |
| `UserDefaults`: `installRun` | yes | (none) | that this install has run (`AppEngine.installRunKey`): nothing on a new phone needs it to be otherwise |
| Keychain `org.mudlet.mudlet.profiles` (`PasswordStore`) | no | no / no | kept on this device only |
| `mudlet/credentials/`: Mudlet's own sign-in tokens and passwords, and their key | no, and forgotten | no / no | see below |
| `profiles/<name>/password`, `irc_password`, `encryption_key`, `passwords/`, `reconnect` | no | no / no | desktop's secrets and sign-ins (`ProfileArchive.credential`) |
| `engine-session.json`, `engine-stopped` | no, and forgotten | no / no | this device's engine runs: restored, a new phone would reopen and reconnect games at its first start, or keep the engine stopped |
| `on-this-device` | no | (none) | its absence tells a restore |
| `last-crash.json` (`CrashReports`) | no | (none) | this device's crash |

`BackupScope.excluded` lists what is there to mark, and `markExcluded` marks it. A mark is the file's own, and a file
saved by replacing it, as the engine's and the suggestions' are, loses it. `SuggestFile` marks a suggestions file
(`backedUp` false) before it renames it into place, so each save keeps it out. Unlike Android's list of what goes,
this is a list of what stays, as iOS takes everything unmarked, so a file added later goes until it is named here.

`UserDefaults` cannot be marked, so what is this device's alone is forgotten as the app starts on data it did not
write: `forgetIfRestored` finds no `on-this-device` in the engine's data folder, removes the device-only keys
(`BackupScope.deviceOnly`), the engine's state and Mudlet's credential store, should a file saved since the last
mark have gone with a backup, and writes the marker, marked at once. A first start finds none either, and has
nothing to forget.

The app, which is to do it from its first release (a release that adds it later forgets each phone's state once):

- At each start, before the engine starts and anything reads those keys:
  `BackupScope.forgetIfRestored(dataFolder:defaults:)`, then `BackupScope.markExcluded(dataFolder:suggestionsFolder:)`,
  with Qt's AppDataLocation, `UserDefaults.standard` and the suggestions' own folder, which holds nothing else.
- As it leaves the screen: `markExcluded` again, as a save replaces files. `AppBackup` marks as the app leaves active,
  and again as each of the engine's saves is answered (its status `save`), leaving the front's, the one as it goes to
  the background and the one as the time runs out, through `BackgroundSession.saved`.

Mudlet's credential store, the sign-in tokens and passwords it keeps itself with the key that encrypts them, is in
`mudlet/credentials/` (`MudletApp::credentialFilesRoot()`), not in QtKeychain: the engine chooses Mudlet's folder, and
off Android a chosen folder keeps its passwords in files (`chosenRootKeepsPasswords`). Android's engine gives them to
QtKeychain and its KeyStore, which its backup leaves out. QtKeychain would be no better here: its Apple backend
(`keychain_apple.mm`, at Mudlet's submodule) sets no `kSecAttrAccessible`, so its items would have iOS's default,
`kSecAttrAccessibleWhenUnlocked`, which an encrypted backup, as iCloud's always is, and a new phone take; a Mudlet that
used it here would need a patch writing them `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.

After a restore no profile has a stored password, as on Android: the game's own prompt asks, and the player types it
in.

`SettingsCatalogue`, beside them, is the settings screens' pages and rows as data, Android's `settingsCatalogue` in its
order and without strings: each `SettingsPage` (`forGame`, or the app's own; `sharedByGames` ones are not among "New
games"), and each `SettingsRow` with its kind (a switch, one of a few options, a number on a slider or typed, some text,
a colour, one of many, an action, the app's language), its setting, whether only a game's page has it and when it shows.
A row's `id` is its setting's key, or Android's key for an action and for the app's language (`appLanguage`). Its tests
hold each of Mudlet's settings to exactly one game page. `App/Sources/Settings` renders it: `SettingsView`, the pages in
sections (each open game's, "New games" unless opened from a game, the app's) with a search over each row's label, hint,
keywords and options; `SettingsPageView`, one page's rows in a `Form`; and `SettingsText`, the app's strings for each
row by its `id`. A `SettingsOwner` is whose values a page changes: `AppSettings` for "New games" and the app's own
pages, `ProfileSettings` for an open game's. The start screen's navigation bar opens `SettingsView` with the pages of
every open game that has loaded, "New games" and the app's; the game menu's Settings opens the game's pages and the
app's, as Android's game menu does, and the refused certificate question's "Game settings" opens them at its row. Each
owner's values are read again as they are to be shown (`SettingsOwner.reread`), as a script or the movement pad's own
menu may have changed them, but a game's not while a profile loads, which the engine's answer would wait for. A game
added in the app is given the "New games" values as it first loads (`ProfileSettings.loaded`).

`settingsScreen` always presents `SettingsView` as a full-screen cover, never on the caller's stack: the start screen is
a split view's sidebar, whose size class is not the window's, and an iPad sheet is a compact form sheet. Inside, the
view follows its own width: a stack of its own at compact width, a sidebar beside the page at regular width, Close
(and Escape) on whatever is on screen. `SettingsNavigation` keeps the page chosen across a change of width, and the
search is the view's, so resizing a window does not start the settings again. A typed field that is not kept says so
as the focus leaves it, once, not when its row scrolls off (`SettingsTyped.announcesNotKept`).

## The About screen

`App/Sources/About/AboutView.swift` is "Help and about": the version, desktop's Help menu's pages, the source code,
Qt's notice and the licence list `Licences.parse` reads, each component opening its licences' full text
(`LicenceView`). The list is `App/Resources/Licences/notices.json`, written by hand, and `qt-third-party.json`, the code
from others inside Qt, which a script writes, and each licence's text `App/Resources/Licences/texts/<SPDX id>.txt`;
Xcode copies them to the top of the app's bundle. `AboutTests` checks the list reads and has a text for every licence it
names; [`licences.md`](licences.md) says how to change it, and what holds it to what the app ships.

Every row that opens a web page is a `Link`, so VoiceOver says it leaves the app. At regular width a licence's text
keeps to UIKit's readable width (672 points at the default text size, scaled with Dynamic Type), centred by
`.contentMargins` where that leaves more than the list's own margin, which any length would replace. Qt's LGPL notice
and the link to Qt's source are constants of `HelpLink`, so no list the app fails to read takes them away; `AboutTests`
holds the list's Qt entry to them. `AboutView` pushes `LicenceView` onto whatever navigation stack presents it, and
does not make one of its own.

The start screen's top bar and the game menu open it, as on Android, so help is in reach from inside a game:
`aboutScreen(isPresented:engine:)` presents it as a sheet in a navigation stack of its own, with Done, which Escape also
presses. A keyboard opens it by the app's Help menu, Shift-Command-H, which `GameCommands` holds: the start screen and
the game screen each offer `openAbout` as a focused scene value, and whichever SwiftUI takes presents the sheet over
itself, unless something is presented over that screen (`CoverProbe`): SwiftUI drops a sheet asked for under another and
leaves its flag set, so About would not open again.
Android's engine lines ("Engine: Mudlet x", the commit it was built from) and its link on rebuilding the app with
another Qt wait for the app to run on the engine: until then there is no engine whose version a line could give, nor an
app with Qt in it to rebuild.

## Telnet links

`TelnetLink` (`Packages/MudletCore/Sources/MudletCore/Profiles`) reads a `telnet://` or `telnets://` link as desktop's
parseTelnetUri does, as Android's: the host in its ASCII form, lower case, so a look-alike Unicode name shows as what it
connects to; port 23, or 992 for `telnets://`, which takes no IP address, as a certificate names a host; the user name
kept and a password dropped. Anything else is refused, and so, unlike on Android, is a host inet_aton would read as an
address written another way ("010.0.0.1" is 8.0.0.1, "0x7f.0.0.1" is 127.0.0.1), which would show one address and
connect to another. It finds the profile the link is for, the last used at its address, a `telnets://` link only one
that connects securely; the game of Mudlet's at any of its hosts, through `TelnetLinkGame` until the app has a games
list; or names a new profile after the host, as desktop does. The host is read as desktop's `QUrl::toAce` reads it, UTS
#46 with nontransitional processing, as on Android. Foundation on Linux has no IDNA, so `IDNA` holds the part a host
needs: nameprep's case folding, NFKC and prohibited characters (not its bidi rule), RFC 3492's Punycode, and STD3's
letter-digit-hyphen and length rules. ß and final sigma are kept (`straße.de` is `xn--strae-oqa.de`), capital sharp s is
ß, and a zero width joiner or non-joiner is kept where RFC 5892's CONTEXTJ rules allow it (after a virama, or a
non-joiner between Arabic-type letters that join across it) and refuses the host elsewhere. In a host typed with any
non-ASCII character, a label with "--" third and fourth is refused, one in ASCII too (`r3---sn.bücher.example`), but for
an `xn--` one in ASCII; a host typed in ASCII may have them (`r3---sn.example`). Two hosts desktop takes are refused on
Android alone: one with "_" in a label (`my_game.example.com`), ASCII or Unicode, and one typed with any non-ASCII
character that has an `xn--` label standing for no valid name (`xn--zz.bücher.example`). "_" makes no host an address,
as inet_aton reads no number with one. Qt's looser reading of the CONTEXTJ rules takes a few hosts the app refuses
(`docs/divergences.md`, "A telnet link's host with a joiner Qt takes but RFC 5892 does not"). An IPv6 link matches a
profile at the same address however it is written, and names a new one with "-" for its ":". What a link opened from
another app does is under "The app".

## Playing through Mudlet on a PC

Being built (#309), and in no release yet, only in debug builds and the one to try it with
([`remote-play.md`](remote-play.md)): this device as the screen of a Mudlet running on the player's PC or server, which
keeps the game, the triggers and the scripts, over a WebRTC data channel. Android's
[`docs/protocol.md`](https://github.com/Mudlet/android/blob/dcd207f87060c256818c240bae356ee03427bfcb/docs/protocol.md), "Playing through Mudlet on a PC",
is the format both ends speak (Mudlet/android#367, followed at dcd207f; desktop's end is Mudlet/Mudlet#13425, at
ff2efa6; neither is merged). `Packages/MudletCore/Sources/MudletCore/Remote` has all of it but the network, which is
`Packages/MudletRtc`'s, and the screen:

- `RemotePairing` reads the pairing link desktop's "Play from your phone" makes, and refuses one with any part that
  cannot be used, or an introducing server not reached over TLS (but for one on this device, as in the tests). It
  makes the proof an offer carries: the HMAC of this device's own certificate fingerprint under the pairing's secret.
  The secret is in none of its descriptions, so no log has it. Off Apple's platforms, for the tests alone, the HMAC
  is `LinuxSHA256`'s, as CryptoKit is not there.
- `RemoteSDP.fingerprint` reads the certificate a session description holds its sender to, which must be the paired
  PC's. It takes a description with one fingerprint only, however a second is written, as DTLS might be held to the
  other: that check is what keeps out an introducing server that answers for the PC.
- `RemoteMessage` and `RemoteRequest` are the messages: what desktop's `TRemoteEngine` sends and takes, not the rest of
  the engine's protocol. A message this app does not know is left; one that cannot be read ends the connection, as on
  Android. Qt writes half of a surrogate pair as an escape on its own, which Foundation reads as no JSON: it is made
  U+FFFD, or the line, sent again at each reconnect, would end every one.
- `RemoteLink` keeps a channel to the PC while it is started, as Android's `EngineLink` over its `RemoteConnector`: it
  says `hello` with the last line it has, so a return to the app brings only the lines missed; pings, and gives up a
  path gone quiet, which WebRTC notices only after 18 to 30 s; and waits longer after each failed attempt, up to 30 s.
  A phone told that another has taken its place leaves it there until the player asks for it back, or comes back to the
  screen here. How a channel is opened is `RemoteWayIn`'s alone. `RemotePlay` starts and stops it with the screens.
- `RemoteEngine` is the game open there as an `IEngine`, so the game's screen draws it as it does one of this device's.
  It refuses what the PC does not serve (the map, windows, scripts, packages and settings). Lines keep numbers of
  their own when Mudlet is started again there, as the PC counts each run's from 1 and the console knows a line by its
  number. A masked input line stays masked while there is no channel, as the rest of a password may be typed on. Until
  `isCaughtUp`, on each channel, the lines are ones missed and the statuses may be old, and nothing the
  player does goes: only then has the PC said which game is in front there and whether it hides input. What no
  frontend's call says, such as that a command went nowhere, comes as its `Notice`; at `newRun`, the screen is to begin
  its `ConnectionWatch` again. `frontJustChanged` tells how another game's connection stands from a change of
  the last one's: the PC answers a ping, sent as the game in front changes, only after it has said that. The screen asks `isCaughtUp` before it reads lines out as news or takes a line as sent.
- `RemotePlay`, as Android's, keeps the one pairing in the Keychain, with the passwords, and the game on that PC, whose
  channel is open while any screen shows it. Another pairing, or forgetting this one, drops that game here; the PC keeps
  it going. The app reads it, and takes a new pairing, only once `installRun` is set: until
  then the Keychain may hold an earlier install's, and is still to be emptied.

The screens are in `App/Sources/Remote`. The list of profiles opens them, where the build has them, over
`AppEngine.remoteGame`; the UI tests' screens (`UITestScreens`) show them over `ScriptedPC`, a PC that says what it is
given:

- `RemoteGame` holds `RemotePlay` with the `GameSession` that draws the game there, kept while the screens come and go.
  Another run of the PC's Mudlet, and lines it no longer has, are told as lines of the app's own among the game's.
- `PairingScanner` looks for the pairing link in the QR codes the camera sees, over `DeviceCamera` (AVFoundation) or, in
  the tests, `ScriptedCamera`. The scan is this app's own, as another app's camera would be given the secret.
- `RemotePlayView` is the pairing by a scanned or pasted link until there is one, then the game: how the channel stands
  and what to do about it, the text, and the input line. It closes the channel in the background. A line sent before the PC has said
  what is in front there stays on the input line, and VoiceOver reads only what comes after the lines missed.

`Packages/MudletRtc` is the network, over libdatachannel's C interface (`CDataChannel`). The app links it only
where `REMOTE_PLAY` is set; in a release its sources are empty, so no OpenSSL is in it (`docs/release.md`, "Export compliance"):

- `RtcPeer` is one connection with its data channel, a `RemoteChannel`. libdatachannel calls back on threads of its own,
  naming a connection by a number it never uses again, so a call about one already closed finds nothing. Closing is
  handed to another thread, as it waits for the callback under way.
- `IntroducedWayIn` is the `RemoteWayIn` that Android and desktop speak: this device's offer with its proof goes to the
  PC, and the PC's answer comes back, through a `RemoteIntroducer`. It takes an answer only with the paired
  certificate's fingerprint, and libdatachannel then holds the encryption to that certificate. Each end asks one of
  Google's public STUN servers for the address the internet sees it at, which that server then knows.
- `WebSocketIntroducer` is the `RemoteIntroducer`: the introducing server
  ([Mudlet/remote-play-introducer](https://github.com/Mudlet/remote-play-introducer)) at the address the pairing link
  carries. The Mudlet project is to host one, which has no address yet, so the app has none of its own. It passes the
  offer and the answer, and never the game: where no direct path is found there is no relay. It is over URLSession's
  WebSocket, which trusts the authorities iOS does; in the tests on Linux, over libdatachannel's.
- `Scripts/build.sh` builds libdatachannel 0.25.0 and OpenSSL for iOS from pinned sources, without media or WebSockets;
  on Linux, for the tests, with WebSockets and against the system's OpenSSL. It is OpenSSL as over Mbed TLS that libdatachannel takes a client that shows no certificate; the script's comment says where.
  CI's jobs that build the app take it from `.github/actions/rtc`, which caches it.
- The tests connect it to `LoopbackPC`, a PC's end in the same process, on Linux and on an iPhone, and on Linux to
  Android's fake PC, `Native/FakeRemotePc.cpp`, with an introducing server in it. That file is Android's unchanged, which
  `Scripts/check-fake-pc.sh` checks at the commit it names, which moves with this section's: change it there first.
  `Scripts/start-introducer.sh` runs the introducing server itself on this machine, at the commit it names, and on Linux
  a test has it introduce the two. Nothing is sent to a deployed one.

## A script's requests

What a script asks of the device, in `App/Sources/ScriptRequests`, as Android's `ui/game/ScriptRequests.kt`:

- **The clipboard** (`ScriptClipboard`): `getClipboardText()` and `setClipboardText()`, through `AppEngine`'s
  `clipboardText()` and `setClipboardText(_:)`, use `UIPasteboard` on the main actor, where `IEngineHost` is
  called. iOS may ask the player whether the app may paste, and the script waits while it asks; a read gives empty if
  they say no, and `hasStrings` is checked first so an empty clipboard asks nothing.
- **A file** (`ScriptFileRequests`): the engine asks with `IEngineHost.filePick(id:folder:title:location:)` and goes on;
  the app answers later with `IEngineControl.answerFilePick(id:path:)`. `AppEngine.filePick` gives it to `ask`, and
  `filePickEnded` to `drop(id:)`. `ask` holds the pick, shown as a prompt with the script's title, then `.fileImporter`,
  from whatever screen is up, as Android's shows from its activity: in a window over the scene's (`OverlayWindow`, which
  the transfers' window uses too), as a sheet or cover up in the scene's window, the script library's included, would
  leave a screen under it unable to present. Each scene has one (`RootView`'s `.scriptFileRequests(_:)`); the pick shows
  in the scene in front last made active as it began, else the last made active (`shownIn`), and moves to another only
  if that one is disconnected, or is in the background once another is in front (not while the whole app is), and is
  answered "" if its picker went with it, or if nothing could be shown there, after one try more (`held`, then
  `dropUnshown`). The file is copied inside its security-scoped access with `ScriptFiles` into `location`, which must be
  within the app's Application Support, the engine's `AppDataLocation`; the answer is its path, or "" for a cancel or a
  failed copy, which an alert tells the player of. Each answer is given synchronously from the prompt's button or the
  picker's own callback, the copy included, or from the main run loop's timers and its scenes' notifications as they are
  posted, never after an `await` or from a `Task`: a pick asked during a main-thread call into the engine holds that
  call, which runs the main run loop nested, where a job queued for the main actor may never run ("Host requests"). The
  window over the scene's follows and checks what it shows from the run loop too, in its common modes. A folder is
  answered "" at once. A newer pick replaces a pending one, which is answered "". The prompt waits while the alert that
  a file could not be copied shows, as a view shows one alert at a time. `drop()` ends a pick unanswered, as the engine
  ends its own with "" when it stops; nothing else calls it yet, as the app never stops its engine while it runs.
- **A web page** (`ScriptWebPageOpener`, `AppEngine.webPages`, which `openWebPage(_:)` asks): `ScriptWebPages`
  decides, with `UIApplication.open` as the opener while a game screen with `.opensScriptWebPages(_:)` shows in an
  active scene: each screen's own, as each of an iPad's windows has a phase of its own. A screen's `scenePhase`
  coming back to active calls `resumed()`; a screen appearing does not. `UIApplication.open` says only later
  whether the page opened, so the script gets true once the page is handed over, and a page iOS could not open
  gives the turn back
  (`docs/divergences.md`, "A script's file dialog and web pages").

## The notices as the app starts

iOS tells an app nothing as it ends a suspended one, nor as the app crashes, so each run records where it is, with when
the device started (`Packages/MudletCore/Sources/MudletCore/Game/AppRuns.swift`): in front, away with games connected or
not, or ended, as the scene moves and as iOS sends `willTerminate`. The next run reads it as it starts
(`App/Sources/Notices`). One that ended away with games connected was stopped by iOS, or closed from the app switcher
once away, which iOS does the same way, and the app explains it once, as Android's `EngineStoppedExplanation`; a crash
while away ends the run the same way, but for iOS's report of it (below). One that ended in front since the device last
started crashed, and the app offers to report it: Report opens Report a problem over the window that showed the offer
(`LaunchNotices.reportIn`, `App/Sources/Support/CrashReport.swift`), as Android's opens its Report screen. The games
connected are the engine's (`LaunchNotices.follow`). A report says how the last run ended (`AppRuns.Ending.reported`),
and the Mudlet its engine is (`EngineInfo`), as Android's says its processes' last exits. A UI test's run
(`-resetForUITests YES`) shows neither, as XCTest ends each run the way a crash does, nor does a UI test's relaunch
keeping the app's state (`-appRun ended`). The device's start is the kernel's boot time (`LaunchNotices.bootedAt`), not
one made from the uptime, which stops while the device sleeps.

A device's iOS also keeps a report of each crash, its stack among it, which MetricKit hands the app within moments of
its next start (`CrashReports`, never on the simulator). The newest is kept in `last-crash.json`, on the device alone
and in no backup, and Report a problem holds it under the header, as MudletCore's `CrashReport` reads it: the versions,
the exception and why the run ended, and the stack of the thread that crashed, as offsets that
`App/Scripts/read-crash.py` names. An exception's message, which may name what is the player's, is left out. A start
after a run that ended away waits two seconds for one (`LaunchNotices.reportWait`), then offers the crash for a report,
or explains that iOS stopped the app: shown first and then replaced, neither would show. Either waits for what else is
up by then, asked by the start or opened by the player, to close. A crash's report that comes before the player has been
told is still offered, and one after that is in the next problem report, or in the one open. A report's times are not
compared with the last run's, as Apple does not say what they mean for a crash: one that iOS hands over a start late can
be offered in place of the notice that iOS stopped the app. `build-ipa.sh` puts the commit it builds in the app
(`MudletCommit`), which a report's header names, as every build has the same version.

Feature callouts (`App/Sources/Notices/FeatureCallouts.swift`) point out a control once the player could use it, under
desktop Mudlet's rules (`CalloutRules`), kept in `UserDefaults` (`StoredCallouts`), each with Got it. A screen marks the
control with `.featureCallout(_:wanted:place:)`; callouts wait while `calloutsHeld` is set in the environment, as it is
while a launch notice or the tour shows. The game screen has one (`Feature.gameSwitching`): once two games are open, as
Android's, and never over what the screen presents. It goes for good with Got it, the game switcher shown (from the title,
the game menu or the menu bar) or a game picked in it, a switch by the title's swipe or keys, or another game brought
to the front from the start screen, as on Android.

A callout is a popover at its control (`CalloutPlace.popover`), or a card under the top of the view it is on
(`underTop`). The popover is modal, as SwiftUI's popovers are: it takes the keyboard's focus, a tap elsewhere only
hides it, Return is its Got it, and VoiceOver moves to it. That suits a control the player is not typing at. The game
screen's callout is the card instead, under the title, as Android's is under the game's name: the input line keeps the
keyboard, Return and VoiceOver's focus, and VoiceOver says the callout as it appears. It is put on the screen's content,
not the title, as a toolbar item's overlay is cut to the navigation bar. The UI tests hold callouts back with
`-calloutsDismissed YES` (`UITestCase.noCallouts`) but for their own: `GameSwitcherUITests` for the game screen's, and
the notices gallery's stand-in (`-noticesGallery callout`, in debug builds) for the popover.

The game screen's tour (`App/Sources/Notices/GameTour.swift`) is desktop Mudlet's, as Android's `GameTourHost`. The
detail column's `NavigationStack` (`RootView`) takes `.gameTour(held:)`, over the stack rather than inside it, so that
it dims and holds the navigation bar too; it is held, as Android's, while the notifications' explanation asks first, and
while a launch notice holds the callouts. The game screen marks the controls the steps point at with `.tourTarget(_:)`:
the console, the input line, the scripts button and the menu with Settings. The tour asks where each is as it draws a
step (`TourTargets.frame(of:)`): the view the mark puts behind the control, or, from iOS 26, the title bar's own item,
as that bar draws a toolbar's buttons itself and SwiftUI does not know where. The tour waits too for a game screen to be
on screen with nothing it presents over it (`tourScreen(ready:)`), so the start screen alone, Help and about, or the
settings over the game, never have it start under them. A card per step sits at the other end of the screen from the
control, which is lit through the dimmed screen; the screen under it takes neither touches nor keys, and VoiceOver reads
the card alone, moving to each step's title. Words too tall for the card scroll, each step from its top, with the
buttons in sight under them. It shows once (`GameTourShown`), the first time a game's screen is up, and again after Help
and about's Take a UI tour calls `GameTourShown.takeAgain()` and closes, as Android's does: the host reads the key
through `@AppStorage`, so it starts once the game screen is uncovered, or at the next one opened. From the start screen
that brings the game in front up, or says that the tour waits for a game. The UI tests hold it back with `-gameTourShown
YES` (`UITestCase.noGameTour`), but for its own; the notices gallery (`-noticesGallery tour`) keeps a stand-in screen
for the steps' UI tests.

That a changed setting waits for the next connection (`App/Sources/Notices/ConnectionNotices.swift`), as Android's
`SettingsNotices`, is shown by the settings (`SettingsView`, over all its pages and the search) with
`.nextConnectionNotice(_:)` over its games' `ProfileSettings`, in a toast (`.toastNotice`): a message at the bottom that
VoiceOver reads, with Close, gone after eight seconds, or only by Close while VoiceOver is on. Its UI tests use
`-noticesGallery connection`, with `-toastStays YES` for a toast that stays as for VoiceOver.
