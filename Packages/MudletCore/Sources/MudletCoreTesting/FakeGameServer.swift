#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
import Foundation

/// A scripted telnet game on 127.0.0.1, for tests that connect a real engine to a game: Swift's twin of
/// `Engine/tests/fake_telnet.py`, which is Mudlet/android's `native/tests/fake_telnet.py`, with its banner and its
/// commands, so that a test written against one reads the same against the other. It runs in the test's own process,
/// as the app's UI tests on the Simulator need (the Simulator shares the Mac's 127.0.0.1), and on Linux.
///
/// Each connection gets the banner, then a reply to each line it sends (`Command`). Any other line gets "Huh?", without
/// the line, so a password never comes back as text. What the clients sent is kept: `received`, `subnegotiations`,
/// `nawsSizes`. TLS is not here: `fake_telnet.py` speaks it for the engine's tests of a refused certificate.
public final class FakeGameServer: @unchecked Sendable {
    /// The port it listens on, on 127.0.0.1
    public let port: UInt16

    private let listener: Int32
    private let banner: [[UInt8]]
    private let lock = NSLock()
    private var _received: [String] = []
    private var _subnegotiations: [(option: UInt8, body: [UInt8])] = []
    private var _nawsSizes: [(columns: Int, rows: Int)] = []
    private var _accepted = 0
    private var sessions: [Int32] = []
    private var stopped = false

    /// Every line any client sent, in order
    public var received: [String] { lock.withLock { _received } }
    /// (option, body) of every IAC SB <option> <body> IAC SE any client sent, in order, its doubled 255 bytes undone
    public var subnegotiations: [(option: UInt8, body: [UInt8])] { lock.withLock { _subnegotiations } }
    /// The size of every NAWS any client sent, in order
    public var nawsSizes: [(columns: Int, rows: Int)] { lock.withLock { _nawsSizes } }
    /// How many connections it has taken
    public var accepted: Int { lock.withLock { _accepted } }

    /// Where `map <path>` offers maps from, as a test sets it
    public var mapURLBase: String {
        get { lock.withLock { _mapURLBase } }
        set { lock.withLock { _mapURLBase = newValue } }
    }
    private var _mapURLBase = "http://127.0.0.1:1"

