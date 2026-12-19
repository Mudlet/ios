#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
import Foundation
import MudletCoreTesting
import Testing

/// A client of the fake game over a real socket, as an engine's would be
private struct Refused: Error {}

private final class Client {
    let socket: Int32
    private var received: [UInt8] = []

    init(port: UInt16) throws {
        #if canImport(Glibc)
            socket = Glibc.socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
            socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        #endif
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = port.bigEndian
        var timeout = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else {
            close(socket)
            throw Refused()
        }
    }

    deinit { close(socket) }

    func send(_ bytes: [UInt8]) {
        _ = bytes.withUnsafeBytes { write(socket, $0.baseAddress, $0.count) }
    }

    func send(_ line: String) { send(Array((line + "\r\n").utf8)) }

    /// Gives what came after the last read's end, through the first end that comes; what came after that waits for the
    /// next read, as one read from the socket can take several replies. nil if the game closed or went quiet first
    func read(until end: [UInt8]) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            if let at = received.firstEnd(of: end) {
                defer { received.removeFirst(at) }
                return Array(received[..<at])
            }
            let count = recv(socket, &buffer, buffer.count, 0)
            if count <= 0 { return nil }
            received += buffer[0..<count]
        }
    }

    func read(until end: String) -> String? {
        read(until: Array(end.utf8)).map { String(decoding: $0, as: UTF8.self) }
    }
}

extension Array where Element == UInt8 {
    /// The index just past the first place end is, or nil
    fileprivate func firstEnd(of end: [UInt8]) -> Int? {
        guard end.count <= count else { return nil }
        return (0...(count - end.count)).first { Array(self[$0..<($0 + end.count)]) == end }.map { $0 + end.count }
    }

    fileprivate func contains(_ part: [UInt8]) -> Bool {
        guard part.count <= count else { return false }
        return (0...(count - part.count)).contains { Array(self[$0..<($0 + part.count)]) == part }
    }
}

/// Telnet's bytes, as RFC 854 and each option's own document number them
private enum Telnet {
    static let iac: UInt8 = 255
    static let doCommand: UInt8 = 253
    static let wontCommand: UInt8 = 252
    static let willCommand: UInt8 = 251
    static let sb: UInt8 = 250
    static let ga: UInt8 = 249
    static let se: UInt8 = 240
    static let echo: UInt8 = 1
    static let ttype: UInt8 = 24
    static let naws: UInt8 = 31
    static let msdp: UInt8 = 69
    static let gmcp: UInt8 = 201
}

/// fake_telnet.py's BANNER, byte for byte
private enum Banner {
    static let prompt: [UInt8] = Array("HP:100> ".utf8) + [Telnet.iac, Telnet.ga]

    static let standard: [UInt8] = {
        var bytes: [UInt8] = [Telnet.iac, Telnet.doCommand, Telnet.ttype, Telnet.iac, Telnet.willCommand, Telnet.echo]
        bytes += [Telnet.iac, Telnet.willCommand, Telnet.gmcp]
        bytes += [Telnet.iac, Telnet.sb, Telnet.ttype, 1, Telnet.iac, Telnet.se]
        bytes += Array("\u{1b}[1;31mRed bold\u{1b}[0m normal \u{1b}[32mgreen\u{1b}[0m\r\n".utf8)
        bytes += Array("Héllo wörld ✓\r\n".utf8)
        bytes += Array("Bob tells you 'hello there'\r\n".utf8)
        bytes += [UInt8(ascii: "a"), 0xFF, 0xFF, UInt8(ascii: "b"), 13, 10]
        bytes += Array("\u{1b}[38;5;12mbright blue 256\u{1b}[39m plain\u{1b}[2J\r\n".utf8)
        return bytes + prompt
    }()
}

