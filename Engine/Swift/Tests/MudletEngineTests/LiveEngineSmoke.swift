// What the Swift app's engine, LiveEngineControl, shows of the fake game (Engine/tests/fake_telnet.py): the checks
// Engine/tests/EngineSmoke.cpp makes of the bridge, made again where the app meets it, on the main actor through
// MudletCore's protocols. LiveEngineTests runs it on the iOS simulator, LiveEngineSmoke as a program on Linux.

import Foundation
import MudletCore
import MudletCoreTesting
import MudletEngine

/// Opens a profile against the fake game through LiveEngineControl and checks what the app would see, saying each check
/// on report. Returns the number that failed.
@MainActor
func runLiveEngineSmoke(host hostName: String, port: Int, configDir: String, report say: (String) -> Void) -> Int {
    var failures = 0
    @discardableResult
    func check(_ ok: Bool, _ what: String) -> Bool {
        say((ok ? "ok: " : "FAILED: ") + what)
        failures += ok ? 0 : 1
        return ok
    }

    /// Turns the main run loop, which delivers the engine's events, until the condition holds or the time is up
    func wait(seconds: TimeInterval, until condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition() && Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    let host = RecordingEngineHost()
    let answering = ReenteringHost(host)
    // As the app makes it: the control first, its host with it, then the start
    let control = LiveEngineControl(configDir: configDir)
    answering.control = control
    control.start(host: answering)
    say("engine started on its own thread")

    // What the engine tells of itself as it starts, through the bridge to the app's IEngineHost on the main actor
    func engineStatus(_ key: String) -> String? {
        host.events.reversed().lazy.compactMap { event -> String? in
            if case let .engineStatus(eventKey, value) = event, eventKey == key { return value }
            return nil
        }.first
    }
    check(wait(seconds: 30) { engineStatus("platform") != nil }, "the engine's statuses arrived")
    check(engineStatus("engineKind") == "libmudlet", "engineKind: \(engineStatus("engineKind") ?? "none")")
    // Mudlet's own files go in mudlet/ there, as on Android
    check(engineStatus("configDir") == configDir + "/mudlet", "configDir: \(engineStatus("configDir") ?? "none")")
    check(engineStatus("platform") == "offscreen", "platform: \(engineStatus("platform") ?? "none")")

    // What takes a profile's requests before any profile opens
    if let idle = control.defaultSession() {
        check(idle === control.defaultSession(), "defaultSession() is the same session each time")
        check(idle.checkLua("if then") != nil, "checkLua through the default session finds bad Lua")
        do {
            _ = try idle.settings(["autoClearInputLine"])
            check(false, "settings through the default session refuses while no profile runs")
        } catch {
            check(error.reason == "no profile running", "the default session answers for itself: \(error)")
        }
    } else {
        check(false, "defaultSession() gives a session")
    }

    do {
        try control.saveProfile(Profile(name: "Smoke", host: hostName, port: port))
        check(true, "saveProfile")
    } catch {
        check(false, "saveProfile: \(error)")
    }
    check(control.profiles().contains { $0.name == "Smoke" && $0.port == port }, "profiles() lists it")
    // What the app draws the main window on, which the profile starts with
    control.setStartMainWindowSize(width: 1000, height: 700)
    control.setStartMainWindowDevice(MainWindowDevice(coarsePointer: true, hover: false, devicePixelRatio: 3, pixelScale: 2))
    // A file dialog a script asks for while the host is still taking the profile's opening, before it has given its
    // frontend: the game's lines that arrive while the player chooses still reach that frontend, after it is given
    answering.pickAnswer = (path: "/picked/on-open", delay: 3)
    answering.luaOnOpen = "pickedOnOpen = invokeFileDialog(true, 'On open')"
    do {
        try control.openProfile("Smoke", passwords: ProfilePasswords(), connect: true, alongside: false)
        check(true, "openProfile")
    } catch {
        check(false, "openProfile: \(error)")
    }
    check(wait(seconds: 30) { host.frontends["Smoke"] != nil }, "profileOpened reached the host on the main actor")
    answering.pickAnswer = nil

    func lines() -> [(text: String, runs: [ColorRun])] {
        (host.frontends["Smoke"]?.events ?? []).compactMap {
            switch $0 {
            case let .line(text, runs, _, _, _), let .tail(text, runs, _, _): (text, runs)
            default: nil
            }
        }
    }

    if check(wait(seconds: 60) { lines().contains { $0.text == "Red bold normal green" } }, "the game's banner arrived") {
        let runs = lines().first { $0.text == "Red bold normal green" }!.runs
        check(runs.first.map { $0.start == 0 && $0.length == 8 && $0.fg != -1 && $0.attributes.contains(.bold) } ?? false,
              "\"Red bold\" is one bold run of a colour")
    } else {
        // The banner can go missing on the simulator while every later check passes: the console's lines and statuses
        // here tell a connect that never started from one that stalled
        say("  the console's first lines: \(lines().prefix(20).map { $0.text })")
        say("  its statuses: \(host.frontends["Smoke"]?.statuses ?? [:])")
    }
    host.sessions["Smoke"]?.runLua("send('echo on open ' .. pickedOnOpen)")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: on open /picked/on-open" } },
          "the script that asked as the profile opened got the path")

    host.sessions["Smoke"]?.send("echo smoke")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: smoke" } }, "the game answered the command")
    check(host.frontends["Smoke"]?.statuses["connection"] == "connected", "the connection reported connected")

    // Each save() is answered by one engineStatus "save"; the short wait after the first answer catches a second
    func saveAnswers() -> [String] {
        host.events.compactMap { event -> String? in
            if case let .engineStatus("save", value) = event { return value }
            return nil
        }
    }
    let answeredBefore = saveAnswers().count
    control.save()
    _ = wait(seconds: 30) { saveAnswers().count > answeredBefore }
    _ = wait(seconds: 0.5) { saveAnswers().count > answeredBefore + 1 }
    check(saveAnswers().count == answeredBefore + 1 && saveAnswers().last == "saved",
          "save() was answered once, saved: \(saveAnswers().dropFirst(answeredBefore))")

    let session = host.sessions["Smoke"]
    let frontendEvents = { host.frontends["Smoke"]?.events ?? [] }

    // A key binding a script makes, pressed as the app passes a key: Qt::Key_F1, no modifiers
    let f1 = 0x0100_0030
    session?.runLua("tempKey(0, \(f1), [[send('echo key')]])")
    check(wait(seconds: 30) {
        frontendEvents().contains { if case let .keyBindings(bindings) = $0 { bindings.contains { $0.key == f1 } } else { false } }
    }, "the script's key binding reached the frontend")
    do {
        let pressed = try session?.pressKey(f1, modifiers: 0, text: nil)
        check(pressed == .bindingRan, "pressKey ran the binding: \(String(describing: pressed))")
    } catch {
        check(false, "pressKey: \(error)")
    }
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: key" } }, "the binding's command reached the game")

    // A link a script echoes, read and followed as the app does on a tap
    session?.runLua("echoLink('clickme', [[send('echo link')]], 'the hint', true)")
    var linkId = 0
    check(wait(seconds: 30) {
        linkId = lines().last { $0.text.contains("clickme") }?.runs.first { $0.link != 0 }?.link ?? 0
        return linkId != 0
    }, "the link arrived on a run of the console")
    do {
        let link = try session?.link(window: "main", id: linkId)
        check(link?.tooltip == "the hint", "link() gives its hint: \(String(describing: link?.tooltip))")
        try session?.followLink(window: "main", id: linkId, item: nil)
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: link" } }, "following it sent its command")
    } catch {
        check(false, "the link: \(error)")
    }

    // A button bar a script makes
    session?.runLua("tempButtonToolbar('Smoke', 0, 0); tempButton('Smoke', 'Look', 0)")
    check(wait(seconds: 30) {
        frontendEvents().contains {
            if case let .buttonBars(bars) = $0 { bars.contains { $0.name == "Smoke" && $0.buttons.contains { $0.name == "Look" } } } else { false }
        }
    }, "the script's button bar reached the frontend")

    // The device the profile started on as a script reads it, then the one the app gives it
    session?.runLua("send('echo device ' .. getMainWindowInfo().pointer)")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: device coarse" } },
          "the profile started on the app's device")
    do {
        try session?.setMainWindowDevice(MainWindowDevice())
        session?.runLua("send('echo device ' .. getMainWindowInfo().pointer)")
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: device fine" } }, "setMainWindowDevice reached scripts")
    } catch {
        check(false, "setMainWindowDevice: \(error)")
    }

    // The main window's area, sent again for the size the app gives
    do {
        try session?.setMainWindowSize(width: 900, height: 600)
        check(wait(seconds: 30) {
            frontendEvents().contains { if case let .mainArea(area) = $0 { area.size == Size(width: 900, height: 600) } else { false } }
        }, "the main area arrived at the size the app gave")
    } catch {
        check(false, "setMainWindowSize: \(error)")
    }

    // Script windows: a mini console and its text, a label with a link, a command line and a text box
    session?.runLua("""
        createMiniConsole('SmokeMini', 0, 0, 300, 200)
        echo('SmokeMini', 'in the mini console\\n')
        createLabel('SmokeLabel', 0, 200, 300, 30, 1)
        echo('SmokeLabel', [[<a href="send:echo label">go</a>]])
        createCommandLine('SmokeLine', 0, 230, 300, 30)
        setCmdLineAction('SmokeLine', function(text) send('echo ' .. text) end)
        createTextEdit('SmokeBox', 0, 260, 300, 60)
        """)
    func windowsEvent(_ holds: ([ScriptWindowInfo], [LabelInfo], [TextBoxInfo]) -> Bool) -> Bool {
        frontendEvents().contains {
            if case let .windows(windows, labels, textBoxes) = $0 { holds(windows, labels, textBoxes) } else { false }
        }
    }
    check(wait(seconds: 30) {
        windowsEvent { windows, labels, textBoxes in
            windows.contains { $0.name == "SmokeMini" && $0.kind == "miniConsole" && $0.console != nil }
                && windows.contains { $0.name == "SmokeLine" && $0.kind == "commandLine" }
                && labels.contains { $0.name == "SmokeLabel" && $0.text.contains("send:echo label") }
                && textBoxes.contains { $0.name == "SmokeBox" }
        }
    }, "windows() lists the mini console, label, command line and text box")
    check(wait(seconds: 30) {
        frontendEvents().contains {
            if case let .windowText(window, text) = $0 {
                window == "SmokeMini" && text.rows.contains { $0.text == "in the mini console" }
            } else { false }
        }
    }, "the mini console's text arrived")
    let miniText = session?.windowText("SmokeMini", first: 0, count: 10)
    check(miniText?.rows.contains { $0.text == "in the mini console" } ?? false,
          "windowText() reads the mini console: \(String(describing: miniText?.rows.map(\.text)))")
    check(session?.windowText("NoSuchWindow", first: 0, count: 10) == nil, "windowText() has none for an unknown window")
    do {
        try session?.followLabelLink("SmokeLabel", href: "send:echo label")
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: label" } }, "the label's link sent its command")
        try session?.sendWindowCommandLine("SmokeLine", text: "cmdline")
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: cmdline" } }, "the command line's action ran")
        let held = try session?.setTextBoxText("SmokeBox", text: "typed")
        check(held == "typed", "setTextBoxText gives what the box holds: \(String(describing: held))")
        session?.runLua("send('echo box ' .. getTextEditText('SmokeBox'))")
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: box typed" } }, "a script reads the box's text")
    } catch {
        check(false, "the script windows: \(error)")
    }

    // A user window, placed and closed as its dock is
    session?.runLua("openUserWindow('SmokeUser')")
    check(wait(seconds: 30) { windowsEvent { windows, _, _ in windows.contains { $0.name == "SmokeUser" && $0.dock != nil } } },
          "the user window arrived with its dock")
    do {
        try session?.placeUserWindow("SmokeUser", geometry: Rect(x: 10, y: 20, width: 400, height: 300), floating: true)
        check(wait(seconds: 30) {
            windowsEvent { windows, _, _ in windows.contains { $0.name == "SmokeUser" && $0.dock?.floating == true } }
        }, "placeUserWindow floated it")
        try session?.closeUserWindow("SmokeUser")
        check(wait(seconds: 30) {
            windowsEvent { windows, _, _ in windows.contains { $0.name == "SmokeUser" && !$0.visible } }
        }, "closeUserWindow hid it")
    } catch {
        check(false, "the user window: \(error)")
    }
    do {
        try session?.selectFrameTab("NoSuchFrame")
        check(false, "selectFrameTab refuses a frame the profile does not have")
    } catch {
        check(!error.reason.contains("not carried"), "selectFrameTab reaches the engine: \(error)")
    }

    // A trigger made and edited as the app's script editor does, fired by what the game sends
    do {
        let trigger = try session?.addScriptItem(.trigger, parent: 0, position: 0, folder: false, name: "SmokeTrigger") ?? 0
        check(trigger > 0, "addScriptItem made a trigger: \(trigger)")
        try session?.editScriptItem(.trigger, item: trigger, fields: [
            "patterns": .list([.map(["text": .string("You said: ping"), "type": .string("substring")])]),
            "script": .string("send('echo trigger fired')"),
        ])
        try session?.enableScriptItem(.trigger, item: trigger, enabled: true)
        let fields = try session?.scriptItem(.trigger, item: trigger)
        check(fields?["patterns"] == .list([.map(["text": .string("You said: ping"), "type": .string("substring")])])
                && fields?["enabled"] == .bool(true),
              "scriptItem gives its patterns back: \(String(describing: fields?["patterns"]))")
        check(try session?.scriptItems(.trigger).contains { $0.id == trigger && $0.name == "SmokeTrigger" && $0.active } ?? false,
              "scriptItems lists it, running")
        session?.send("echo ping")
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: trigger fired" } }, "the game's line fired it")
        let search = try session?.searchScriptItems("trigger fired", caseSensitive: false, wholeWord: false, limit: 10)
        check(search?.matches.contains { $0.kind == .trigger && $0.item == trigger && $0.field == .lua } ?? false,
              "searchScriptItems finds it in its Lua: \(String(describing: search))")
        try session?.deleteScriptItem(.trigger, item: trigger)
        check(try session?.scriptItems(.trigger).contains { $0.id == trigger } == false, "deleteScriptItem removed it")
    } catch {
        check(false, "the script items: \(error)")
    }

    // The profile's settings, read, changed and read again
    do {
        let before = try session?.settings(["autoClearInputLine", "noSuchSetting"])
        check(before?["noSuchSetting"] == nil, "settings leaves out a key it does not know")
        if check(before?["autoClearInputLine"] != nil, "settings reads autoClearInputLine: \(String(describing: before))"),
           case let .bool(cleared) = before?["autoClearInputLine"] {
            let refused = try session?.setSettings(["autoClearInputLine": .bool(!cleared),
                                                    "commandLineHistorySaveSize": .int(123)])
            check(refused?.isEmpty == true, "setSettings took both: \(String(describing: refused))")
            let after = try session?.settings(["autoClearInputLine", "commandLineHistorySaveSize"])
            check(after?["autoClearInputLine"] == .bool(!cleared), "the bool setting changed: \(String(describing: after))")
            check([.int(123), .double(123)].contains(after?["commandLineHistorySaveSize"]),
                  "the number setting changed: \(String(describing: after))")
        }
        let refused = try session?.setSettings(["noSuchSetting": .bool(true)])
        check(refused?["noSuchSetting"] != nil, "setSettings says why it refused a key: \(String(describing: refused))")
        try session?.setProxy(Proxy(use: false, host: "proxy.example", port: 1080, user: "smoke"))
        let proxy = try session?.proxy()
        check(proxy == Proxy(use: false, host: "proxy.example", port: 1080, user: "smoke"),
              "the proxy reads back as set: \(String(describing: proxy))")
    } catch {
        check(false, "the settings: \(error)")
    }

    // Lua checked, an error reaching the error console, a script's global among the variables
    check(session?.checkLua("if then") != nil, "checkLua finds bad Lua: \(String(describing: session?.checkLua("if then")))")
    check(session?.checkLua("smokeOk = 1") == nil, "checkLua passes good Lua")
    session?.runLua("error('smoke error')")
    check(wait(seconds: 30) {
        frontendEvents().contains { if case let .errorConsoleEntry(entry) = $0 { entry.message.contains("smoke error") } else { false } }
    }, "the error reached the frontend's error console")
    check(session?.errorConsole().contains { $0.message.contains("smoke error") } ?? false,
          "errorConsole() holds the error")
    session?.clearErrorConsole()
    check(wait(seconds: 30) { frontendEvents().contains(.errorConsoleCleared) } && session?.errorConsole().isEmpty == true,
          "clearErrorConsole emptied it")
    session?.runLua("smokeGlobal = 'here'")
    do {
        let globals = try session?.variables([], showHidden: false)
        check(globals?.variables.contains { $0.key.name == "smokeGlobal" && $0.type == .string && $0.value == "here" } ?? false,
              "variables() lists the script's global")
        let packages = try session?.packages()
        check(packages != nil, "packages() gives the profile's packages: \(packages?.map(\.name) ?? [])")
    } catch {
        check(false, "variables and packages: \(error)")
    }

    // The emergency stop and its way back
    do {
        try session?.setScriptsStopped(true)
        check(wait(seconds: 30) { frontendEvents().contains(.scriptsStopped(true)) }, "setScriptsStopped stopped the scripts")
        try session?.setScriptsStopped(false)
        check(wait(seconds: 30) { frontendEvents().last { if case .scriptsStopped = $0 { true } else { false } } == .scriptsStopped(false) },
              "and started them again")
        try session?.setTimeStamps(true)
        check(wait(seconds: 30) { host.frontends["Smoke"]?.statuses["timeStamps"] == "true" }, "setTimeStamps showed them")
    } catch {
        check(false, "the emergency stop: \(error)")
    }
    checkMap(session, answering: answering, frontendEvents: frontendEvents, lines: { lines().map(\.text) },
             configDir: configDir,
             check: { check($0, $1) }, wait: { wait(seconds: $0, until: $1) })

    // What scripts ask of the app while they wait: the clipboard, whose answer itself calls into the engine first, as
    // during a call of the app's (runLua) and while the app is idle (a timer's)
    host.clipboard = "from the app"
    session?.runLua("send('echo clip ' .. getClipboardText())")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: clip from the app" } },
          "getClipboardText() read the app's clipboard during the app's call")
    check(answering.profilesWhileAnswering.contains(where: { $0 > 0 }),
          "the app's answer called into the engine while the script waited: \(answering.profilesWhileAnswering)")
    session?.runLua("tempTimer(0, function() send('echo later ' .. getClipboardText()) end)")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: later from the app" } },
          "getClipboardText() read the app's clipboard from a timer")
    session?.runLua("setClipboardText('set by a script')")
    check(wait(seconds: 30) { host.clipboard == "set by a script" }, "setClipboardText() reached the app: \(host.clipboard)")
    session?.runLua("setClipboardText('second'); send('echo clip2 ' .. getClipboardText())")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: clip2 second" } },
          "getClipboardText() reads what the script set just before")
    func picks() -> [(id: Int64, folder: Bool, title: String, location: String)] {
        host.events.compactMap {
            if case let .filePick(id, folder, title, location) = $0 { (id, folder, title, location) } else { nil }
        }
    }
    // A file dialog asked during the app's own call, which returns only once the player has answered: the main run
    // loop runs meanwhile, telling the host and running the timer that answers later than a host request waits
    let lateAnswer = LiveEngineControl.hostRequestTimeout + 1
    answering.pickAnswer = (path: "/picked/file.txt", delay: lateAnswer)
    let picksBefore = picks().count
    let askedAt = Date()
    session?.runLua("send('echo picked ' .. invokeFileDialog(true, 'Pick a file'))")
    let took = Date().timeIntervalSince(askedAt)
    answering.pickAnswer = nil
    check(picks().count == picksBefore + 1
              && picks().last.map { !$0.folder && $0.title == "Pick a file" && !$0.location.isEmpty } ?? false,
          "invokeFileDialog() asked the host for a file: \(picks())")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: picked /picked/file.txt" } } && took >= lateAnswer,
          "the script got the path the app answered \(Int(took)) s later")
    // Two from timers, while the app waits in no call: the newer replaces the older, whose script gets none
    session?.runLua("tempTimer(0, function() send('echo first [' .. invokeFileDialog(true, 'First') .. ']') end)")
    check(wait(seconds: 30) { picks().count == picksBefore + 2 }, "a pick from a timer reached the host")
    session?.runLua("tempTimer(0, function() send('echo second [' .. invokeFileDialog(false, 'Second') .. ']') end)")
    if check(wait(seconds: 30) { picks().count == picksBefore + 3 },
             "a second pick reached the host while the first waited") {
        let older = picks()[picksBefore + 1].id
        check(wait(seconds: 30) { host.events.contains(.filePickEnded(id: older)) },
              "the host was told the older waits no longer")
        control.answerFilePick(id: older, path: "/stale")
        control.answerFilePick(id: picks()[picksBefore + 2].id, path: "/second")
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: second [/second]" } },
              "the newer got its answer")
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: first []" } },
              "the older got none, not the stale answer")
    }
    // A pick replaced while the app waits in the call that asked for it: the host is told within the call, as the
    // newer pick is, not once the call has returned
    answering.pickAnswer = (path: "/nested", delay: 2)
    let picksBeforeNested = picks().count
    session?.runLua("""
        tempTimer(1, function() nestedPick = invokeFileDialog(false, 'Nested') end)
        outerPick = invokeFileDialog(true, 'Outer')
        """)
    answering.pickAnswer = nil
    let outer = picks().dropFirst(picksBeforeNested).first { $0.title == "Outer" }
    check(outer.map { host.events.contains(.filePickEnded(id: $0.id)) } ?? false,
          "the host was told the outer pick waits no longer before the call returned: "
              + "\(picks().dropFirst(picksBeforeNested))")
    session?.runLua("send('echo nested [' .. tostring(outerPick) .. '][' .. tostring(nestedPick) .. ']')")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: nested [][/nested]" } },
          "the outer pick got none, the nested one its answer")
    // A pick in a call a timer of the main run loop makes, not a block of the main queue: the run loop turned while
    // the pick waits drains the main queue too, where the line the script echoed first waits for the call to return
    let echoedFirst = "echoed before the pick in a timer call"
    let probe = PickProbe(session: session, recording: host)
    answering.pickAnswer = (path: "/picked/timer", delay: 1)
    probe.callFromTimer("echo('\(echoedFirst)\\n'); timerPick = invokeFileDialog(true, 'From a timer')",
                        checking: echoedFirst)
    check(wait(seconds: 30) { probe.done }, "a pick in a timer's call was answered")
    answering.pickAnswer = nil
    check(probe.seenDuringCall == false, "a line echoed before the pick waited for the timer's call to return")
    check(wait(seconds: 30) { lines().contains { $0.text == echoedFirst } }, "and arrived after it")
    // A host that answers inside filePick itself, as AppEngine does: during the app's call, and from a timer
    answering.pickAnswer = (path: "/inline/call", delay: 0)
    session?.runLua("send('echo inline call [' .. invokeFileDialog(true, 'Inline') .. ']')")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: inline call [/inline/call]" } },
          "a pick answered inside filePick during the app's call got its path")
    answering.pickAnswer = (path: "/inline/timer", delay: 0)
    session?.runLua(
        "tempTimer(0, function() send('echo inline timer [' .. invokeFileDialog(true, 'Inline') .. ']') end)")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: inline timer [/inline/timer]" } },
          "a pick from a timer answered inside filePick got its path")
    answering.pickAnswer = nil
    // A close while a script waits for a file is refused, as in EngineSmoke.cpp, the pick waiting on unended: from a
    // timer's pick, while the app waits in no call, the refusal reaches the host at once
    func refusedCloses() -> Int {
        frontendEvents().filter {
            if case let .status("profile", value) = $0 { value.hasPrefix("Smoke not closed") } else { false }
        }.count
    }
    let refusedBefore = refusedCloses()
    session?.runLua("tempTimer(0, function() send('echo kept [' .. invokeFileDialog(true, 'Kept') .. ']') end)")
    if check(wait(seconds: 30) { picks().last?.title == "Kept" }, "a pick waits as the profile is asked to close"),
       let kept = picks().last?.id {
        do {
            try control.closeProfile("Smoke")
        } catch {
            check(false, "closeProfile while a pick waits: \(error)")
        }
        check(wait(seconds: 30) { refusedCloses() == refusedBefore + 1 },
              "the close was refused, and the host told so while the pick waits")
        check(!host.events.contains(.closed("Smoke")) && !host.events.contains(.filePickEnded(id: kept)),
              "the profile stayed open, its pick unended")
        control.answerFilePick(id: kept, path: "/kept")
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: kept [/kept]" } },
              "the script got its answer in the profile still open")
    }
    // The same close asked from the picker while the app's own call waits for the pick: the inbox holds its refusal
    // back with the other events until the call returns, delivering only the picks meanwhile
    var refusedWhileAwaited: Int?
    var closeFromPicker = "not asked"
    answering.onPick = {
        do {
            try control.closeProfile("Smoke")
            closeFromPicker = "asked"
        } catch {
            closeFromPicker = "\(error)"
        }
    }
    answering.beforeTimedAnswer = { refusedWhileAwaited = refusedCloses() }
    answering.pickAnswer = (path: "/held", delay: 2)
    let picksBeforeHeld = picks().count
    session?.runLua("send('echo held [' .. invokeFileDialog(true, 'Held') .. ']')")
    answering.pickAnswer = nil
    let held = picks().count == picksBeforeHeld + 1 ? picks().last?.id : nil
    check(closeFromPicker == "asked", "closeProfile from the picker: \(closeFromPicker)")
    check(held != nil && refusedWhileAwaited == refusedBefore + 1,
          "the refusal waited in the inbox while the call awaited the pick: \(String(describing: refusedWhileAwaited))")
    check(wait(seconds: 30) { refusedCloses() == refusedBefore + 2 }, "and reached the host once the call returned")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: held [/held]" } }
              && !host.events.contains(.closed("Smoke")) && !host.events.contains(.filePickEnded(id: held ?? 0)),
          "the script got its answer in the profile still open, its pick never told ended")
    session?.runLua("send('echo opened ' .. tostring(openUrl('https://www.mudlet.org/')))")
    check(wait(seconds: 30) { lines().contains { $0.text == "You said: opened true" } }, "openUrl() had the app's answer")
    check(host.openedPages.contains(URL(string: "https://www.mudlet.org/")!),
          "openUrl() reached the app: \(host.openedPages)")
    session?.runLua("ttsSpeak('spoken by a script')")
    check(wait(seconds: 30) { host.spoken.contains("spoken by a script") }, "ttsSpeak() reached the app: \(host.spoken)")

    // A replay recorded, then played
    do {
        try session?.setReplayRecording(true)
        check(wait(seconds: 30) {
            frontendEvents().contains { if case .replayRecording(true, _) = $0 { true } else { false } }
        }, "setReplayRecording(true) started a recording")
        session?.send("echo recorded")
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: recorded" } }, "the game answered while recording")
        try session?.setReplayRecording(false)
        var file = ""
        check(wait(seconds: 30) {
            file = frontendEvents().compactMap { if case let .replayRecording(false, file) = $0 { file } else { nil } }.last ?? ""
            return !file.isEmpty
        }, "setReplayRecording(false) saved it: \(file)")
        try session?.playReplay(file)
        check(wait(seconds: 30) {
            frontendEvents().contains { if case let .replay(replay) = $0 { replay.playing } else { false } }
        }, "playReplay() played it")
    } catch {
        check(false, "the replay: \(error)")
    }

    // An image file as the UI reads it: a 1 by 1 PNG, at its own size and scaled
    let imagePath = (configDir as NSString).appendingPathComponent("smoke.png")
    let onePixel = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
    FileManager.default.createFile(atPath: imagePath, contents: onePixel)
    do {
        let own = try session?.image(path: imagePath, size: .zero, frame: nil)
        check(own?.size == Size(width: 1, height: 1) && own?.png.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true,
              "image() read the PNG at its size: \(String(describing: own?.size))")
        let scaled = try session?.image(path: imagePath, size: Size(width: 8, height: 8), frame: nil)
        check(scaled?.size == Size(width: 8, height: 8), "image() scaled it: \(String(describing: scaled?.size))")
    } catch {
        check(false, "image: \(error)")
    }

    // Text dropped on the main console, which a script hears of
    session?.runLua("registerAnonymousEventHandler('sysDropUrlEvent', function(_, url) send('echo dropped ' .. url) end)")
    do {
        try session?.dropOnMainConsole(paths: [], text: "https://www.mudlet.org/", x: 10, y: 10)
        check(wait(seconds: 30) { lines().contains { $0.text == "You said: dropped https://www.mudlet.org/" } },
              "dropOnMainConsole() reached the script")
    } catch {
        check(false, "dropOnMainConsole: \(error)")
    }
    do {
        try session?.answerSecureOffer(true)
        check(false, "answerSecureOffer refuses with no offer")
    } catch {
        check(!error.reason.contains("not carried"), "answerSecureOffer reaches the engine: \(error)")
    }

    // A press on the mini console made above, which the engine takes for a window it knows
    do {
        try session?.pointer(window: "SmokeMini", event: PointerEvent(kind: .press, position: Point(x: 2, y: 2)))
        check(true, "pointer() reaches the engine")
    } catch {
        check(false, "pointer() on the mini console: \(error)")
    }

    checkScriptItemMoves(control, host: host, folder: configDir + "/moves", check: { check($0, $1) },
                         wait: { wait(seconds: $0, until: $1) })

    // For the profile's next load, in which a script reads the main window from its first line, as a package's does
    session?.runLua("""
        permScript('Reads the size', '', [[
          local w, h = getMainWindowSize()
          sizeAsItLoads = string.format('%dx%d %s', w, h, getMainWindowInfo().pointer)
        ]])
        enableScript('Reads the size')
        """)
    do {
        try control.closeProfile("Smoke")
        check(true, "closeProfile")
    } catch {
        check(false, "closeProfile: \(error)")
    }
    check(wait(seconds: 30) { host.events.contains(.closed("Smoke")) }, "the profile closed")

    // The app stops the engine while it loads a map file, with a script waiting for a file, which the stop ends
    control.setStartScreenSize(columns: 90, rows: 30)
    control.setStartMainWindowSize(width: 1200, height: 800)
    control.setStartMainWindowDevice(MainWindowDevice(coarsePointer: true, hover: false))
    do {
        try control.openProfile("Smoke", passwords: ProfilePasswords(), connect: false, alongside: false)
    } catch {
        check(false, "openProfile again: \(error)")
    }
    check(wait(seconds: 30) { host.events.filter { if case .opened("Smoke", _, _) = $0 { true } else { false } }.count == 2 },
          "the profile opened again")
    // The script keeps what it read as it ran
    host.sessions["Smoke"]?.runLua("echo('as it loaded ' .. tostring(sizeAsItLoads) .. '\\n')")
    check(wait(seconds: 30) { lines().contains { $0.text == "as it loaded 1200x800 coarse" } },
          "a script read the sizes given before the open as the profile loaded: "
              + "\(lines().suffix(5).map(\.text))")
    host.sessions["Smoke"]?.runLua("tempTimer(0, function() invokeFileDialog(true, 'Never answered') end)")
    let neverAnswered = wait(seconds: 30) { picks().last?.title == "Never answered" } ? picks().last?.id : nil
    check(neverAnswered != nil, "a pick waits as the engine stops")
    var stoppedLoad: [EngineRefusal?] = []
    try? host.sessions["Smoke"]?.loadMapFile(configDir + "/smoke-map.json") { stoppedLoad.append($0) }
    control.stop()
    check(control.profiles().isEmpty, "a stop during a map file's load stopped the engine")
    check(stoppedLoad.count == 1 && stoppedLoad.first.flatMap { $0 } != nil,
          "the load was answered once, as stopped: \(stoppedLoad)")
    _ = wait(seconds: 1) { false }
    check(!host.events.contains { if case .filePickEnded(neverAnswered) = $0 { true } else { false } },
          "the host heard nothing of the pick the stop ended")
    control.stop()
    say("engine stopped")
    // A picker that answers after the stop, as one still up as the app stops the engine may
    let toldBeforeLateAnswer = host.events.count
    control.answerFilePick(id: neverAnswered ?? 0, path: "/late")
    check(host.events.count == toldBeforeLateAnswer, "an answer after the stop is ignored")

    // Another engine once the first has stopped, as LiveEngineControl allows: Qt's application one at a time
    let againHost = RecordingEngineHost()
    let answeringAgain = ReenteringHost(againHost)
    let again = LiveEngineControl(host: answeringAgain, configDir: configDir)
    answeringAgain.control = again
    check(wait(seconds: 30) {
        againHost.events.contains { if case .engineStatus("platform", "offscreen") = $0 { true } else { false } }
    }, "a second engine started once the first had stopped")
    check(again.profiles().contains { $0.name == "Smoke" }, "and reads the first's profiles")
    // Once only: a second start would ask the bridge for another engine, refused while this one runs, and the control
    // would drop this one to wait behind it
    let ignoredHost = RecordingEngineHost()
    again.start(host: ignoredHost)
    check(again.isRunning, "a second start(host:) leaves the engine running")

    // One made while the last one's stop still waits for the call it was asked in, as from a host answer, waits, as
    // Qt's application is still the last one's, and starts once that stop is over
    var during: LiveEngineControl?
    var dropped: LiveEngineControl?
    let duringHost = RecordingEngineHost()
    let answeringDuring = ReenteringHost(duringHost)
    answeringAgain.onClipboard = {
        again.stop()
        dropped = LiveEngineControl(host: RecordingEngineHost(), configDir: configDir)
        dropped?.stop()
        during = LiveEngineControl(host: answeringDuring, configDir: configDir)
    }
    do {
        try again.openProfile("Smoke", passwords: ProfilePasswords(), connect: false, alongside: false)
    } catch {
        check(false, "openProfile on the second engine: \(error)")
    }
    check(wait(seconds: 30) { againHost.sessions["Smoke"] != nil }, "the second engine opened the profile")
    // Pick ids run on from the first engine's, so that a late answer to one of its picks matches none of this one's
    againHost.sessions["Smoke"]?.runLua("tempTimer(0, function() invokeFileDialog(true, 'Second engine') end)")
    var againPick: Int64?
    check(wait(seconds: 30) {
        againPick = againHost.events.lazy.compactMap { if case let .filePick(id, _, _, _) = $0 { id } else { nil } }
            .first
        return againPick != nil
    }, "a pick reached the second engine's host")
    if let againPick {
        let firstEngines = picks().map(\.id)
        check(!firstEngines.contains(againPick),
              "with an id none of the first engine's picks had: \(againPick), not \(firstEngines)")
        again.answerFilePick(id: againPick, path: "")
    }
    againHost.sessions["Smoke"]?.runLua("getClipboardText()")
    check(during?.isRunning == false && during?.profiles().isEmpty == true,
          "an engine made during another's stop waits for it")
    var refusedWhileWaiting = ""
    do {
        try during?.deleteProfile("No such game", onlyUnused: true)
    } catch {
        refusedWhileWaiting = error.reason
    }
    check(refusedWhileWaiting.contains("waits"), "and refuses a call saying so: \(refusedWhileWaiting)")
    check(wait(seconds: 30) { during?.isRunning == true }, "and starts once that stop is over")
    check(dropped?.isRunning == false, "but not one stopped as it waited")
    check(duringHost.events.contains(.profilesChanged) && during?.profiles().contains { $0.name == "Smoke" } == true,
          "and tells its host of the profiles it then reads")
    check(ignoredHost.events.isEmpty, "and tells nothing to the host a second start(host:) gave")

    // The app stops the engine from the picker while its own call waits for the pick, in the run loop awaitFilePick
    // runs: the call returns, the stop happens as it does, and the host hears nothing of the pick the stop ended
    answeringDuring.control = during
    do {
        try during?.openProfile("Smoke", passwords: ProfilePasswords(), connect: false, alongside: false)
    } catch {
        check(false, "openProfile on the engine made during a stop: \(error)")
    }
    check(wait(seconds: 30) { duringHost.sessions["Smoke"] != nil }, "it opened the profile")
    var stoppedFromPicker: Int64?
    answeringDuring.onPick = {
        stoppedFromPicker = duringHost.events.lazy
            .compactMap { if case let .filePick(id, _, _, _) = $0 { id } else { nil } }.last
        during?.stop()
    }
    duringHost.sessions["Smoke"]?.runLua("send('echo stopped [' .. invokeFileDialog(true, 'Stopped') .. ']')")
    check(stoppedFromPicker != nil, "the call's pick reached the picker, which stopped the engine")
    check(during?.isRunning == false && during?.profiles().isEmpty == true,
          "a stop asked from the picker stopped the engine once the call returned")
    _ = wait(seconds: 1) { false }
    check(!duringHost.events.contains { if case .filePickEnded = $0 { true } else { false } },
          "the host heard nothing of the pick the stop ended")

    // One stopped before it is started never starts, as the app's would not once stopped
    let neverHost = RecordingEngineHost()
    let never = LiveEngineControl(configDir: configDir)
    never.stop()
    never.start(host: neverHost)
    check(!wait(seconds: 5) { never.isRunning } && neverHost.events.isEmpty,
          "an engine stopped before start(host:) never starts")
    return failures
}