    /// Starts listening on a free port of 127.0.0.1. banner goes out part by part, `bannerPause` apart, as
    /// `Banner.promptLate` needs.
    public init(banner: [[UInt8]] = [Banner.standard], bannerPause: TimeInterval = 0.1) throws {
        let listener = socket(AF_INET, Self.streamType, 0)
        guard listener >= 0 else { throw Failure.socket("socket", errno) }
        var yes: Int32 = 1
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(listener, 8) == 0 else {
            let error = errno
            close(listener)
            throw Failure.socket("bind", error)
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(listener, $0, &length) }
        }
        self.listener = listener
        self.port = UInt16(bigEndian: address.sin_port)
        self.banner = banner
        self.bannerPause = bannerPause
        let thread = Thread { [self] in acceptLoop() }
        thread.name = "FakeGameServer"
        thread.start()
    }

    private let bannerPause: TimeInterval

    deinit {
        stop()
    }

    /// Stops listening and closes every connection.
    public func stop() {
        let open: [Int32] = lock.withLock {
            if stopped { return [] }
            stopped = true
            return sessions + [listener]
        }
        for socket in open {
            shutdown(socket, Int32(SHUT_RDWR))
            close(socket)
        }
    }

    public enum Failure: Error {
        case socket(String, Int32)
    }

    private static var streamType: Int32 {
        #if canImport(Glibc)
            Int32(SOCK_STREAM.rawValue)
        #else
            SOCK_STREAM
        #endif
    }

    private func acceptLoop() {
        while true {
            let connection = accept(listener, nil, nil)
            if connection < 0 { return }
            let keep: Bool = lock.withLock {
                if stopped { return false }
                _accepted += 1
                sessions.append(connection)
                return true
            }
            guard keep else {
                close(connection)
                return
            }
            var yes: Int32 = 1
            setsockopt(connection, Int32(IPPROTO_TCP), TCP_NODELAY, &yes, socklen_t(MemoryLayout<Int32>.size))
            #if canImport(Darwin)
                // A client that goes kills the test with SIGPIPE on the next write, where Linux's MSG_NOSIGNAL is
                setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
            #endif
            let session = Session(server: self, socket: connection)
            let thread = Thread { session.run() }
            thread.name = "FakeGameServer session"
            thread.start()
        }
    }

    fileprivate func record(_ body: (FakeGameServer) -> Void) {
        lock.withLock { body(self) }
    }

    fileprivate func ended(_ socket: Int32) {
        let mine: Bool = lock.withLock {
            guard let index = sessions.firstIndex(of: socket) else { return false }
            sessions.remove(at: index)
            return !stopped
        }
        if mine { close(socket) }
    }

    private final class Session: @unchecked Sendable {
        let server: FakeGameServer
        let socket: Int32
        var negotiation: [UInt8] = []
        var passwordNext = false
        var size: (columns: Int, rows: Int)?

        init(server: FakeGameServer, socket: Int32) {
            self.server = server
            self.socket = socket
        }

        func run() {
            defer { server.ended(socket) }
            for (index, part) in server.banner.enumerated() {
                if index > 0 { Thread.sleep(forTimeInterval: server.bannerPause) }
                guard send(part) else { return }
            }
            var line: [UInt8] = []
            var subnegotiationStart: Int?
            var pending: [UInt8] = []
            var buffer = [UInt8](repeating: 0, count: 65536)
            while true {
                let count = recv(socket, &buffer, buffer.count, 0)
                if count <= 0 { return }
                pending += buffer[0..<count]
                var index = 0
                while index < pending.count {
                    let byte = pending[index]
                    if let start = subnegotiationStart {
                        negotiation.append(byte)
                        index += 1
                        if byte == Telnet.se && negotiation.count >= 2 && negotiation[negotiation.count - 2] == Telnet.iac {
                            subnegotiationStart = nil
                            subnegotiated(Array(negotiation[start...]))
                        }
                        continue
                    }
                    if byte == Telnet.iac {
                        // A command split across reads waits for the rest
                        guard index + 1 < pending.count else { break }
                        let command = pending[index + 1]
                        if command == Telnet.sb {
                            subnegotiationStart = negotiation.count
                            negotiation += pending[index...(index + 1)]
                            index += 2
                            continue
                        }
                        if [Telnet.doCommand, Telnet.dontCommand, Telnet.willCommand, Telnet.wontCommand].contains(command) {
                            guard index + 2 < pending.count else { break }
                            negotiation += pending[index...(index + 2)]
                            index += 3
                            continue
                        }
                    }
                    line.append(byte)
                    index += 1
                    if byte == UInt8(ascii: "\n") {
                        var text = line.dropLast()
                        if text.last == UInt8(ascii: "\r") { text = text.dropLast() }
                        line = []
                        guard handle(String(decoding: text, as: UTF8.self)) else { return }
                    }
                }
                pending.removeFirst(index)
            }
        }

        /// One IAC SB ... IAC SE the client sent, its doubled 255 bytes undone, and a NAWS one's size
        func subnegotiated(_ subnegotiation: [UInt8]) {
            var body: [UInt8] = []
            var index = 2
            let end = subnegotiation.count - 2
            while index < end {
                body.append(subnegotiation[index])
                index += subnegotiation[index] == Telnet.iac && index + 1 < end ? 2 : 1
            }
            guard let option = body.first else { return }
            var size: (columns: Int, rows: Int)?
            if option == Telnet.naws && body.count == 5 {
                size = (Int(body[1]) << 8 | Int(body[2]), Int(body[3]) << 8 | Int(body[4]))
                self.size = size
            }
            server.record {
                $0._subnegotiations.append((option, Array(body.dropFirst())))
                if let size { $0._nawsSizes.append(size) }
            }
        }

        /// Answers one line; false to close the connection
        func handle(_ line: String) -> Bool {
            server.record { $0._received.append(line) }
            if passwordNext {
                passwordNext = false
                return send([Telnet.iac, Telnet.wontCommand, Telnet.echo] + Array("Password accepted\r\n".utf8))
            }
            let (command, argument) = Command.parse(line)
            switch command {
            case .echo: return send("You said: \(argument)\r\n")
            case .flood:
                let count = Int(argument) ?? 0
                var chunk = ""
                for index in 0..<count {
                    chunk += Banner.floodLine(index)
                    if (index + 1) % 512 == 0 {
                        guard send(chunk) else { return false }
                        chunk = ""
                    }
                }
                return send(chunk + "FLOOD DONE\r\n")
            case .pace:
                let numbers = argument.split(separator: " ").compactMap { Int($0) }
                guard numbers.count == 2, numbers[1] > 0 else { return send("Huh?\r\n") }
                let (count, rate) = (numbers[0], numbers[1])
                let perTick = max(1, rate / 200)
                let start = Date()
                var index = 0
                while index < count {
                    let batch = (index..<min(count, index + perTick)).map(Banner.floodLine).joined()
                    guard send(batch) else { return false }
                    index += perTick
                    let delay = Double(index) / Double(rate) - Date().timeIntervalSince(start)
                    if delay > 0 { Thread.sleep(forTimeInterval: delay) }
                }
                return send("FLOOD DONE\r\n")
            case .promptWithoutGoAhead: return send("Silent prompt> ")
            case .goAheadPartial:
                guard send(Array("Ready> ".utf8) + [Telnet.iac, Telnet.ga]) else { return false }
                Thread.sleep(forTimeInterval: 0.05)
                guard send("Press return: ") else { return false }
                Thread.sleep(forTimeInterval: 1.5)
                return send("\r\nlast line\r\n")
            case .negotiation:
                return send("NEG: \(negotiation.map { String(format: "%02x", $0) }.joined())\r\n")
            case .tell: return send("Alice tells you 'ping'\r\n")
            case .tls: return send("TLS: none\r\n")
            case .password:
                passwordNext = true
                return send(Array("Password: ".utf8) + [Telnet.iac, Telnet.willCommand, Telnet.echo])
            case .naws: return send([Telnet.iac, Telnet.doCommand, Telnet.naws] + Array("NAWS asked\r\n".utf8))
            case .size: return send(size.map { "SIZE: \($0.columns)x\($0.rows)\r\n" } ?? "SIZE: none\r\n")
            case .mxp:
                return send(
                    joined(
                        [Telnet.iac, Telnet.willCommand, Telnet.mxp],
                        "\u{1b}[1zFood: <SEND href=\"look stew|eat stew\" hint=\"the stew|Look|Eat\">stew</SEND>\r\n"))
            case .map:
                let encoder = JSONEncoder()
                encoder.outputFormatting = .withoutEscapingSlashes
                let json = (try? encoder.encode(["url": "\(server.mapURLBase)/\(argument)"])) ?? Data("{}".utf8)
                let offer = String(decoding: json, as: UTF8.self)
                return send(Telnet.gmcp("Client.Map \(offer)") + Array("Map offered\r\n".utf8))
            case .gmcp: return send(Telnet.gmcp(argument) + Array("GMCP sent\r\n".utf8))
            case .mssp:
                let variables: [[UInt8]] = [[1], Array("TLS".utf8), [2], Array(argument.utf8)]
                return send(
                    joined([Telnet.iac, Telnet.willCommand, Telnet.mssp], Telnet.subnegotiation(Telnet.mssp, variables), "MSSP sent\r\n"))
            case .identify:
                let newEnviron: [[UInt8]] = [[1, 3], Array("CLIENT_NAME".utf8)]
                let offers: [UInt8] = [
                    Telnet.iac, Telnet.willCommand, Telnet.msdp, Telnet.iac, Telnet.willCommand, Telnet.gmcpOption,
                    Telnet.iac, Telnet.willCommand, Telnet.atcp, Telnet.iac, Telnet.willCommand, Telnet.mxp,
                ]
                return send(
                    joined(
                        [Telnet.iac, Telnet.doCommand, Telnet.ttype], Telnet.subnegotiation(Telnet.ttype, [[1]]),
                        [Telnet.iac, Telnet.doCommand, Telnet.newEnviron], Telnet.subnegotiation(Telnet.newEnviron, newEnviron),
                        offers, "\u{1b}[1z<VERSION>\r\nIdentify sent\r\n"))
            case .truecolour: return send(Banner.truecolour + "\r\n")
            case .room:
                return send(Telnet.gmcp("Room.Info \(Banner.roomInfo)") + Array("You are in the Town Square.\r\n".utf8))
            case .msdp:
                let variables: [[UInt8]] = [[1], Array("HEALTH".utf8), [2], Array("100".utf8)]
                return send(
                    joined([Telnet.iac, Telnet.willCommand, Telnet.msdp], Telnet.subnegotiation(Telnet.msdp, variables), "MSDP sent\r\n"))
            case .quit:
                _ = send("Bye\r\n")
                return false
            case nil: return send("Huh?\r\n")
            }
        }

        func send(_ text: String) -> Bool { send(Array(text.utf8)) }

        /// Telnet bytes and text, one after another
        func joined(_ parts: Any...) -> [UInt8] {
            parts.flatMap { part -> [UInt8] in
                if let text = part as? String { return Array(text.utf8) }
                return part as? [UInt8] ?? []
            }
        }

        func send(_ bytes: [UInt8]) -> Bool {
            var sent = 0
            while sent < bytes.count {
                let count = bytes[sent...].withUnsafeBytes { Glue.send(socket, $0.baseAddress, $0.count) }
                if count <= 0 { return false }
                sent += count
            }
            return true
        }
    }

    /// The lines a client may send, and what each gets back: `fake_telnet.py`'s, and `truecolour`, `room` and `msdp`
    public enum Command: String, CaseIterable, Sendable {
        /// `echo <text>`: "You said: <text>"
        case echo
        /// `flood <n>`: n coloured lines, then "FLOOD DONE"
        case flood
        /// `pace <n> <lines per second>`: the flood's lines in 5 ms ticks, then "FLOOD DONE"
        case pace
        /// "Silent prompt> " with no GA
        case promptWithoutGoAhead = "prompt-nogo"
        /// A GA prompt, then "Press return: " with no line feed, which "\r\nlast line\r\n" ends 1.5 s later
        case goAheadPartial = "ga-partial"
        /// "NEG: <hex>" of every telnet byte the client sent so far
        case negotiation
        /// Another "tells you" line
        case tell
        /// "TLS: none": this server has no TLS
        case tls
        /// "Password: " and IAC WILL ECHO, as a game hides a password; the next line, whatever it is, gets IAC WONT
        /// ECHO and "Password accepted"
        case password
        /// IAC DO NAWS, then "NAWS asked"
        case naws
        /// "SIZE: <columns>x<rows>" of the client's last NAWS, or "SIZE: none"
        case size
        /// IAC WILL MXP, then "Food: stew" in MXP's secure line mode, "stew" a <SEND> link
        case mxp
        /// `map <path>`: GMCP Client.Map offering `mapURLBase` + "/" + <path> as the game's map, then "Map offered"
        case map
        /// `gmcp <package> <json>`: GMCP <package> with <json>, then "GMCP sent"
        case gmcp
        /// `mssp <port>`: IAC WILL MSSP and the MSSP variable TLS with <port>, then "MSSP sent"
        case mssp
        /// Each way a game asks what the client is called: TTYPE, NEW-ENVIRON, MSDP, GMCP, ATCP and MXP; then
        /// "Identify sent"
        case identify
        /// A line in 24-bit colour (`Banner.truecolour`)
        case truecolour
        /// GMCP Room.Info for the Town Square (`Banner.roomInfo`), then "You are in the Town Square."
        case room
        /// IAC WILL MSDP and the MSDP variable HEALTH with 100, then "MSDP sent"
        case msdp
        /// "Bye", and the connection closes
        case quit

        /// The commands a word and a space begin, the rest of the line their argument; the others are the whole line
        static let takingArgument: Set<Command> = [.echo, .flood, .pace, .map, .gmcp, .mssp]

        static func parse(_ line: String) -> (Command?, String) {
            guard let space = line.firstIndex(of: " ") else {
                let command = Command(rawValue: line)
                return (command.flatMap { takingArgument.contains($0) ? nil : $0 }, "")
            }
            let command = Command(rawValue: String(line[..<space]))
            let argument = String(line[line.index(after: space)...])
            return (command.flatMap { takingArgument.contains($0) ? $0 : nil }, argument)
        }
    }

    /// What a connection gets first
    public enum Banner {
        /// `fake_telnet.py`'s BANNER: DO TTYPE, WILL ECHO, WILL GMCP, a TTYPE SEND; red bold and green ANSI text,
        /// UTF-8, a tell, an escaped 255, 256-colour text and a clear-screen; and a GA prompt, "HP:100> "
        public static let standard: [UInt8] = {
            var bytes: [UInt8] = [Telnet.iac, Telnet.doCommand, Telnet.ttype, Telnet.iac, Telnet.willCommand, Telnet.echo]
            bytes += [Telnet.iac, Telnet.willCommand, Telnet.gmcpOption]
            bytes += [Telnet.iac, Telnet.sb, Telnet.ttype, 1, Telnet.iac, Telnet.se]
            bytes += Array("\u{1b}[1;31mRed bold\u{1b}[0m normal \u{1b}[32mgreen\u{1b}[0m\r\n".utf8)
            bytes += Array("Héllo wörld ✓\r\n".utf8)
            bytes += Array("Bob tells you 'hello there'\r\n".utf8)
            bytes += [UInt8(ascii: "a"), 0xFF, 0xFF, UInt8(ascii: "b"), 13, 10]
            bytes += Array("\u{1b}[38;5;12mbright blue 256\u{1b}[39m plain\u{1b}[2J\r\n".utf8)
            return bytes + prompt
        }()

        /// "HP:100> " and GA
        public static let prompt: [UInt8] = Array("HP:100> ".utf8) + [Telnet.iac, Telnet.ga]

        /// `fake_telnet.py`'s BANNER_PROMPT_LATE: the standard banner in three parts, its lines, its last line alone
        /// and its prompt alone, as a busy machine can deliver them
        public static var promptLate: [[UInt8]] {
            let body = Array(standard.dropLast(prompt.count))
            let lastLine = lastLineStart(body)
            return [Array(body[..<lastLine]), Array(body[lastLine...]), prompt]
        }

        /// `fake_telnet.py`'s LOGIN_BANNER: a prompt with neither a line feed nor GA after it
        public static let login: [UInt8] = Array("Welcome\r\nLogin: ".utf8)

        /// A line in 24-bit colour, foreground and background
        public static let truecolour =
            "\u{1b}[38;2;255;128;0morange 24-bit\u{1b}[0m \u{1b}[48;2;0;64;128mon deep blue\u{1b}[0m"

        /// GMCP Room.Info's JSON for the Town Square, as IRE's games send it
        public static let roomInfo =
            #"{"num": 1001, "name": "Town Square", "area": "Town", "environment": "Urban", "#
            + #""coords": "1,0,0,0", "exits": {"n": 1002, "e": 1003}}"#

        static func floodLine(_ index: Int) -> String {
            "\u{1b}[3\(index % 8)mLine \(String(format: "%07d", index))\u{1b}[0m of the flood, some filler text to look like a room\r\n"
        }

        private static func lastLineStart(_ body: [UInt8]) -> Int {
            var index = body.count - 2
            while index > 1 {
                if body[index - 2] == 13 && body[index - 1] == 10 { return index }
                index -= 1
            }
            return 0
        }
    }

    /// Telnet's bytes, as RFC 854 and each option's own document number them
    public enum Telnet {
        public static let iac: UInt8 = 255
        public static let dontCommand: UInt8 = 254
        public static let doCommand: UInt8 = 253
        public static let wontCommand: UInt8 = 252
        public static let willCommand: UInt8 = 251
        public static let sb: UInt8 = 250
        public static let ga: UInt8 = 249
        public static let se: UInt8 = 240
        public static let echo: UInt8 = 1
        public static let ttype: UInt8 = 24
        public static let naws: UInt8 = 31
        public static let newEnviron: UInt8 = 39
        public static let msdp: UInt8 = 69
        public static let mssp: UInt8 = 70
        public static let mxp: UInt8 = 91
        public static let atcp: UInt8 = 200
        public static let gmcpOption: UInt8 = 201

        /// IAC SB GMCP <message> IAC SE
        static func gmcp(_ message: String) -> [UInt8] {
            subnegotiation(gmcpOption, [Array(message.utf8)])
        }

        /// IAC SB <option> <parts> IAC SE
        static func subnegotiation(_ option: UInt8, _ parts: [[UInt8]]) -> [UInt8] {
            var bytes: [UInt8] = [iac, sb, option]
            for part in parts { bytes += part }
            bytes += [iac, se]
            return bytes
        }
    }
}

/// The C library's send, which `Session.send` would otherwise shadow
private enum Glue {
    static func send(_ socket: Int32, _ bytes: UnsafeRawPointer?, _ count: Int) -> Int {
        #if canImport(Glibc)
            Glibc.send(socket, bytes, count, Int32(MSG_NOSIGNAL))
        #else
            Darwin.send(socket, bytes, count, 0)
        #endif
    }
}
