#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
import Foundation
import Synchronization

/// The fake game a test connects a real engine to: `Engine/tests/fake_telnet.py`, which is Mudlet/android's
/// `native/tests/fake_telnet.py` copied unchanged, on 127.0.0.1. Its commands and its banners are in that file.
///
/// Where a test can start a program (Linux and macOS), a FakeGameServer is fake_telnet.py run by `python3` on a free
/// port of its own, until `stop()`. The iOS Simulator cannot start one, but shares the Mac's 127.0.0.1: there it is the
/// server the Mac started, whose port xcodebuild hands the test in `MUDLET_FAKE_GAME_PORT` (from
/// `TEST_RUNNER_MUDLET_FAKE_GAME_PORT`), as `App/Scripts/ci-test.sh` and CI do. That one has the standard banner and
/// fake_telnet.py's maps' base, and goes on after `stop()`, as other tests share it.
///
/// What the clients sent stays in the server's process: a test asks the game, with `negotiation` and `size`.
public final class FakeGameServer: @unchecked Sendable {
    /// The port it listens on, on 127.0.0.1
    public let port: UInt16

    #if os(macOS) || os(Linux)
        private let child: Child?
        private let stopping = Mutex(false)
    #endif

    /// What a connection gets first: the names of fake_telnet.py's banners
    public enum Banner: String, Sendable {
        /// DO TTYPE, WILL ECHO, WILL GMCP, a TTYPE SEND; ANSI, UTF-8 and 256-colour text, a tell and an escaped 255;
        /// and the prompt "HP:100> " with GA
        case standard = "BANNER"
        /// The standard banner in three parts, `BANNER_PAUSE_S` apart: its lines, its last line alone and its prompt
        /// alone, as a busy machine can deliver them
        case promptLate = "BANNER_PROMPT_LATE"
        /// "Welcome", then a prompt with neither a line feed nor GA after it
        case login = "LOGIN_BANNER"
    }

    public enum Failure: Error, CustomStringConvertible {
        /// No server the host started, and none can be started here
        case noServer(String)
        /// python3 or fake_telnet.py would not start, or gave no port
        case notStarted(String)

        public var description: String {
            switch self {
            case .noServer(let why), .notStarted(let why): why
            }
        }
    }

    /// The environment variable that names the port of a server the host started
    public static let portVariable = "MUDLET_FAKE_GAME_PORT"

    /// Whether this process can start a server of its own, as a test of another banner or maps' base needs
    public static var canStartOne: Bool {
        #if os(macOS) || os(Linux)
            true
        #else
            false
        #endif
    }

