# Architecture

Mudlet for iOS runs in one process. The engine, libmudlet with Qt as on Android, runs in the app itself, on the main
thread, and the Swift app talks to it through direct calls: there is no socket and no JSON between them, as there is
on Android, where the system can freeze the UI's process but not the engine's.

| Where | What |
|---|---|
| `App/` | The Xcode app: SwiftUI screens, the console renderer, settings and the profiles' passwords. Its section here comes with it. |
| `Packages/MudletCore/` | A SwiftPM package that builds and tests on Linux and macOS: the contract between the app and the engine, the fake engine, and the logic that does not need either (Android's `:suggest` and the parts of `:protocol` not tied to the wire, as they are ported). |
| `Engine/` | libmudlet and Qt for iOS, and the C++ side of the bridge that implements the contract. Its section here comes with it. |

```
App (SwiftUI) ── codes against ──> MudletCore's IEngineControl, IEngine
      ^                                     ^
      | implements IEngineHost, IFrontend   | implemented by
      |                                     |
      └──────── called back by ──────── Engine (Swift over C++ interop -> native/api -> libmudlet)
```

Tests and SwiftUI previews put `MudletCoreTesting`'s `FakeEngineControl` and `FakeEngine` where the engine goes.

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

- **Threads.** The four protocols are `@MainActor`. Qt's event loop runs on the main thread on iOS, so the engine
  calls the frontend there and is called there; nothing crosses threads.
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

- `FakeEngineControl` keeps profiles in memory and opens each as a `FakeEngine`, telling its `IEngineHost` as the
  engine would: `profileOpened` with `starting`, then `loaded`, then a connect if asked.
- `FakeEngine` plays a `FakeGame` to its frontend, synchronously: a greeting on `connectTo`, a login that hides input
  for the password, an answer to each command (echoed in Mudlet's command colour), lines into script windows, a
  button bar whose buttons send their names, and a game that closes the connection. `FakeGame.demo` has one of each.
  What it does not model throws an `EngineRefusal` naming the call.
- `FakeText` builds a line and its `ColorRun`s from coloured parts.
- `RecordingFrontend` and `RecordingEngineHost` keep every call for a test to read back.