/// Makes a call into the engine from a timer of the main run loop and looks, from another timer while that call waits,
/// whether a line has reached the profile's frontend
@MainActor
private final class PickProbe {
    let session: (any IEngine)?
    let recording: RecordingEngineHost
    private(set) var done = false
    private(set) var seenDuringCall: Bool?
    private var inCall = false

    init(session: (any IEngine)?, recording: RecordingEngineHost) {
        self.session = session
        self.recording = recording
    }

    func callFromTimer(_ lua: String, checking line: String) {
        Timer.scheduledTimer(withTimeInterval: 0, repeats: false) { _ in
            MainActor.assumeIsolated {
                self.inCall = true
                Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        guard self.inCall else { return }
                        self.seenDuringCall = (self.recording.frontends["Smoke"]?.events ?? []).contains {
                            if case let .line(text, _, _, _, _) = $0 { text == line } else { false }
                        }
                    }
                }
                self.session?.runLua(lua)
                self.inCall = false
                self.done = true
            }
        }
    }
}

/// The recording host, but for its clipboard answer, which first calls into the engine as an app's may: the engine's
/// thread must serve that call while its script waits for the answer
@MainActor
private final class ReenteringHost: IEngineHost {
    let recording: RecordingEngineHost
    weak var control: LiveEngineControl?
    /// While set, what each file pick is answered with, and after how long, by a timer of the main run loop; with no
    /// delay, inside filePick itself
    var pickAnswer: (path: String, delay: TimeInterval)?
    /// Run once, at the next file pick, before it is answered
    var onPick: (() -> Void)?
    /// Run once, in the timer that answers a pick, before it answers
    var beforeTimedAnswer: (() -> Void)?
    /// Lua that profileOpened runs, once, through the session it is given, before it returns the frontend
    var luaOnOpen: String?
    /// What profiles() counted from inside each clipboard answer
    private(set) var profilesWhileAnswering: [Int] = []

