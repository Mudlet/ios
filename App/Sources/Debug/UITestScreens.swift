#if DEBUG
    import MudletCore
    import MudletCoreTesting
    import SwiftUI

    /// The screen a UI test asks for with `-uiTestScreen <name>`, shown in place of the profile list over a fake engine
    /// with one game connected, so that a screen nothing opens yet, or one deep in a flow, is audited at the largest
    /// text size, in double length and right to left (`UITestCase.checkScreen(uiTestScreen:)`). Debug builds only.
    ///
    /// A lane adds its screen with one line in `screens`: its name, and the view made from the `Context`.
    @MainActor
    enum UITestScreens {
        static var requested: String? { UserDefaults.standard.string(forKey: "uiTestScreen") }

        /// What a screen is made from: the app's engine, a fake one, and its one game, "Fake", connected.
        struct Context {
            let engine: AppEngine
            let game: GameSession
        }

        static let screens: [String: @MainActor (Context) -> AnyView] = [
            "about": { context in AnyView(NavigationStack { AboutView(engine: context.engine) }) },
            "report": { context in AnyView(NavigationStack { ReportProblemView(engine: context.engine) }) },
            "game": { context in
                AnyView(
                    NavigationStack { GameView(game: context.game, profile: context.engine.profiles.first) }
                        .environment(context.engine))
            },
            "profileEditor": { AnyView(ProfileEditor(engine: $0.engine, profile: $0.engine.profiles.first)) },
            "newProfile": { AnyView(ProfileEditor(engine: $0.engine, profile: nil)) },
            "changelog": { _ in AnyView(NavigationStack { ChangelogView() }) },
            "listedGame": { _ in AnyView(ListedGameDetail(game: ListedGames.load()[0])) },
            "mapAutoDownload": { context in
                // A profile with no map, whose game offers one: it downloads it by itself, the notice over the text.
                // Once: the closure runs again as the host's view does
                if let fake = context.game.engine as? FakeEngine, fake.map == nil {
                    fake.map = FakeMapSession(map: FakeMap())
                    fake.map?.offer(host: "maps.example.org")
                }
                return AnyView(
                    NavigationStack { GameView(game: context.game, profile: context.engine.profiles.first) }
                        .environment(context.engine))
            },
            "mapCorner": { context in
                // A profile with a map, drawn small in the corner of the text, as by default
                if let fake = context.game.engine as? FakeEngine, fake.map == nil {
                    fake.map = FakeMapSession(map: .demo)
                }
                return AnyView(
                    NavigationStack { GameView(game: context.game, profile: context.engine.profiles.first) }
                        .environment(context.engine))
            },
            "map": { context in
                AnyView(NavigationStack { MapScreen(model: context.game.mapModel, takesFocus: true) })
            },
            "scripts": {
                let engine = $0.game.engine
                return AnyView(
                    ScriptLibraryView(
                        library: ScriptLibrary(engine: engine), variables: LuaVariables(engine: engine),
                        errors: ErrorConsole(engine: engine)))
            },
            "variables": { context in
                seedVariables(context.game.engine)
                return AnyView(NavigationStack { VariablesView(variables: LuaVariables(engine: context.game.engine)) })
            },
            "errorConsole": {
                let engine = $0.game.engine
                return AnyView(
                    NavigationStack {
                        ErrorConsoleView(
                            errors: ErrorConsole(engine: engine), library: ScriptLibrary(engine: engine),
                            path: .constant([]))
                    })
            },
            "triggerFromLine": { context in
                AnyView(
                    NavigationStack {
                        TriggerFromLineView(
                            library: ScriptLibrary(engine: context.game.engine), line: "You see a brass lantern here.",
                            recent: ["You see a brass lantern here.", "The lantern flickers."], made: { _ in })
                    })
            },
            "history": {
                AnyView(
                    HistorySheet(state: CommandSuggestions.state(for: $0.game.name), onPick: { _ in }, onSend: { _ in })
                )
            },
            "switcher": {
                let games = OpenGames(appActive: true)
                games.opened($0.game.name, state: .loaded)
                games.opened("Another game", state: .loaded)
                return AnyView(
                    GameSwitcherSheet(games: games, bringToFront: { _ in }, close: { _ in true }, openAnother: {}))
            },
            "certificate": { _ in
                AnyView(
                    CertificateQuestion(
                        certificate: RefusedCertificate(
                            issuedTo: "fake.example", issuer: "Fake CA", serial: "01", expired: true,
                            selfSigned: true),
                        accept: { nil }, cancel: {}))
            },
            "selfTest": { context in
                AnyView(
                    NavigationStack {
                        SelfTestView(
                            selfTest: SelfTest(), control: context.engine.control, session: { context.game.engine })
                    })
            },
        ]

        /// Globals with a table in them, so the Variables screen has rows to audit: the fake engine has none of its own,
        /// and refuses a read of a path it has no table at
        static func seedVariables(_ engine: any IEngine) {
            guard let fake = engine as? FakeEngine else { return }
            let gmcp = VariableKey(name: "gmcp")
            let char = VariableKey(name: "Char")
            fake.scripts.variables = [
                []: Variables(variables: [
                    Variable(key: gmcp, type: .table, members: 1),
                    Variable(key: VariableKey(name: "target"), type: .string, value: "rat"),
                ]),
                [gmcp]: Variables(variables: [Variable(key: char, type: .table, members: 1)]),
                [gmcp, char]: Variables(variables: [
                    Variable(key: VariableKey(name: "hp"), type: .number, value: "300")
                ]),
            ]
        }

        static func context() throws -> Context? {
            let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
            let engine = AppEngine(
                passwords: PasswordStore(items: MemorySecrets()), control: control,
                settings: AppSettings(store: MemorySettingsStore()))
            control.host = engine
            return try engine.connect("Fake").map { Context(engine: engine, game: $0) }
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
