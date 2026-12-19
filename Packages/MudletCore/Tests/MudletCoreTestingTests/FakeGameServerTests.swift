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

    /// Reads until what it has read ends with end, and gives all of it since the last read; nil if the game closed or
    /// went quiet first
    func read(until end: [UInt8]) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        while !received.ends(with: end) {
            let count = recv(socket, &buffer, buffer.count, 0)
            if count <= 0 { return nil }
            received += buffer[0..<count]
        }
        defer { received = [] }
        return received
    }

    func read(until end: String) -> String? {
        read(until: Array(end.utf8)).map { String(decoding: $0, as: UTF8.self) }
    }
}

extension Array where Element == UInt8 {
    fileprivate func ends(with end: [UInt8]) -> Bool { count >= end.count && Array(suffix(end.count)) == end }

    fileprivate func contains(_ part: [UInt8]) -> Bool {
        guard part.count <= count else { return false }
        return (0...(count - part.count)).contains { Array(self[$0..<($0 + part.count)]) == part }
    }
}

private typealias Telnet = FakeGameServer.Telnet

struct FakeGameServerTests {
    @Test func aConnectionGetsTheBannerAndItsPromptWithGoAhead() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        let banner = try #require(client.read(until: FakeGameServer.Banner.prompt))
        #expect(banner == FakeGameServer.Banner.standard)
        #expect(banner.contains([Telnet.iac, Telnet.willCommand, Telnet.gmcpOption]))
        #expect(String(decoding: banner, as: UTF8.self).contains("Héllo wörld ✓"))
        #expect(server.accepted == 1)
    }

    @Test func linesAreAnsweredAndKept() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        _ = client.read(until: FakeGameServer.Banner.prompt)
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
        #expect(server.received == ["echo hello there", "look", "tell", "flood 600"])
    }

    @Test func aPasswordIsHiddenWithEchoAndNeverSentBack() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        _ = client.read(until: FakeGameServer.Banner.prompt)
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
        _ = client.read(until: FakeGameServer.Banner.prompt)
        client.send("naws")
        #expect(client.read(until: "NAWS asked\r\n") != nil)
        // A width of 255 columns is doubled on the wire, and the subnegotiation comes in two writes
        client.send([Telnet.iac, Telnet.willCommand, Telnet.naws, Telnet.iac, Telnet.sb, Telnet.naws, 0, 255])
        client.send([255, 0, 40, Telnet.iac, Telnet.se])
        client.send("size")
        #expect(client.read(until: "\r\n") == "SIZE: 255x40\r\n")
        client.send("negotiation")
        #expect(client.read(until: "\r\n") == "NEG: fffb1ffffa1f00ffff0028fff0\r\n")
        #expect(server.nawsSizes.map(\.columns) == [255])
        #expect(server.subnegotiations.map(\.option) == [Telnet.naws])
    }

    @Test func gmcpRoomInfoTruecolourAndIdentify() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        let client = try Client(port: server.port)
        _ = client.read(until: FakeGameServer.Banner.prompt)
        client.send("room")
        let room = try #require(client.read(until: Array("Town Square.\r\n".utf8)))
        let roomStart: [UInt8] = [Telnet.iac, Telnet.sb, Telnet.gmcpOption] + Array("Room.Info {".utf8)
        #expect(room.starts(with: roomStart))
        client.send("truecolour")
        #expect(client.read(until: "\r\n") == FakeGameServer.Banner.truecolour + "\r\n")
        client.send("gmcp Char.Vitals {\"hp\": 5}")
        var vitals: [UInt8] = [255, 250, 201]
        vitals += Array("Char.Vitals {\"hp\": 5}".utf8)
        vitals += [255, 240]
        vitals += Array("GMCP sent\r\n".utf8)
        #expect(client.read(until: Array("GMCP sent\r\n".utf8)) == vitals)
        server.mapURLBase = "http://127.0.0.1:9"
        client.send("map maps/town.xml")
        let map = try #require(client.read(until: "Map offered\r\n"))
        #expect(map.contains(#"{"url":"http://127.0.0.1:9/maps/town.xml"}"#))
        client.send("identify")
        let identify = try #require(client.read(until: Array("Identify sent\r\n".utf8)))
        #expect(identify.contains([Telnet.iac, Telnet.doCommand, Telnet.ttype]))
        #expect(identify.contains([Telnet.iac, Telnet.willCommand, Telnet.msdp]))
    }

    @Test func quitClosesAndAStoppedServerTakesNoMore() throws {
        let server = try FakeGameServer(banner: FakeGameServer.Banner.promptLate, bannerPause: 0.01)
        let client = try Client(port: server.port)
        #expect(client.read(until: FakeGameServer.Banner.prompt) == FakeGameServer.Banner.standard)
        client.send("quit")
        #expect(client.read(until: "Bye\r\n") != nil)
        #expect(client.read(until: "never") == nil)
        server.stop()
        // Another test's server may have the port by now, so what counts is that this one took no more
        _ = try? Client(port: server.port)
        #expect(server.accepted == 1)
    }

    @Test func eachCommandHasItsWord() {
        // fake_telnet.py's words, which a test written against either sends
        #expect(FakeGameServer.Command.promptWithoutGoAhead.rawValue == "prompt-nogo")
        #expect(FakeGameServer.Command.goAheadPartial.rawValue == "ga-partial")
        #expect(FakeGameServer.Command.allCases.count == 20)
    }
}