    init(_ recording: RecordingEngineHost) {
        self.recording = recording
    }

    func profileOpened(_ name: String, session: any IEngine, state: ProfileState, passwordGiven: Bool) -> any IFrontend {
        let frontend = recording.profileOpened(name, session: session, state: state, passwordGiven: passwordGiven)
        if let lua = luaOnOpen {
            luaOnOpen = nil
            session.runLua(lua)
        }
        return frontend
    }

    func profileState(_ name: String, state: ProfileState) { recording.profileState(name, state: state) }
    func profilePasswordGiven(_ name: String, given: Bool) { recording.profilePasswordGiven(name, given: given) }
    func profileClosed(_ name: String) { recording.profileClosed(name) }
    func profilesChanged() { recording.profilesChanged() }
    func engineStatus(_ key: String, value: String) { recording.engineStatus(key, value: value) }
    func controlFrontend() -> any IFrontend { recording.controlFrontend() }

    /// Run once, at the next clipboard answer
    var onClipboard: (() -> Void)?

    func clipboardText() -> String {
        if let onClipboard {
            self.onClipboard = nil
            onClipboard()
        }
        profilesWhileAnswering.append(control?.profiles().count ?? -1)
        return recording.clipboardText()
    }

    func setClipboardText(_ text: String) {
        recording.setClipboardText(text)
        _ = control?.profiles()
    }

