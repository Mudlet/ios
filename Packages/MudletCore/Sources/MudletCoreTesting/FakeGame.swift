import MudletCore

/// What a fake game does to the frontend: one step of its script
public enum FakeOutput: Sendable, Hashable {
    case line(FakeText)
    case prompt(FakeText)
    /// The line still being written, as a prompt without a line end; empty clears it
    case tail(FakeText)
    case status(key: String, value: String)
    case hiddenInput(Bool)
    case notify(title: String, text: String)
    case announce(String, assertive: Bool)
    case attention(Int)
    /// The script windows, whole, as IFrontend.windows takes them
    case windows([ScriptWindowInfo], labels: [LabelInfo] = [], textBoxes: [TextBoxInfo] = [])
    /// A line added to a console window, which the fake keeps and sends as IFrontend.windowText
    case windowLine(window: String, FakeText)
    case buttonBars([ButtonBar])
    case clear
    /// The game closes the connection
    case disconnect
    /// Steps played that many milliseconds later, as a real game's answer comes a round trip after what asked for it
    case later(milliseconds: Int, [FakeOutput])
}

/// A link a fake game's lines name, as MXP's `<send>` makes one: what IEngine.link says of it, and the command each
/// choice sends, a tap the first and each item of its menu the one at its place
public struct FakeLink: Sendable, Hashable {
    public var info: ConsoleLink
    public var sends: [String]

    public init(info: ConsoleLink = ConsoleLink(), sends: [String]) {
        self.info = info
        self.sends = sends
    }
}

/// A game the fake engine plays: what it sends on connect, its login, and its answer to each command
public struct FakeGame: Sendable {
    public var greeting: [FakeOutput]
    /// The answer to the first command after connecting, the name, which asks for the password with hiddenInput; nil
    /// for a game with no login
    public var askPassword: [FakeOutput]?
    /// The answer to the password, sent with sendHidden
    public var afterPassword: [FakeOutput]
    /// The answer to a line sent with sendHidden once logged in, which keeps the input hidden until it says otherwise, as
    /// Mudlet keeps it until the game's WONT ECHO; nil closes the hidden input as the line is sent
    public var hiddenAnswer: [FakeOutput]?
    /// By the command as sent, trimmed
    public var responses: [String: [FakeOutput]]
    /// The answer to any other command
    public var otherwise: [FakeOutput]
    /// The links its lines name, by id
    public var links: [Int: FakeLink]

    public init(greeting: [FakeOutput] = [], askPassword: [FakeOutput]? = nil, afterPassword: [FakeOutput] = [], hiddenAnswer: [FakeOutput]? = nil, responses: [String: [FakeOutput]] = [:], otherwise: [FakeOutput] = [], links: [Int: FakeLink] = [:]) {
        self.greeting = greeting
        self.askPassword = askPassword
        self.afterPassword = afterPassword
        self.hiddenAnswer = hiddenAnswer
        self.responses = responses
        self.otherwise = otherwise
        self.links = links
    }

    /// A line of Aardwolf's welcome art, 77 columns, which wraps on a phone
    static let artLine = FakeText(#"#################### _-""   -"" _                               ,' ##########"#)

    static let prompt = FakeOutput.prompt(FakeText("HP:", fg: 7).plus("100", fg: 10).plus(" MP:", fg: 7).plus("50", fg: 12).plus(" > "))

    /// A small world with colours, a prompt, a password, a chat window, a button bar, links, one with a menu, and a way
    /// out, for the app's previews and UI tests
    public static let demo = FakeGame(
        greeting: [
            .line(FakeText("Welcome to ", fg: 7).plus("Fake MUD", fg: 11, attributes: .bold).plus("!", fg: 7)),
            .line(""),
            .prompt("What is your name? "),
        ],
        askPassword: [
            .prompt("Password: "),
            .hiddenInput(true),
        ],
        afterPassword: [
            .line(FakeText("Welcome back.", fg: 10)),
            .windows([
                ScriptWindowInfo(
                    name: "chat", kind: "miniConsole", geometry: Rect(x: 0, y: 0, width: 400, height: 120),
                    visible: true, shown: true, fontSize: 10, console: ScriptWindowInfo.Console(columns: 50, rows: 6)
                ),
            ]),
            .windowLine(window: "chat", FakeText("[OOC] ", fg: 12).plus("Ann: hi all")),
            .buttonBars([
                ButtonBar(id: 1, name: "moves", place: "top", buttons: [
                    BarButton(id: 2, name: "look"),
                    BarButton(id: 3, name: "say hello"),
                ]),
            ]),
            prompt,
        ],
        // A game's WONT ECHO comes a round trip after the password, with its answer
        hiddenAnswer: [
            .later(milliseconds: 300, [.hiddenInput(false), .line("Password accepted."), prompt]),
        ],
        responses: [
            "look": [
                .line(FakeText("The Square", fg: 14, attributes: .bold)),
                .line(FakeText("A fountain splashes here. A ").plus("guard", fg: 9).plus(" watches you.")),
                .line(FakeText("Exits: ").plus("north", fg: 10, attributes: .underline, link: 1).plus(", ").plus("south", fg: 10, attributes: .underline, link: 2)),
                prompt,
            ],
            "say hello": [
                .line(FakeText("You say, \"hello\"", fg: 13)),
                .windowLine(window: "chat", FakeText("You say: ", fg: 13).plus("hello")),
                prompt,
            ],
            // As Aardwolf's answer to "y": a screen of its art, lines too long for a phone's width, in one batch, then a
            // question
            "burst": Array(repeating: FakeOutput.line(FakeGame.artLine), count: 55) + [
                .line(FakeText("Do you want to continue? (y/n)", fg: 11)),
                prompt,
            ],
            // A password asked for while playing, after a screen of that art and with its echo off a moment after the
            // prompt, as Aardwolf asks for a new character's
            "sudo": Array(repeating: FakeOutput.line(FakeGame.artLine), count: 55) + [
                .prompt("Password: "),
                .later(milliseconds: 300, [.hiddenInput(true)]),
            ],
            // Aardwolf's answer to "y" for a new character, as it came in one batch: 55 lines, the password asked for
            // last, its echo off a moment after
            "newchar": Array(repeating: FakeOutput.line(""), count: 48) + [
                .line("Welcome to Aardwolf, Mugamibu."),
                .line(" "),
                .line("We need to ask a few questions to help you create your character, then"),
                .line("you will be placed into the game and ready to explore."),
                .line("---------------------------------------------------------------------------"),
                .line(" "),
                .prompt("Please choose a password for Mugamibu or 'Q' to quit: "),
                .later(milliseconds: 300, [.hiddenInput(true)]),
            ],
            "quit": [
                .line(FakeText("Goodbye!", fg: 11)),
                .disconnect,
            ],
        ],
        otherwise: [
            .line(FakeText("Huh?", fg: 9)),
            prompt,
        ],
        links: [
            1: FakeLink(info: ConsoleLink(tooltip: "Go north"), sends: ["north"]),
            2: FakeLink(
                info: ConsoleLink(
                    tooltip: "Go south", menu: true, items: [ConsoleLink.Item(label: "Go south"), ConsoleLink.Item(label: "Look around")]
                ),
                sends: ["south", "look"]
            ),
        ]
    )
}
