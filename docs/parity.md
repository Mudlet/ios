# Parity with Mudlet for Android

Mudlet for Android ([Mudlet/android](https://github.com/Mudlet/android)) came first. This table lists its areas, from
its `docs/architecture.md` and `docs/plan.md`, and where iOS is with each. "Android commit" is the commit of
Mudlet/android a port was taken from, so a later change there can be found with
`git log <commit>..main -- <path>` and carried over.

Status is "not started", "in progress", "done" or "not on iOS" (with why).

## Foundations

| Area | Android | iOS | Status | Android commit |
|---|---|---|---|---|
| Engine contract | `native/api/` | `Packages/MudletCore/Sources/MudletCore` (`IEngine`, `IFrontend`, `IEngineControl`, `IEngineHost` and their types) | done | 9e9427083c |
| Fake engine for tests and previews | `native/tests/` fake game server | `Packages/MudletCore/Sources/MudletCoreTesting` | done | 9e9427083c |
| Socket protocol and `EngineLink` | `:protocol` `Protocol.kt`, `EngineLink.kt`, `LineFrames.kt` | none: the engine is called directly | not on iOS: the engine runs in the app's process | - |
| Engine host (libmudlet through `THeadlessSession`) | `native/enginehost/` | `Engine/` | not started | |
| Engine process lifecycle | `:engine-service` | none | not on iOS: one process | - |

## Logic without the engine (`Packages/MudletCore`)

| Area | Android | Status | Android commit |
|---|---|---|---|
| Command suggestions, their session and pinned commands | `:suggest` | not started | |
| Script windows' state and layout | `:protocol` `ScriptWindows`, `WindowLayout` | done (`Scripts/Windows`: `ScriptWindows`, `WindowLayout`) | 9e94270 |
| Packages' interfaces on a phone | `:protocol` `PackageUi` | done (`Scripts/Windows/PackageInterfaces.swift`) | 9e94270 |
| Labels: style sheet, rich text, links, gauges | `:protocol` `LabelStyle`, `RichText`, `LabelLink`, `Gauge` | done (`Scripts/Windows`: `LabelStyle`, `RichText`, `LabelLink`, `Gauge`) | 9e94270 |
| Button bars, button style, commands' menu | `:protocol` `ButtonBarLayout`, `ButtonStyle`, `CommandMenu` | not started | |
| Map fit, zoom notches, map behind text | `:protocol` `MapFit`, `ZoomNotches`, `MapBehindText` | not started | |
| Console zoom and cells | `:protocol` `ConsoleZoom`, `ConsoleCells` | not started | |
| ANSI colours and runs for the console renderer | `:app` `ui/AnsiText.kt` | not started | |
| Settings model | `:app` `data/Settings.kt` | not started | |
| Profile list logic | `:app` `ui/profiles/` | not started | |
| Input history | `:app` `ui/game/` | not started | |
| Script library, Lua field, Variables view and error console logic | `:app` `ui/scripts/ScriptTree.kt`, `LuaEditing.kt`, `ScriptItemsClient.kt`, `VariablesClient.kt`, `ErrorConsoleClient.kt`, `:protocol` `Variables.kt` | done | 9e94270 |

## Features (Android's `docs/plan.md` lanes)

| Area | Status |
|---|---|
| Main console, links, lines changed after shown | not started |
| Script windows on the game screen | in progress: consoles, text boxes, docks, MXP frames, scroll boxes, gauges for VoiceOver, and labels with their style sheets, rich text, images, SVGs, links, tool tips and live regions (`App/Sources/ScriptWindows`, from Android's `ui/game` at 9e94270). Not yet: touches on a label as Mudlet's pointer events (tap, double tap, long press as the right button, drag, a pointer's enter, move and leave), so a clickable label is a button VoiceOver names but cannot press; a clickable label's 44-point touch area; its tool tip on a long press (only where a pointer rests, `.help`); a link's own colour where its text sets one (SwiftUI draws a link in the tint); a movie's animation (as on Android, its still) |
| Profiles: list, editor, backup, move to and from desktop | not started |
| Copy, search, timestamps, lag | not started |
| Hardware keyboards and key bindings | not started |
| Display and input settings | not started |
| Sound, music, text to speech | not started |
| Map, map files, map settings, areas, map download | not started |
| Script editor, error console, variables | in progress: the logic is in `Packages/MudletCore/Sources/MudletCore/Scripts`; the screens are not started. Android's other editor designs (Workbench, One page, Recipes) are not ported; the current one comes first |
| Package manager | not started |
| Lua functions that need the app (clipboard, file dialog, web pages, speech) | not started |
| Emergency stop and replays | not started |
| Telnet links | not started |
| Connection security: TLS, secure port, proxy | not started |
| Movement pad | not started |
| Translations | not started |
| Help and first steps | not started |
| Report a problem | not started |
| Release on the App Store | not started |