    func filePick(id: Int64, folder: Bool, title: String, location: String) {
        recording.filePick(id: id, folder: folder, title: title, location: location)
        if let onPick {
            self.onPick = nil
            onPick()
        }
        guard let (path, delay) = pickAnswer else { return }
        guard delay > 0 else {
            control?.answerFilePick(id: id, path: path)
            return
        }
        Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in
            MainActor.assumeIsolated {
                if let beforeTimedAnswer = self.beforeTimedAnswer {
                    self.beforeTimedAnswer = nil
                    beforeTimedAnswer()
                }
                self.control?.answerFilePick(id: id, path: path)
            }
        }
    }

    func filePickEnded(id: Int64) { recording.filePickEnded(id: id) }
    func openWebPage(_ url: URL) -> Bool { recording.openWebPage(url) }
    func speakForScripts(_ text: String) -> Bool { recording.speakForScripts(text) }
}
/// The map a script makes, as the app reads, draws, edits, walks, saves and loads it
@MainActor
private func checkMap(_ session: (any IEngine)?, answering: ReenteringHost,
                      frontendEvents: @escaping () -> [FrontendEvent],
                      lines: @escaping () -> [String], configDir: String, check: (Bool, String) -> Void,
                      wait: (TimeInterval, () -> Bool) -> Bool) {
    func appMaps() -> [MapFrame?] {
        frontendEvents().compactMap { if case let .appMap(frame) = $0 { frame } else { nil } }
    }
    func pngSize(_ png: Data) -> Size? {
        let bytes = [UInt8](png.prefix(24))
        guard bytes.count == 24, bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
        func word(_ at: Int) -> Int { bytes[at..<at + 4].reduce(0) { $0 << 8 | Int($1) } }
        return Size(width: word(16), height: word(20))
    }

    // The app's own map first, as centerview() moves the player only on a map that is open; then two rooms of an area,
    // joined both ways, with the player in the first, and a speedwalk that sends the way it goes
    do {
        try session?.setAppMapSize(Size(width: 300, height: 200), scale: 2)
    } catch {
        check(false, "setAppMapSize: \(error)")
    }
    session?.runLua("""
        local area = addAreaName('SmokeArea')
        addRoom(1); setRoomArea(1, area); setRoomCoordinates(1, 0, 0, 0); setRoomName(1, 'Smoke Hall')
        addRoom(2); setRoomArea(2, area); setRoomCoordinates(2, 1, 0, 0); setRoomName(2, 'Smoke Garden')
        setExit(1, 2, 'e'); setExit(2, 1, 'w')
        centerview(1)
        function doSpeedWalk() send('echo walked ' .. table.concat(speedWalkDir, ',')) end
        """)
    do {
        let areas = try session?.mapAreas() ?? []
        let area = areas.first { $0.name == "SmokeArea" }
        check(area != nil, "mapAreas() lists the script's area: \(areas)")
        let found = try session?.findRooms("smoke")
        check(Set(found?.rooms.map(\.id) ?? []) == [1, 2] && found?.more == false
                  && found?.rooms.allSatisfy({ $0.area == "SmokeArea" && $0.match == .prefix }) == true,
              "findRooms() finds both rooms: \(String(describing: found))")
        let hall = try session?.roomInfo(1)
        check(hall?.name == "Smoke Hall" && hall?.area == "SmokeArea" && hall?.steps == 0
                  && hall?.exits.contains { $0.direction == "e" && $0.to == 2 && $0.toName == "Smoke Garden" } == true,
              "roomInfo() gives the room, its area and exits: \(String(describing: hall))")

        check(wait(30) {
            appMaps().contains { frame in
                guard let frame, let view = frame.view else { return false }
                return frame.size == Size(width: 300, height: 200) && pngSize(frame.png) == Size(width: 600, height: 400)
                    && view.areaName == "SmokeArea" && view.playerRoom == 1 && Set(view.rooms.map(\.id)) == [1, 2]
            }
        }, "the app's map arrived as a PNG at its scale, with its rooms")
        try session?.moveMap(.app, pan: Point(x: 10, y: 0), zoom: 1.5, about: Point(x: 150, y: 100), seq: 7)
        check(wait(30) { appMaps().contains { $0?.view?.moved == 7 } }, "moveMap() drew the app's map moved")
        try session?.showRoom(.app, room: 2)
        try session?.followPlayer(.app)
        try session?.showMapLevel(.app, level: 0)
        if let area {
            try session?.showMapArea(.app, area: area.id)
        }
        let hallPlace = appMaps().last??.view?.rooms.first { $0.id == 1 }?.position ?? .zero
        try session?.appMapPointer(PointerEvent(kind: .press, position: hallPlace, button: 1))

        // The mapper window's map, at the scale the app shows it
        session?.runLua("openMapWidget()")
        func maps() -> [MapFrame?] { frontendEvents().compactMap { if case let .map(frame) = $0 { frame } else { nil } } }
        check(wait(30) { maps().contains { $0?.view?.areaName == "SmokeArea" } }, "the mapper window's map arrived")
        let mapperSize = maps().last??.size ?? .zero
        try session?.setMapScale(2, density: 1)
        check(wait(30) {
            maps().contains { $0.map { pngSize($0.png) == Size(width: mapperSize.width * 2, height: mapperSize.height * 2) } ?? false }
        }, "setMapScale() drew the mapper's map at twice its size: \(mapperSize)")
        try session?.setMapViewOnly(false)
        check(wait(30) { maps().contains { $0?.viewOnly == false } }, "setMapViewOnly() made the map editable")
        try session?.mapPointer(PointerEvent(kind: .wheel, position: Point(x: 10, y: 10), wheelY: 120))

        // The speedwalk to a room, as a double-click on it
        try session?.walkToRoom(2)
        check(wait(30) { lines().contains("You said: walked e") }, "walkToRoom() walked the way there")

        // Edits as the mapper makes them
        var edit = RoomEdit(name: "Smoke Lawn", weight: 3)
        edit.position = RoomEdit.Position(x: 2, y: 0, z: 0)
        let lawn = try session?.editRoom(2, edit: edit)
        check(lawn?.name == "Smoke Lawn" && lawn?.weight == 3 && lawn?.x == 2, "editRoom() renamed, weighed and moved it: \(String(describing: lawn))")
        let added = try session?.addRoom(beside: 2, direction: "e")
        check(added?.exits.contains { $0.direction == "w" && $0.to == 2 } == true, "addRoom() made a room with a way back: \(String(describing: added))")
        let locked = try session?.lockRoomExit(1, direction: "e", locked: true)
        check(locked?.exits.contains { $0.direction == "e" && $0.locked } == true, "lockRoomExit() locked the exit")
        let unlinked = try session?.setRoomExit(1, direction: "e", to: 0, bothWays: true)
        check(unlinked?.exits.contains { $0.direction == "e" } == false, "setRoomExit() removed the exit")
        if let added {
            try session?.deleteRoom(added.id)
            do {
                _ = try session?.roomInfo(added.id)
                check(false, "deleteRoom() removed the room")
            } catch {
                check(true, "deleteRoom() removed the room")
            }
        }
        try session?.setPlayerRoom(2)
        check((try? session?.roomInfo(2))?.steps == 0, "setPlayerRoom() moved the player")
        if let area {
            try session?.renameArea(area.id, name: "SmokeLand")
            check((try session?.mapAreas() ?? []).contains { $0.id == area.id && $0.name == "SmokeLand" }, "renameArea() renamed it")
        }
        _ = try session?.mapEnvs()

        // Saved to a file and loaded again, without waiting: this thread goes on, and hears of each as it goes
        let path = configDir + "/smoke-map.json"
        func mapFiles() -> [MapFile] { frontendEvents().compactMap { if case let .mapFile(file) = $0 { file } else { nil } } }
        // Asks for one, checks that the call did not wait for its end, and gives its refusal once answered
        func run(_ what: String, cancel: Bool = false,
                 _ ask: (@escaping @MainActor (EngineRefusal?) -> Void) throws(EngineRefusal) -> Void) throws(EngineRefusal) -> EngineRefusal? {
            var answers: [EngineRefusal?] = []
            let ended = mapFiles().filter { $0.state != .running }.count
            try ask { answers.append($0) }
            check(answers.isEmpty, "\(what) returned before it was answered")
            if cancel { session?.cancelMapFile() }
            check(wait(60) { !answers.isEmpty }, "\(what) was answered")
            check(answers.first.flatMap { $0 } != nil || mapFiles().filter { $0.state != .running }.count == ended + 1,
                  "\(what)'s end was told before its answer")
            return answers.first ?? nil
        }
        check(try run("saveMapFile()") { answered throws(EngineRefusal) in try session?.saveMapFile(path, answered: answered) } == nil,
              "saveMapFile() was not refused")
        check(FileManager.default.fileExists(atPath: path), "saveMapFile() wrote the map")
        // A script that asks for a file as the map loads holds the load until the player answers
        answering.pickAnswer = (path: "/picked/map", delay: 1)
        session?.runLua("""
            registerAnonymousEventHandler('sysMapLoaded', function() mapPick = invokeFileDialog(true, 'Map') end, true)
            """)
        check(try run("loadMapFile()") { answered throws(EngineRefusal) in try session?.loadMapFile(path, answered: answered) } == nil,
              "loadMapFile() was not refused")
        answering.pickAnswer = nil
        session?.runLua("send('echo map pick ' .. tostring(mapPick))")
        check(wait(30) { lines().contains("You said: map pick /picked/map") },
              "a pick asked as the map loaded was answered")
        _ = try run("a load cancelled", cancel: true) { answered throws(EngineRefusal) in
            try session?.loadMapFile(path, answered: answered)
        }
        check(mapFiles().contains { $0.operation == .save && $0.state == .done }
                  && mapFiles().contains { $0.operation == .load && $0.state == .done }
                  && mapFiles().last?.operation == .load && mapFiles().last?.state == .cancelled,
              "the save and the first load were done and the second load stopped: "
                  + "\(mapFiles().map { ($0.operation, $0.state) })")
        // What the app asks by itself while the engine has the file is asked once it is done
        let maps = frontendEvents().count
        _ = try run("a load the map's size changes in") { answered throws(EngineRefusal) in
            try session?.loadMapFile(path, answered: answered)
            check(session?.isFree == false, "the engine is not free while it has a map file")
            session?.whenFree("size") { try? session?.setAppMapSize(Size(width: 321, height: 123), scale: 1) }
        }
        check(session?.isFree == true, "the engine is free once the file is done")
        check(wait(30) {
            frontendEvents().dropFirst(maps).contains {
                if case let .appMap(frame?) = $0 { frame.size == Size(width: 321, height: 123) } else { false }
            }
        }, "the size asked for during the load was taken after it")
        check(try run("a load of no file") { answered throws(EngineRefusal) in
            try session?.loadMapFile("no/whole/path.json", answered: answered)
        } != nil, "a load that cannot begin says why")

        // A script the load runs asks the app, which is free to answer
        session?.runLua("""
            registerAnonymousEventHandler('sysMapLoaded', function()
              send('echo map loaded [' .. getClipboardText() .. ']')
            end, true)
            """)
        let loading = Date()
        _ = try run("a load whose script asks") { answered throws(EngineRefusal) in
            try session?.loadMapFile(path, answered: answered)
        }
        let took = Date().timeIntervalSince(loading)
        check(took < 5, "a script's host request during loadMapFile() was answered without waiting it out: \(took) s")
        check(wait(30) { lines().contains { $0.hasPrefix("You said: map loaded [") } }, "sysMapLoaded's script ran")

        try session?.deleteMap()
        check((try session?.mapAreas() ?? []).isEmpty, "deleteMap() emptied the map")
    } catch {
        check(false, "the map: \(error)")
    }

    // The map the game offers, and its download, which fails as nothing serves it
    session?.send("map smoke.dat")
    func downloads() -> [MapDownload] {
        frontendEvents().compactMap { if case let .mapDownload(download) = $0 { download } else { nil } }
    }
    check(wait(30) { downloads().contains { $0.offered && $0.host == "127.0.0.1" } }, "mapDownload() told of the offer")
    do {
        try session?.downloadMap()
        check(wait(30) { downloads().contains { $0.state == .failed } }, "the download failed: \(downloads().last.map { $0.error } ?? "")")
    } catch {
        check(false, "downloadMap: \(error)")
    }
    do {
        try session?.cancelMapDownload()
    } catch {
        check(!error.reason.contains("not carried"), "cancelMapDownload reaches the engine: \(error)")
    }
}