/// On the Simulator, the tests of the shared server fail without the Mac's (`MUDLET_FAKE_GAME_PORT`) rather than skip,
/// so a CI run that lost it cannot pass without them
struct FakeGameServerTests {
    @Test func aConnectionGetsTheBannerAndItsPromptWithGoAhead() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        let banner = try #require(client.read(until: Banner.prompt))
        #expect(banner == Banner.standard)
        #expect(String(decoding: banner, as: UTF8.self).contains("Héllo wörld ✓"))
    }

    @Test func linesAreAnswered() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        _ = client.read(until: Banner.prompt)
        client.send("echo hello there")
        #expect(client.read(until: "\r\n") == "You said: hello there\r\n")
        client.send("look")
        #expect(client.read(until: "\r\n") == "Huh?\r\n")
        client.send("tell")
        #expect(client.read(until: "\r\n") == "Alice tells you 'ping'\r\n")
        client.send("flood 600")
        let flood = try #require(client.read(until: "FLOOD DONE\r\n"))
        #expect(flood.components(separatedBy: "\r\n").count == 602)
        #expect(flood.hasPrefix("\u{1b}[30mLine 0000000\u{1b}[0m of the flood"))
    }

    @Test func repliesThatComeTogetherAreReadOneAtATime() throws {
        // Two lines in one write, whose replies a single read can take together: the client finds the first one's end
        // inside what it read, not only at its end. The pause lets both replies arrive before the first read, which
        // is what makes this fail with a client that looks only at the end
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        _ = client.read(until: Banner.prompt)
        client.send(Array("echo one\r\necho two\r\n".utf8))
        Thread.sleep(forTimeInterval: 0.2)
        #expect(client.read(until: "\r\n") == "You said: one\r\n")
        #expect(client.read(until: "\r\n") == "You said: two\r\n")
    }

    @Test func aPasswordIsHiddenWithEchoAndNeverSentBack() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        _ = client.read(until: Banner.prompt)
        client.send("password")
        let prompt: [UInt8] = Array("Password: ".utf8) + [255, 251, 1]
        #expect(client.read(until: [Telnet.iac, Telnet.willCommand, Telnet.echo]) == prompt)
        client.send("hunter2")
        let answer = try #require(client.read(until: Array("Password accepted\r\n".utf8)))
        #expect(answer.starts(with: [Telnet.iac, Telnet.wontCommand, Telnet.echo]))
        client.send("hunter2")
        #expect(client.read(until: "\r\n") == "Huh?\r\n")
    }

    @Test func negotiationIsKeptAndNawsGivesTheSize() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        _ = client.read(until: Banner.prompt)
        client.send("naws")
        #expect(client.read(until: "NAWS asked\r\n") != nil)
        // A width of 255 columns is doubled on the wire, and the subnegotiation comes in two writes
        client.send([Telnet.iac, Telnet.willCommand, Telnet.naws, Telnet.iac, Telnet.sb, Telnet.naws, 0, 255])
        client.send([255, 0, 40, Telnet.iac, Telnet.se])
        client.send("size")
        #expect(client.read(until: "\r\n") == "SIZE: 255x40\r\n")
        client.send("negotiation")
        #expect(client.read(until: "\r\n") == "NEG: fffb1ffffa1f00ffff0028fff0\r\n")
    }

    @Test func gmcpAndIdentify() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        _ = client.read(until: Banner.prompt)
        client.send("gmcp Char.Vitals {\"hp\": 5}")
        var vitals: [UInt8] = [255, 250, 201]
        vitals += Array("Char.Vitals {\"hp\": 5}".utf8)
        vitals += [255, 240]
        vitals += Array("GMCP sent\r\n".utf8)
        #expect(client.read(until: Array("GMCP sent\r\n".utf8)) == vitals)
        client.send("identify")
        let identify = try #require(client.read(until: Array("Identify sent\r\n".utf8)))
        #expect(identify.contains([Telnet.iac, Telnet.doCommand, Telnet.ttype]))
        #expect(identify.contains([Telnet.iac, Telnet.willCommand, Telnet.msdp]))
    }

    @Test func truecolourRoomInfoAndMsdp() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        _ = client.read(until: Banner.prompt)
        client.send("truecolour")
        #expect(
            client.read(until: "\r\n")
                == "\u{1b}[38;2;255;128;0morange 24-bit\u{1b}[0m \u{1b}[48;2;0;64;128mon deep blue\u{1b}[0m\r\n")
        client.send("room")
        let room = try #require(client.read(until: Array("You are in the Town Square.\r\n".utf8)))
        let start: [UInt8] = [Telnet.iac, Telnet.sb, Telnet.gmcp] + Array("Room.Info ".utf8)
        #expect(room.starts(with: start))
        let end = try #require(room.indices.first { room[$0...].starts(with: [Telnet.iac, Telnet.se]) })
        let info = try #require(
            try JSONSerialization.jsonObject(with: Data(room[start.count..<end])) as? [String: Any])
        #expect(info["num"] as? Int == 1001)
        #expect(info["name"] as? String == "Town Square")
        #expect((info["exits"] as? [String: Int]) == ["n": 1002, "e": 1003])
        client.send("msdp")
        var msdp: [UInt8] = [Telnet.iac, Telnet.willCommand, Telnet.msdp, Telnet.iac, Telnet.sb, Telnet.msdp, 1]
        msdp += Array("HEALTH".utf8) + [2] + Array("100".utf8) + [Telnet.iac, Telnet.se] + Array("MSDP sent\r\n".utf8)
        #expect(client.read(until: Array("MSDP sent\r\n".utf8)) == msdp)
    }

    @Test(.enabled(if: FakeGameServer.canStartOne))
    func anotherBannerAndStopEndingTheConnection() throws {
        let server = try FakeGameServer(banner: .promptLate, bannerPause: 0.01)
        let client = try Client(port: server.port)
        #expect(client.read(until: Banner.prompt) == Banner.standard)
        client.send("quit")
        #expect(client.read(until: "Bye\r\n") != nil)
        #expect(client.read(until: "never") == nil)
        let again = try Client(port: server.port)
        _ = again.read(until: Banner.prompt)
        server.stop()
        #expect(again.read(until: "never") == nil)
    }

    @Test(.enabled(if: FakeGameServer.canStartOne))
    func theHostsServerIsSharedAndATestsOwnTakesItsMapsBase() throws {
        let host = try FakeGameServer(environment: [:])
        defer { host.stop() }
        let hostsEnvironment = [FakeGameServer.portVariable: String(host.port)]
        let shared = try FakeGameServer(environment: hostsEnvironment)
        #expect(shared.port == host.port)
        shared.stop()
        #expect(try Client(port: host.port).read(until: Banner.prompt) == Banner.standard)

        let own = try FakeGameServer(mapURLBase: "http://127.0.0.1:9", environment: hostsEnvironment)
        defer { own.stop() }
        #expect(own.port != host.port)
        let client = try Client(port: own.port)
        _ = client.read(until: Banner.prompt)
        client.send("map maps/town.xml")
        let map = try #require(client.read(until: "Map offered\r\n"))
        #expect(map.contains(#"{"url": "http://127.0.0.1:9/maps/town.xml"}"#))
    }
}
