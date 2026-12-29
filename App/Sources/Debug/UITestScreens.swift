#if DEBUG
    import MudletCore
    import MudletCoreTesting
    import SwiftUI

    /// The screen a UI test asks for with `-uiTestScreen <name>`, shown in place of the start screen over a fake engine
    /// with one game connected, so that a screen nothing opens yet, or one deep in a flow, is audited at the largest
    /// text size, in double length and right to left (`UITestCase.checkScreen(uiTestScreen:)`). With
    /// `-toastStays YES`, its notices that follow `toastStaysForTests` stay until closed. Debug builds only.
    ///
    /// A lane adds its screen with one line in `screens`: its name, and the view made from the `Context`.
    @MainActor
    enum UITestScreens {
        static var requested: String? { UserDefaults.standard.string(forKey: "uiTestScreen") }

        /// What a screen is made from: the app's engine, a fake one, and its one game, "Fake", connected.
        @MainActor
        struct Context {
            let engine: AppEngine
            let game: GameSession
            let kept = GameScreenState()
        }

        static let screens: [String: @MainActor (Context) -> AnyView] = [
            "about": { context in AnyView(NavigationStack { AboutView(engine: context.engine) }) },
            "report": { context in AnyView(NavigationStack { ReportProblemView(engine: context.engine) }) },
            "game": { context in
                AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            "gamePasswordUnderSettings": { context in
                // The game asks for a password a moment after something has come over it
                AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine)
                    .task {
                        context.game.hiddenInput(false)
                        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
                        while scene?.keyWindow?.rootViewController?.presentedViewController == nil {
                            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
                        }
                        guard (try? await Task.sleep(for: .seconds(6))) != nil else { return }
                        context.game.hiddenInput(true)
                    })
            },
            "gameKeepsSentLine": { context in
                // Logged in, once, as the host makes the screen again on each update. Auto-clear off in the game's
                // own settings, as a profile copied from the desktop has it, though the app's default is on: read
                // again, as the game read its settings as it loaded
                if let fake = context.game.engine as? FakeEngine {
                    if fake.sent.isEmpty {
                        fake.send("Ann")
                        fake.sendHidden("secret")
                    }
                    fake.configValues[AppSetting.clearInputAfterSend.key] = .bool(false)
                    try? context.game.settings.refresh()
                }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            "gameCaretTab": { context in
                caretOnTab(context)
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            // With a word Tab would complete, and bindings on Up, the history's, on a letter, on an 8 not the number
            // pad's and on Select text's Command-A
            "gameCaretTabAndUpBound": { context in
                caretOnTab(context)
                if let fake = context.game.engine as? FakeEngine, fake.keyBindings.isEmpty {
                    fake.send("wave")
                    fake.completions = ["zz": "zzyzx"]
                    let bound = [
                        KeyBinding(key: QtKeys.up), KeyBinding(key: 0x42), KeyBinding(key: 0x38),
                        KeyBinding(key: 0x41, modifiers: KeyModifier.meta.bit),
                    ]
                    fake.keyBindings = Set(bound)
                    fake.boundCommand = "bow"
                    context.game.keyBindings(bound)
                }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            // As many lines as are kept, and 30 more each second, for which the oldest go
            "gameCaretTabFight": { context in
                caretOnTab(context)
                fight(context)
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            // The fight with a binding on Up
            "gameBoundFight": { context in
                BindingProbe.start()
                caretOnTab(context)
                if let fake = context.game.engine as? FakeEngine, fake.keyBindings.isEmpty {
                    let up = KeyBinding(key: QtKeys.up)
                    fake.keyBindings = [up]
                    fake.boundCommand = "bow"
                    context.game.keyBindings([up])
                }
                if !UserDefaults.standard.bool(forKey: "quietGame") { fight(context) }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            // The same, begun ten seconds after a finger was first on the text
            "gameFightOnceTouched": { context in
                fight(context) {
                    while !context.kept.place.touched { try await Task.sleep(for: .milliseconds(50)) }
                    try await Task.sleep(for: .seconds(10))
                }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            "gameCaretTabLong": { context in
                caretOnTab(context)
                if context.game.linesAdded < 2000 {
                    for number in 0..<2000 {
                        context.game.line(
                            "Line \(number) of a long game", runs: [], isPrompt: false, time: 0, lineId: 0)
                    }
                }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            "startBindsHelpsKey": { context in
                bindHelpsKey(context)
                return AnyView(RootView(engine: context.engine))
            },
            "startWithMap": { context in
                if let fake = context.game.engine as? FakeEngine, fake.map == nil {
                    fake.map = FakeMapSession(map: .demo)
                }
                return AnyView(RootView(engine: context.engine))
            },
            "startWithMapAndRightBound": { context in
                if let fake = context.game.engine as? FakeEngine, fake.map == nil {
                    fake.map = FakeMapSession(map: .demo)
                    let right = KeyBinding(key: QtKeys.right)
                    fake.keyBindings = [right]
                    fake.boundCommand = "bow"
                    context.game.keyBindings([right])
                }
                return AnyView(RootView(engine: context.engine))
            },
            "gameRefusedCertificate": { context in
                context.game.certificateRefused(
                    RefusedCertificate(issuedTo: "other.example", serial: "02", others: true))
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            "gameRefusedCertificateAsTyped": { context in
                // Once a line is sent by a player logged in, as a game that connects again may be refused then, and has
                // no password to ask for with it
                let fake = context.game.engine as? FakeEngine
                if let fake, fake.sent.isEmpty {
                    fake.send("Ann")
                    fake.sendHidden("secret")
                    fake.configValues["sslIgnoreSelfSigned"] = .bool(false)
                }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine)
                    .task {
                        while fake?.sent.last != "x" {
                            guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
                        }
                        context.game.certificateRefused(
                            RefusedCertificate(
                                issuedTo: "fake.example", issuer: "Fake CA", serial: "01", selfSigned: true,
                                errors: ["The certificate is self-signed, and untrusted"]))
                    })
            },
            "settingsSecurity": { context in
                context.game.certificateRefused(
                    RefusedCertificate(
                        issuedTo: "fake.example", issuer: "Fake CA", serial: "01", selfSigned: true,
                        errors: ["The certificate is self-signed, and untrusted"]))
                return AnyView(
                    NavigationStack { SettingsPageView(page: .security, owner: context.game.settings) }
                        .environment(context.engine))
            },
            "settingsLogging": { context in
                let folder = context.game.logFolder
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                // Enough that the page is not at its foot where the newest is in view, as the audit takes a list's last
                // text there for one that does not grow
                for day in 15...26 {
                    let file = folder.appending(path: "2026-12-\(day)#10-00-00.html")
                    try? Data("<p>Welcome</p>".utf8).write(to: file)
                    try? FileManager.default.setAttributes(
                        [.modificationDate: Date(timeIntervalSince1970: 1_796_000_000 + Double(day) * 86_400)],
                        ofItemAtPath: file.path)
                }
                return AnyView(
                    NavigationStack { SettingsPageView(page: .logging, owner: context.game.settings) }
                        .environment(context.engine))
            },
            "gameLinkNotSent": { context in
                // The longest of its messages
                AnyView(
                    NavigationStack {
                        GameView(
                            game: context.game, profile: context.engine.profiles.first, kept: context.kept,
                            linkNotSent: ToastMessage(String(localized: .linkGmcpOff)))
                    }
                    .environment(\.toastStaysForTests, true)
                    .environment(context.engine))
            },
            "profileEditor": { context in
                AnyView(
                    ProfileEditor(engine: context.engine, profile: context.engine.profiles.first)
                        .environment(ProfileTransfers(engine: context.engine)))
            },
            "newProfile": { context in
                AnyView(
                    ProfileEditor(engine: context.engine, profile: nil).environment(
                        ProfileTransfers(engine: context.engine)))
            },
            "changelog": { _ in AnyView(NavigationStack { ChangelogView() }) },
            // The colour dialog and the language sheet over nothing: XCTest's audit of a sheet measures what lies
            // behind it too, and over Settings and the start screen it outruns the audit's time on CI's simulator
            "colourDialog": { _ in
                let setting = AppSetting.foregroundColour
                let preview = ColourPreview.of(setting)
                return AnyView(
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                        .sheet(isPresented: .constant(true)) {
                            ColourDialog(
                                title: Text(.settingsColourForeground), initial: setting.defaultValue,
                                mudlets: setting.mudletDefault, preview: preview,
                                otherRgb: preview.other.defaultValue
                            ) { _ in }
                        })
            },
            "languageSheet": { _ in
                AnyView(
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                        .sheet(isPresented: .constant(true)) { AppLanguageSheet() })
            },
            "settingsHub": { context in
                AnyView(
                    SettingsView(settings: context.engine.settings, games: [context.game.settings], close: {})
                        .environment(context.engine))
            },
            // As in an iPad's window too narrow for two columns, which XCTest cannot make
            "settingsNarrow": { context in
                AnyView(
                    SettingsView(settings: context.engine.settings, games: [context.game.settings], close: {})
                        .environment(\.horizontalSizeClass, .compact)
                        .environment(context.engine))
            },
            "fontList": { context in
                // One added too, with its button to remove it and what came of adding it. Once: the closure runs again as
                // the host's view does, and an added font is the one picked
                if context.engine.fonts.outcome == nil,
                    let vera = Bundle.main.url(forResource: "VeraMono", withExtension: "ttf")
                {
                    context.engine.fonts.add(vera)
                }
                // Not in the sheet Settings shows it in: in the window ScreenHost makes on an iPad, a sheet asked for as
                // the window comes up is not shown
                return AnyView(FontList(fonts: context.engine.fonts, settings: context.engine.settings))
            },
            "listedGame": { _ in
                // One with a description and links
                let games = ListedGames.load()
                return AnyView(
                    ListedGameDetail(game: games.first { $0.name == "Abandoned Realms" } ?? games[0], connect: {}))
            },
            "mapAutoDownload": { context in
                // A profile with no map, whose game offers one: it downloads it by itself, the notice over the text.
                // Once: the closure runs again as the host's view does
                if let fake = context.game.engine as? FakeEngine, fake.map == nil {
                    fake.map = FakeMapSession(map: FakeMap())
                    fake.map?.offer(host: "maps.example.org")
                }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            "mapCorner": { context in
                // A profile with a map, drawn small in the corner of the text, as by default
                if let fake = context.game.engine as? FakeEngine, fake.map == nil {
                    fake.map = FakeMapSession(map: .demo)
                }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            "mapCornerLinks": { context in mapCornerOverLinks(context, dropped: false) },
            "mapCornerDropped": { context in mapCornerOverLinks(context, dropped: true) },
            "gameScriptWindows": { context in
                // The fake game's chat window and button bar, as it gives them once logged in, and a package's command
                // for the Extensions menu, only the first time: the host calls this closure again each time its view updates
                if let fake = context.game.engine as? FakeEngine, context.game.scriptWindows.buttonBars.isEmpty {
                    fake.play(FakeGame.demo.afterPassword)
                    context.game.commands([
                        AddonCommandInfo(id: 1, package: "Fake UI", name: "Show the chat", onMenu: true)
                    ])
                }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            "scriptLabels": { context in
                // A script's labels: a small button, a menu of three, one with a link, and two in a scroll box. The
                // game's text says what each is sent, but for a pointer's moving over it
                if let fake = context.game.engine as? FakeEngine, context.game.scriptWindows.state.windows.isEmpty {
                    fake.onPointer = { [weak fake] label, event in
                        guard event.kind != .move else { return }
                        fake?.play(.line(FakeText("\(label) \(event.kind) \(event.button)")))
                    }
                    fake.onLabelLink = { [weak fake] label, href in
                        fake?.play(.line(FakeText("\(label) follows \(href)")))
                    }
                    fake.play(scriptLabels)
                }
                return AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine))
            },
            "consoleStyles": { context in
                AnyView(
                    NavigationStack {
                        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                    }
                    .environment(context.engine)
                    .onAppear { playStyledLines(context.game) })
            },
            "map": { context in map(context) },
            "mapDrawn": { context in
                if let fake = context.game.engine as? FakeEngine, fake.map == nil {
                    fake.map = FakeMapSession(map: .demo)
                }
                return map(context)
            },
            // The sheets that edit a room, each field with something in it: the Kitchen, whose symbol is K
            "mapRoomDetails": { context in
                mapRoom(context) { AnyView(RoomDetailsSheet(room: $0, model: context.game.mapModel)) }
            },
            "mapRoomExits": { context in
                mapRoom(context) { AnyView(RoomExitsSheet(room: $0, model: context.game.mapModel, way: "w")) }
            },
            "mapRoomArea": { context in
                mapRoom(context) { AnyView(RenameAreaSheet(room: $0, model: context.game.mapModel)) }
            },
            "mapFile": { context in mapFile(context) },
            "scripts": { context in scripts(context) },
            "scriptsErrors": { context in scriptsErrors(context, design: .current) },
            "scriptsErrorsWorkbench": { context in scriptsErrors(context, design: .workbench) },
            "scriptsErrorsOnePage": { context in scriptsErrors(context, design: .onePage) },
            "scriptsErrorsRecipes": { context in scriptsErrors(context, design: .recipes) },
            "scriptsWorkbench": { context in scripts(context, design: .workbench) },
            "scriptsWorkbenchItem": { context in scripts(context, design: .workbench, atItem: true) },
            "scriptsOnePage": { context in scripts(context, design: .onePage) },
            "scriptsOnePageItem": { context in scripts(context, design: .onePage, atItem: true) },
            "scriptsRecipes": { context in scripts(context, design: .recipes) },
            "scriptsRecipesItem": { context in scripts(context, design: .recipes, atItem: true) },
            "scriptsRecipesThen": { context in scripts(context, design: .recipes, atItem: true, part: .then) },
            "scriptsMovesFolder": { context in scripts(context, moves: true, at: [.folder(.trigger, 0)]) },
            "scriptsWorkbenchMoves": { context in scripts(context, design: .workbench, moves: true) },
            "scriptsOnePageMoves": { context in scripts(context, design: .onePage, moves: true) },
            "scriptsRecipesMoves": { context in scripts(context, design: .recipes, moves: true) },
            "luaField": { _ in AnyView(NavigationStack { LuaFieldScreen() }) },
            "variables": { context in
                seedVariables(context.game.engine)
                return AnyView(NavigationStack { VariablesView(variables: LuaVariables(engine: context.game.engine)) })
            },
            "errorConsole": { context in
                let engine = context.game.engine
                return AnyView(
                    NavigationStack {
                        ErrorConsoleView(
                            errors: ErrorConsole(engine: engine), library: ScriptLibrary(engine: engine),
                            path: .constant([]))
                    })
            },
            // Of a trigger, of none and of a trigger again
            "errorConsoleLinks": { context in
                let errors = ErrorConsole(engine: context.game.engine)
                for (n, name) in [(Int64(1), "First"), (2, ""), (3, "Last")] {
                    errors.entryAdded(
                        ErrorConsoleEntry(
                            n: n, object: name, message: "error \(n)", kind: name.isEmpty ? "" : "trigger",
                            item: name.isEmpty ? 0 : Int(n)))
                }
                return AnyView(
                    NavigationStack {
                        ErrorConsoleView(
                            errors: errors, library: ScriptLibrary(engine: context.game.engine), path: .constant([])
                        )
                        .navigationDestination(for: ScriptRoute.self) { _ in
                            Text(verbatim: "The item").navigationTitle(Text(verbatim: "Item"))
                        }
                    })
            },
            "errorConsoleFilling": { context in
                AnyView(NavigationStack { FillingErrorConsole(engine: context.game.engine, every: .seconds(1)) })
            },
            "errorConsoleFlooded": { context in
                AnyView(NavigationStack { FillingErrorConsole(engine: context.game.engine, every: .milliseconds(200)) })
            },
            "triggerFromLine": { context in
                AnyView(
                    NavigationStack {
                        TriggerFromLineView(
                            library: ScriptLibrary(engine: context.game.engine), line: "You see a brass lantern here.",
                            recent: ["You see a brass lantern here.", "The lantern flickers."], made: { _ in })
                    })
            },
            "packages": { context in packages(context, tab: .installed) },
            "packageDetail": { _ in
                let markdown = """
                    # Generic Mapper

                    Maps **most** games. Read [its manual](https://wiki.mudlet.org/w/Mapping_script) first.

                    ## Commands

                    * `map basics` - How to start,
                      in a few steps
                    * `map help`
                        1. Lists each command

                    > It needs a map.

                    ---

                    ```lua
                    send("look")
                    echo("done")
                    ```

                    | Key | Does |
                    | --- | --- |
                    | F1 | Help |
                    """
                return AnyView(
                    NavigationStack {
                        PackageDetailView(
                            package: PackageInfo(
                                name: "generic_mapper", title: "Generic Mapper", author: "Mudlet", version: "1.0",
                                description: markdown)
                        ) {}
                    })
            },
            "repositoryPackage": { _ in
                AnyView(
                    NavigationStack {
                        RepositoryPackageView(
                            entry: RepositoryPackage(
                                name: "enable-accessibility", title: "Enable accessibility", author: "Mudlet",
                                version: "1.0", description: "Reads the game aloud.\n\n- To start: `mudlet access on`")
                        ) {
                            Button {
                            } label: {
                                Text(.packagesInstall)
                            }
                            .buttonStyle(.bordered)
                        }
                    })
            },
            "packagesExplore": { context in packages(context, tab: .explore) },
            "packagesUpdates": { context in packages(context, tab: .updates) },
            "history": { context in
                AnyView(
                    HistorySheet(
                        state: CommandSuggestions.state(for: context.game.name), onPick: { _ in }, onSend: { _ in })
                )
            },
            "switcher": { context in
                let games = OpenGames(appActive: true)
                games.opened(context.game.name, state: .loaded)
                games.opened("Another game", state: .loaded)
                return AnyView(
                    GameSwitcherSheet(
                        games: games, stateOf: ConnectionState.init(openGame:), bringToFront: { _ in },
                        close: { _ in true }, openAnother: {}))
            },
            "certificate": { _ in
                AnyView(
                    CertificateQuestion(
                        certificate: RefusedCertificate(
                            issuedTo: "fake.example", issuer: "Fake CA", serial: "01", expired: true,
                            selfSigned: true),
                        accept: { nil }, openSettings: { _ in }, cancel: {}))
            },
            "certificateOthers": { _ in
                AnyView(
                    CertificateQuestion(
                        certificate: RefusedCertificate(
                            issuedTo: "other.example", issuer: "Fake CA", serial: "02", others: true,
                            errors: ["The host name did not match any of the valid hosts for this certificate"]),
                        accept: { nil }, openSettings: { _ in }, cancel: {}))
            },
            "remotePairing": { context in AnyView(RemoteScreen(engine: context.engine, pc: nil)) },
            "remoteScan": { _ in AnyView(PairingScannerView(camera: ScriptedCamera(.allowed)) { _ in }) },
            "remoteScanDenied": { _ in AnyView(PairingScannerView(camera: ScriptedCamera(.denied)) { _ in }) },
            "remoteGame": { context in
                let run = [
                    ScriptedPC.hello(), ScriptedPC.line(1, "Welcome to Fake MUD!"),
                    ScriptedPC.status("profile", "Fake loaded"), ScriptedPC.status("connection", "connected"),
                    ScriptedPC.synced(1),
                ]
                return AnyView(RemoteScreen(engine: context.engine, pc: ScriptedPC([run])))
            },
            "remoteFailed": { context in AnyView(RemoteScreen(engine: context.engine, pc: ScriptedPC([]))) },
            "selfTest": { context in
                AnyView(
                    NavigationStack {
                        SelfTestView(
                            selfTest: SelfTest(), control: context.engine.control, session: { context.game.engine })
                    })
            },
        ]

        /// Playing through Mudlet on a PC that says what it is given; not paired for none
        private struct RemoteScreen: View {
            let engine: AppEngine
            // Kept from the first time: the host runs a screen's closure again as its view updates
            @State private var remote: RemoteGame

            init(engine: AppEngine, pc: ScriptedPC?) {
                self.engine = engine
                var timing = RemoteLink.Timing()
                // Still for as long as a check takes
                timing.retry = { _ in .seconds(3600) }
                let play = RemotePlay(passwords: PasswordStore(items: MemorySecrets()), timing: timing) { _ in
                    pc ?? ScriptedPC([])
                }
                let remote = RemoteGame(play: play, settings: engine.settings) { true }
                if pc != nil { _ = remote.pair(link: ScriptedPC.link) }
                _remote = State(initialValue: remote)
            }

            var body: some View {
                NavigationStack { RemotePlayView(remote: remote) }.environment(engine)
            }
        }

        /// The error console as full as it gets, and then an error each so often, as of a trigger failing on each line
        private struct FillingErrorConsole: View {
            let engine: any IEngine
            let every: Duration
            @State private var errors: ErrorConsole?

            var body: some View {
                // Not a Group, whose task would wait for what it is to make
                ZStack {
                    if let errors {
                        ErrorConsoleView(errors: errors, library: ScriptLibrary(engine: engine), path: .constant([]))
                    }
                }
                .task {
                    let filling = ErrorConsole(engine: engine)
                    // Rows of two heights, which the list guesses until each is drawn
                    @MainActor func add(_ n: Int) {
                        let start = n.isMultiple(of: 3) ? "in a script\nof the game's:\n" : ""
                        filling.entryAdded(ErrorConsoleEntry(n: Int64(n), message: start + "error \(n)"))
                    }
                    for n in 1...EngineLimits.maxErrorConsoleEntries { add(n) }
                    errors = filling
                    for n in (EngineLimits.maxErrorConsoleEntries + 1)... {
                        guard (try? await Task.sleep(for: every)) != nil else { return }
                        add(n)
                    }
                }
            }
        }

        /// An item's Lua on its own, empty, for a test that types in it
        private struct LuaFieldScreen: View {
            @State private var code = ""

            var body: some View {
                Form { LuaField(code: $code, problem: nil) }
            }
        }

        // Made once, as the host runs a screen's closure again, and the view keeps what it was first given
        private static var packageScreen: (PackageManager, PackageRepositoryBrowser<UIImage>, URL)?

        /// The package manager over the fake engine: two packages installed, one of them with a newer version in a
        /// repository index the screen gives, so nothing reaches GitHub
        static func packages(_ context: Context, tab: PackagesView.PackagesTab) -> AnyView {
            if packageScreen == nil {
                if let fake = context.game.engine as? FakeEngine, fake.packageStore.installed.isEmpty {
                    fake.packageStore.put(
                        PackageInfo(name: "generic_mapper", title: "Generic Mapper", author: "Mudlet", version: "1.0"))
                    fake.packageStore.put(PackageInfo(name: "deleteOldProfiles", title: "Delete old profiles"))
                    fake.packageStore.files = [
                        "generic_mapper.mpackage": PackageInfo(
                            name: "generic_mapper", title: "Generic Mapper", author: "Mudlet", version: "2.0"),
                        "enable-accessibility.mpackage": PackageInfo(
                            name: "enable-accessibility", title: "Enable accessibility", author: "Mudlet",
                            version: "1.0"),
                    ]
                }
                // The game's own, which the engine's answers reach
                let manager = context.game.packages
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("uiTest", isDirectory: true)
                let profile = folder.appendingPathComponent("profile", isDirectory: true)
                let downloads = folder.appendingPathComponent("downloads", isDirectory: true)
                // An index an earlier launch kept would be read in place of this one
                try? FileManager.default.removeItem(at: folder)
                try? FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
                let index = #"""
                    {"packages": [
                    {"mpackage": "generic_mapper", "title": "Generic Mapper", "author": "Mudlet", "version": "2.0",
                     "description": "A mapper for most games", "filename": "generic_mapper.mpackage", "icon": ""},
                    {"mpackage": "enable-accessibility", "title": "Enable accessibility", "author": "Mudlet",
                     "version": "1.0", "description": "Reads the game aloud", "filename": "enable-accessibility.mpackage",
                     "icon": ""}]}
                    """#
                let repository = PackageRepositoryBrowser<UIImage>(
                    profileFolder: profile, downloads: downloads, packages: manager, fetch: { _ in Data(index.utf8) },
                    decode: { UIImage(data: $0) })
                packageScreen = (manager, repository, downloads)
            }
            guard let (manager, repository, downloads) = packageScreen else { return AnyView(EmptyView()) }
            return AnyView(
                PackagesView(
                    game: context.game.name, manager: manager, repository: repository, downloads: downloads, tab: tab))
        }

        /// What `scriptLabels` shows
        private static var scriptLabels: [FakeOutput] {
            func label(_ name: String, _ frame: Rect, parent: String = "") -> ScriptWindowInfo {
                ScriptWindowInfo(
                    name: name, kind: WindowKind.label, parent: parent,
                    parentKind: parent.isEmpty ? "" : WindowKind.scrollBox, geometry: frame, visible: true, shown: true)
            }
            func button(_ name: String, toolTip: String = "") -> LabelInfo {
                LabelInfo(
                    name: name, text: name, toolTip: toolTip, accessibleButton: true,
                    styleSheet: "background-color: #204060; color: white;")
            }
            return [
                .windows(
                    [
                        label("heal", Rect(x: 20, y: 240, width: 120, height: 20)),
                        label("north", Rect(x: 240, y: 240, width: 120, height: 20)),
                        label("south", Rect(x: 240, y: 260, width: 120, height: 20)),
                        label("east", Rect(x: 240, y: 280, width: 120, height: 20)),
                        label("news", Rect(x: 20, y: 160, width: 200, height: 40)),
                        ScriptWindowInfo(
                            name: "box", kind: WindowKind.scrollBox,
                            geometry: Rect(x: 20, y: 320, width: 200, height: 100), visible: true, shown: true),
                        label("first", Rect(x: 0, y: 0, width: 190, height: 80), parent: "box"),
                        label("last", Rect(x: 0, y: 400, width: 190, height: 80), parent: "box"),
                    ],
                    labels: [
                        button("heal", toolTip: "Casts heal on you"),
                        LabelInfo(name: "news", text: "<a href=\"send:news\">Read the news</a>"),
                        button("north"), button("south"), button("east"), button("first"), button("last"),
                    ])
            ]
        }

        /// Overlined text, as SGR 53 starts it and 55 ends it, plain and reversed; once, as the screen can appear again
        static func playStyledLines(_ game: GameSession) {
            guard let fake = game.engine as? FakeEngine, !game.lines.contains(where: { $0.text.hasPrefix("Overlined") })
            else { return }
            fake.play([
                .line(FakeText("Overlined", fg: 11, attributes: .overline).plus(", and not", fg: 7)),
                .line(
                    FakeText(
                        "Overlined and reversed", fg: ColorRun.rgb(0xFFFF00), bg: ColorRun.rgb(0x000080),
                        attributes: [.overline, .reverse])),
            ])
        }

        /// Globals with a table in them, so the Variables screen has rows to audit: the fake engine has none of its own,
        /// and refuses a read of a path it has no table at
        private static weak var designEngine: AppEngine?

        /// The script library in design, or as the settings have it, at its top, at the trigger "You hit" or at start;
        /// with moves, its triggers have more to move among
        static func scripts(
            _ context: Context, design: ScriptEditorDesign? = nil, atItem: Bool = false,
            part: RecipePart? = nil, moves: Bool = false, errors: ErrorConsole? = nil, at start: [ScriptRoute] = []
        ) -> AnyView {
            // Once an engine, so the library's own row can change it back: the host calls this again as its view
            // updates, and the in-process checks make an engine for each way they show the screen
            if let design, designEngine !== context.engine {
                designEngine = context.engine
                context.engine.settings.set(AppSetting.scriptEditorDesign, design)
            }
            seedScripts(context.game.engine, moves: moves)
            let engine = context.game.engine
            let hit = (engine as? FakeEngine)?.scripts.items[.trigger]?.first { $0.name == "You hit" }
            var start = start
            if atItem, let hit {
                start = [.item(hit.key)] + (part.map { [.recipe(hit.key, $0, line: nil)] } ?? [])
            }
            return AnyView(
                ScriptLibraryView(
                    library: ScriptLibrary(engine: engine), variables: LuaVariables(engine: engine),
                    errors: errors ?? ErrorConsole(engine: engine), start: start
                )
                .environment(\.scriptsGame, context.game)
                .environment(context.engine))
        }

        /// The script library in design, with an error at line 30 of the Lua of "You hit"
        static func scriptsErrors(_ context: Context, design: ScriptEditorDesign) -> AnyView {
            let engine = context.game.engine
            seedScripts(engine, lua: (1...40).map { "echo('line \($0)')" }.joined(separator: "\n"))
            let errors = ErrorConsole(engine: engine)
            let hit = (engine as? FakeEngine)?.scripts.items[.trigger]?.first { $0.name == "You hit" }
            errors.entryAdded(
                ErrorConsoleEntry(
                    n: 1, object: "You hit", message: "a nil value", kind: "trigger", item: hit?.id ?? 0, line: 30))
            return scripts(context, design: design, errors: errors)
        }

        // The map in front, under the game's title, as in the app
        static func map(_ context: Context) -> AnyView {
            AnyView(
                NavigationStack {
                    MapScreen(model: context.game.mapModel, takesFocus: true)
                        .navigationTitle(Text(verbatim: context.game.name))
                        .navigationBarTitleDisplayMode(.inline)
                })
        }

        static func mapRoom(_ context: Context, _ sheet: (RoomDetails) -> AnyView) -> AnyView {
            if let fake = context.game.engine as? FakeEngine, fake.map == nil {
                fake.map = FakeMapSession(map: .demo)
            }
            let kitchen = FakeMap.demo.details(3) ?? RoomDetails()
            return AnyView(NavigationStack { sheet(kitchen) })
        }

        /// A map file loading, held at its first progress, once a game: the host calls this again
        static func mapFile(_ context: Context) -> AnyView {
            let model = context.game.mapModel
            if let fake = context.game.engine as? FakeEngine, !model.files.busy {
                let session = FakeMapSession(map: .demo)
                fake.map = session
                session.holdsFiles = true
                let file = FileManager.default.temporaryDirectory.appending(path: "held-map.json")
                try? Data("{}".utf8).write(to: file)
                if model.files.beginLoad() { model.files.staged(.success(file)) }
            }
            // What the window over the app shows: the window itself is made over a scene's. The game is held, as the
            // engine tells it of the file a moment from now
            return AnyView(MapFileCard(run: { context.game.mapModel.files }))
        }

        // A folder of triggers with one in it, once: the host calls the screen's closure again each time it updates. With
        // moves, two more triggers after it, then the folder a package came in and a module's
        static func seedScripts(_ engine: any IEngine, moves: Bool = false, lua: String = "echo('hit')") {
            guard let fake = engine as? FakeEngine, fake.scripts.items.isEmpty else { return }
            fake.scripts.luaCheck = { code in
                let open = code.count { $0 == "(" }
                return open == code.count { $0 == ")" } ? nil : LuaProblem(line: 1, message: "')' expected")
            }
            let combat = fake.scripts.put(ScriptItem(id: 0, name: "Combat", folder: true, details: .trigger(.init())))
            fake.scripts.put(
                ScriptItem(
                    id: 0, parent: combat, name: "You hit", script: lua,
                    details: .trigger(.init(patterns: [TriggerPattern("You hit", .startOfLine)]))))
            guard moves else { return }
            for name in ["Greet", "Wave"] {
                fake.scripts.put(
                    ScriptItem(id: 0, name: name, details: .trigger(.init(patterns: [.init(name, .exact)]))))
            }
            for package in ["shared", "synced"] {
                let folder = fake.scripts.put(
                    ScriptItem(id: 0, name: package, folder: true, package: package, details: .trigger(.init())))
                if package == "synced" { fake.scripts.pinned = [ScriptItemKey(.trigger, folder)] }
            }
        }

        static func seedVariables(_ engine: any IEngine) {
            guard let fake = engine as? FakeEngine else { return }
            let gmcp = VariableKey(name: "gmcp")
            let char = VariableKey(name: "Char")
            fake.scripts.variables = [
                []: Variables(variables: [
                    Variable(key: gmcp, type: .table, members: 1),
                    Variable(key: VariableKey(name: "target"), type: .string, value: "rat"),
                    Variable(key: VariableKey(name: "timerID"), type: .number, value: "1234567", hidden: true),
                ]),
                [gmcp]: Variables(variables: [Variable(key: char, type: .table, members: 1)]),
                [gmcp, char]: Variables(variables: [
                    Variable(key: VariableKey(name: "hp"), type: .number, value: "300")
                ]),
            ]
        }

        static func context() throws -> Context? {
            // What another check of the screens left decided, which a game reads as it opens
            MapAutoDownloadStore().forget(profile: "Fake")
            // And the log `settingsLogging` made
            try? FileManager.default.removeItem(
                at: LogFiles.folder(profiles: ReportCollector.profilesFolder, profile: "Fake"))
            let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
            let settings = AppSettings(store: MemorySettingsStore())
            // A folder of each check's own, as the fonts one adds would be another's
            let fonts = URL.temporaryDirectory.appending(path: "test-fonts-\(UUID().uuidString)")
            let engine = AppEngine(
                passwords: PasswordStore(items: MemorySecrets()), control: control, settings: settings,
                fonts: ConsoleFonts(settings: settings, folder: fonts), repositoryFetch: AppEngine.noRepository)
            control.host = engine
            return try engine.connect("Fake").map { Context(engine: engine, game: $0) }
        }

        /// "mapCorner" over text that is a link wherever it is tapped, its connection lost if dropped
        private static func mapCornerOverLinks(_ context: Context, dropped: Bool) -> AnyView {
            // Once, as for "mapCorner"
            if let fake = context.game.engine as? FakeEngine, fake.map == nil {
                fake.map = FakeMapSession(map: .demo)
                let text = String(repeating: "A way north. ", count: 12)
                let link = [ColorRun(start: 0, length: text.count, link: 1)]
                // More than an iPad shows, or the map's side has no text
                for _ in 0..<80 { context.game.line(text, runs: link, isPrompt: false, time: 0, lineId: 0) }
                if dropped { fake.play([.disconnect]) }
            }
            return AnyView(
                NavigationStack {
                    GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
                }
                .environment(context.engine))
        }

        /// Logged in once only, as the host makes the screen again on each update; Tab made the caret key, and the
        /// settings read again, as the game read them as it loaded
        private static func caretOnTab(_ context: Context) {
            guard let fake = context.game.engine as? FakeEngine else { return }
            if fake.sent.isEmpty {
                fake.send("Ann")
                fake.sendHidden("secret")
            }
            fake.configValues[AppSetting.caretKey.key] = .string(CaretKey.tab.mudletValue)
            try? context.game.settings.refresh()
        }

        /// As many lines as are kept, and 30 more each second once `begins` is over
        private static func fight(_ context: Context, once begins: @escaping @MainActor () async throws -> Void = {}) {
            let game = context.game
            // Once only, as the host makes the screen again on each update
            guard game.linesAdded < game.settings.screenLines else { return }
            let line = { (number: Int) in
                game.line("Blow \(number) of a long fight", runs: [], isPrompt: false, time: 0, lineId: 0)
            }
            for number in 0..<game.settings.screenLines { line(number) }
            Task {
                try await begins()
                while true {
                    try await Task.sleep(for: .milliseconds(33))
                    line(game.linesAdded)
                }
            }
        }

        /// A binding on Help's key that sends "bow", and Tab as the caret key
        private static func bindHelpsKey(_ context: Context) {
            // Logged in once only, as the host makes the screen again on each update
            guard let fake = context.game.engine as? FakeEngine, fake.sent.isEmpty,
                let help = GameShortcuts.binding(.help)
            else { return }
            fake.send("Ann")
            fake.sendHidden("secret")
            fake.keyBindings = [help]
            fake.boundCommand = "bow"
            context.game.keyBindings([help])
            fake.configValues[AppSetting.caretKey.key] = .string(CaretKey.tab.mudletValue)
            try? context.game.settings.refresh()
        }

        /// The screen `name`, or what went wrong, for the test's log and screenshot
        struct Host: View {
            let name: String
            @State private var context: Context?
            @State private var failure: String?

            var body: some View {
                // A ZStack is there before anything is in it, so its task runs; an empty Group may start none
                ZStack {
                    if let failure {
                        Text(verbatim: failure)
                    } else if let context {
                        if let screen = UITestScreens.screens[name] {
                            screen(context)
                        } else {
                            Text(verbatim: "No UI test screen named \(name): \(UITestScreens.screens.keys.sorted())")
                        }
                    } else {
                        ProgressView()
                    }
                }
                .environment(\.toastStaysForTests, UserDefaults.standard.bool(forKey: "toastStays"))
                .task {
                    do {
                        context = try UITestScreens.context()
                        if context == nil { failure = "The fake game did not open" }
                    } catch {
                        failure = "The fake game did not open: \(error)"
                    }
                }
            }
        }
    }
#endif