    /// The server the host started, where `MUDLET_FAKE_GAME_PORT` in `environment` names one and the test takes
    /// fake_telnet.py's defaults; otherwise one of this process's own. `mapURLBase` is where `map <path>` offers maps
    /// from, and `bannerPause` how far apart a banner's parts go.
    public init(
        banner: Banner = .standard, mapURLBase: String? = nil, bannerPause: TimeInterval? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws {
        let shared = banner == .standard && mapURLBase == nil && bannerPause == nil
        if shared, let value = environment[Self.portVariable], let port = UInt16(value) {
            self.port = port
            #if os(macOS) || os(Linux)
                child = nil
            #endif
            return
        }
        #if os(macOS) || os(Linux)
            (child, port) = try Self.start(banner: banner, mapURLBase: mapURLBase, bannerPause: bannerPause)
        #else
            throw Failure.noServer(
                "No fake game: set \(Self.portVariable) to the port of Engine/tests/fake_telnet.py run on the Mac"
                    + (shared ? "" : "; a test of another banner, pause or maps' base runs on the Mac or Linux alone"))
        #endif
    }

    deinit { stop() }

    /// Ends a server this process started; one the host started goes on, for the other tests
    public func stop() {
        #if os(macOS) || os(Linux)
            // Once: a second waitpid could wait for another server that has the first one's process id by then
            let first = stopping.withLock { stopped in
                defer { stopped = true }
                return !stopped
            }
            guard let child, first else { return }
            try? child.input.fileHandleForWriting.close()
            child.reap()
        #endif
    }

    #if os(macOS) || os(Linux)
        /// `Engine/tests/fake_telnet.py`, found from this file's place in the repository
        static let script = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Engine/tests/fake_telnet.py")

        /// fake_telnet.py's own serve(), on a free port, which it prints first: through serve() rather than as a
        /// program, as its command line takes a port alone, and a test chooses the banner and the maps' base. It ends
        /// as its input does, so a test process that dies takes its servers with it, rather than at a signal, which
        /// may not reach it: it starts with the signals the test runner blocks. It closes the test's other files that
        /// Foundation's Process gives it, among them other servers' inputs and clients' sockets, so those end when the
        /// test ends them
        private static let runner = """
            import os, signal, sys, threading
            os.closerange(3, os.sysconf("SC_OPEN_MAX"))
            signal.pthread_sigmask(signal.SIG_SETMASK, [])
            threading.Thread(target=lambda: (sys.stdin.read(), os._exit(0)), daemon=True).start()
            sys.path.insert(0, sys.argv[1])
            import fake_telnet
            if sys.argv[3]:
                fake_telnet.MAP_URL_BASE = sys.argv[3]
            if sys.argv[4]:
                fake_telnet.BANNER_PAUSE_S = float(sys.argv[4])
            fake_telnet.serve(0, lambda port: print(port, flush=True), banner=getattr(fake_telnet, sys.argv[2]))
            """

        private static func start(banner: Banner, mapURLBase: String?, bannerPause: TimeInterval?) throws
            -> (Child, UInt16)
        {
            guard FileManager.default.fileExists(atPath: script.path) else {
                throw Failure.notStarted("No \(script.path): the fake game runs from the repository's checkout")
            }
            let child = Child()
            let process = child.process
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [
                "python3", "-c", runner, script.deletingLastPathComponent().path, banner.rawValue, mapURLBase ?? "",
                bannerPause.map { String($0) } ?? "",
            ]
            let output = Pipe()
            process.standardOutput = output
            process.standardInput = child.input
            do {
                try process.run()
            } catch {
                throw Failure.notStarted("python3 did not start: \(error)")
            }
            let line = firstLine(of: output.fileHandleForReading, within: 10)
            guard let line, let port = UInt16(line) else {
                // SIGKILL, which the signals it may have blocked cannot stop, as it may not read its input yet; and only
                // while it runs, as the process id of one that ended may be another's by now
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                    child.reap()
                }
                throw Failure.notStarted("fake_telnet.py gave no port: \(line ?? "nothing in 10 s")")
            }
            return (child, port)
        }

        /// A server this process started: python3, and its input, which ends it as it closes
        final class Child: @unchecked Sendable {
            let process = Process()
            let input = Pipe()
            private let ended = DispatchSemaphore(value: 0)

            init() {
                #if !os(Linux)
                    process.terminationHandler = { [ended] _ in ended.signal() }
                #endif
            }

            /// Waits for it to end. On Linux by waitpid, as Foundation's waitUntilExit and terminationHandler wait there
            /// for a SIGCHLD the test runner blocks, so the child stays unreaped until then; on macOS Foundation reaps it
            /// itself, a waitpid of ours would race it, and waitUntilExit would run the run loop
            func reap() {
                #if os(Linux)
                    var status: Int32
                    repeat {
                        status = 0
                    } while waitpid(process.processIdentifier, &status, 0) == -1 && errno == EINTR
                #else
                    ended.wait()
                #endif
            }
        }

        /// The first line the handle gives, or nil if none comes in time
        private static func firstLine(of handle: FileHandle, within seconds: TimeInterval) -> String? {
            let got = DispatchSemaphore(value: 0)
            let line = Line()
            Thread.detachNewThread {
                var bytes = Data()
                while !bytes.contains(10) {
                    let more = handle.availableData
                    if more.isEmpty { break }
                    bytes += more
                }
                line.value = String(decoding: bytes, as: UTF8.self).components(separatedBy: "\n").first
                got.signal()
            }
            guard got.wait(timeout: .now() + seconds) == .success else { return nil }
            return line.value?.trimmingCharacters(in: .whitespaces)
        }

        private final class Line: @unchecked Sendable {
            var value: String?
        }
    #endif
}