/// A package's folder moved and reordered in each kind of script item, as the desktop editor's drag does it, and a
/// module's own folder, which scriptItems says is pinned, refused; the places kept by the save; and desktop's
/// uninstall, which takes a package's folder at the top level, wherever it is there, and leaves one moved into another
/// folder, so that installing the package again adds a second copy. Android's script_item_moves.
@MainActor
private func checkScriptItemMoves(_ control: LiveEngineControl, host: RecordingEngineHost, folder: String,
                                  check: (Bool, String) -> Void, wait: (TimeInterval, () -> Bool) -> Bool) {
    let profile = "Moves"
    let kinds = ScriptItemKind.allCases
    let ours = ["mine", "shared", "synced"]

    // A package or module with a folder of each kind in it, and one item in each, off
    func itemsXML(_ name: String) -> String {
        let packages = ["Trigger", "Timer", "Alias", "Action", "Script", "Key"].map { tag in
            let item = "<\(tag) isActive=\"no\" isFolder=\"no\"><name>\(name) item</name><script></script></\(tag)>"
            return "<\(tag)Package><\(tag)Group isActive=\"no\" isFolder=\"yes\"><name>\(name) folder</name>"
                + "<script></script>\(item)</\(tag)Group></\(tag)Package>"
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE MudletPackage>\n<MudletPackage version=\"1.001\">"
            + packages.joined() + "</MudletPackage>\n"
    }

    var opens = 0
    var closes = 0
    func open() {
        opens += 1
        do {
            try control.openProfile(profile, passwords: ProfilePasswords(), connect: false, alongside: true)
        } catch {
            check(false, "openProfile for the moves: \(error)")
        }
        _ = wait(30) {
            host.events.count { if case .opened(profile, _, _) = $0 { true } else { false } } == opens
        }
    }
    func close() {
        closes += 1
        do {
            try control.closeProfile(profile)
        } catch {
            check(false, "closeProfile for the moves: \(error)")
        }
        check(wait(30) { host.events.count { $0 == .closed(profile) } == closes }, "the profile of the moves closed")
    }
    func listed(_ kind: ScriptItemKind) -> [ScriptItemInfo] { (try? host.sessions[profile]?.scriptItems(kind)) ?? [] }
    func named(_ kind: ScriptItemKind, _ name: String) -> ScriptItemInfo? { listed(kind).first { $0.name == name } }
    // What this made there, in order: a new profile has packages of its own
    func children(_ kind: ScriptItemKind, _ parent: Int?) -> [String] {
        listed(kind).filter { $0.parent == parent && ours.contains($0.name) }.map(\.name)
    }
    /// Checks that each kind has these folders at the top level, and those in its folder mine
    func checkTree(_ top: [String], mine: [String], _ what: String) {
        let wrong = kinds.filter { children($0, 0) != top || children($0, named($0, "mine")?.id) != mine }
        let found = wrong.map { "\($0): \(children($0, 0)), \(children($0, named($0, "mine")?.id))" }
        check(wrong.isEmpty, "\(what)\(found.isEmpty ? "" : ": \(found)")")
    }
    /// The refusal of a move, or nil
    func move(_ kind: ScriptItemKind, _ item: Int?, into parent: Int?, at position: Int) -> String? {
        do {
            guard let item, let parent else { return "not listed" }
            try host.sessions[profile]?.moveScriptItem(kind, item: item, parent: parent, position: position)
            return nil
        } catch {
            return error.reason
        }
    }
    /// Checks that a move of each kind is taken
    func checkMoves(_ what: String, _ move: (ScriptItemKind) -> String?) {
        let refused = kinds.compactMap { kind in move(kind).map { "\(kind): \($0)" } }
        check(refused.isEmpty, "\(what)\(refused.isEmpty ? "" : ": \(refused)")")
    }
    let package = folder + "/shared.xml"
    let module = folder + "/synced.xml"
    func install() {
        func answers() -> [FrontendEvent] {
            (host.frontends[profile]?.events ?? []).filter {
                if case .packageInstalled(package, _, _) = $0 { true } else { false }
            }
        }
        let before = answers().count
        do {
            try host.sessions[profile]?.installPackage(package)
        } catch {
            check(false, "installPackage: \(error)")
        }
        _ = wait(30) { answers().count > before }
        check(answers().last == .packageInstalled(path: package, result: .installed, error: ""),
              "the package is installed: \(String(describing: answers().last))")
    }
    func uninstall() {
        do {
            try host.sessions[profile]?.uninstallPackage("shared")
        } catch {
            check(false, "uninstallPackage: \(error)")
        }
    }

    do {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try itemsXML("shared").write(toFile: package, atomically: true, encoding: .utf8)
        try itemsXML("synced").write(toFile: module, atomically: true, encoding: .utf8)
        try control.saveProfile(Profile(name: profile, host: "127.0.0.1", port: 23))
    } catch {
        check(false, "the package, the module and the profile of the moves: \(error)")
    }
    open()
    for kind in kinds {
        _ = try? host.sessions[profile]?.addScriptItem(kind, parent: 0, position: 9999, folder: true, name: "mine")
    }
    install()
    host.sessions[profile]?.runLua("installModule([[\(module)]])")
    _ = wait(30) { kinds.allSatisfy { named($0, "synced") != nil } }
    checkTree(ours, mine: [], "a package and a module each bring a folder of every kind")
    let pinned = kinds.map { listed($0).filter(\.pinned).map(\.name) }
    check(pinned == kinds.map { _ in ["synced"] },
          "only the module's own folder is pinned, not what is in it nor a package's: \(pinned)")

    let refusals = kinds.map { move($0, named($0, "synced")?.id, into: 0, at: 0) }
    check(refusals.allSatisfy { $0?.hasPrefix("A module's own folder stays") == true }, "and it is not moved: \(refusals)")
    checkMoves("a package's folder moves up a place") { kind in
        let top = listed(kind).filter { $0.parent == 0 }
        return move(kind, named(kind, "shared")?.id, into: 0, at: top.firstIndex { $0.name == "mine" } ?? -1)
    }
    checkTree(["shared", "mine", "synced"], mine: [], "in every kind")
    checkMoves("and into a folder") { move($0, named($0, "shared")?.id, into: named($0, "mine")?.id, at: 0) }
    checkTree(["mine", "synced"], mine: ["shared"], "in every kind")

    close()
    open()
    checkTree(["mine", "synced"], mine: ["shared"], "the save keeps where it was moved")
    check(kinds.allSatisfy { named($0, "shared").map { $0.package == "shared" && !$0.pinned } == true
              && named($0, "synced")?.pinned == true }, "and whose it is, and the module's is still pinned")

    uninstall()
    checkTree(["mine", "synced"], mine: ["shared"],
              "an uninstall leaves the folder in the one it was moved into, as on the desktop")
    install()
    checkTree(["mine", "synced", "shared"], mine: ["shared"], "and installed again, it is there twice")
    checkMoves("the new one moves to the top of the list") { kind in
        move(kind, listed(kind).first { $0.name == "shared" && $0.parent == 0 }?.id, into: 0, at: 0)
    }
    checkTree(["shared", "mine", "synced"], mine: ["shared"], "in every kind")
    uninstall()
    checkTree(["mine", "synced"], mine: ["shared"], "from where an uninstall still takes it")

    checkMoves("a folder moves into a module's") { move($0, named($0, "shared")?.id, into: named($0, "synced")?.id, at: 0) }
    checkMoves("one past it") { move($0, named($0, "mine")?.id, into: 0, at: 9999) }
    checkMoves("and an item out of it") { move($0, named($0, "synced item")?.id, into: named($0, "mine")?.id, at: 0) }
    checkTree(["synced", "mine"], mine: [], "in every kind")
    close()
    open()
    checkTree(["mine", "synced"], mine: [], "but of a module not synced none of it is kept, as on the desktop")
    check(kinds.allSatisfy { named($0, "shared") == nil }, "nor what was moved into it")
    let copies = kinds.map { kind in
        let items = listed(kind)
        return items.filter { $0.name == "synced item" }
            .map { copy in items.first { $0.id == copy.parent }?.name ?? "" }.sorted()
    }
    check(copies == kinds.map { _ in ["mine", "synced folder"] },
          "and what was moved out of it is there again beside the one moved: \(copies)")
    close()
}
