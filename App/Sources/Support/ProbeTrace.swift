import SwiftUI
import UIKit

/// Probe only: what happened when, for a test to read, with the main thread's stack while it is held up
@MainActor @Observable
final class ProbeTrace {
    static let shared = ProbeTrace()
    static let on = has("-probeTrace")
    /// 0 and 1 the app as it is, 2 without the pad's touch gesture, 3 without its material
    private(set) var mode = -1
    @ObservationIgnored private(set) var text = ""
    @ObservationIgnored weak var view: UIView?
    @ObservationIgnored private let start = ContinuousClock.now

    static func has(_ argument: String) -> Bool { CommandLine.arguments.contains(argument) }

    static func add(_ what: @autoclosure () -> String) {
        guard on else { return }
        shared.text += "\(Int((ContinuousClock.now - shared.start) / .milliseconds(1))) \(what()); "
        shared.view?.accessibilityLabel = shared.text
    }

    func next() {
        mode += 1
        text = ""
        Self.add("mode \(mode)")
        MainThreadWatch.arm(seconds: 9)
    }
}

private func takeStack(_: Int32) {
    MainThreadWatch.count = backtrace(MainThreadWatch.frames, 64)
}

/// Samples the main thread's stack each time it has not run its queue for a while
enum MainThreadWatch {
    nonisolated(unsafe) static let frames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 64)
    nonisolated(unsafe) static var count: Int32 = 0
    nonisolated(unsafe) static var answered = 0.0
    nonisolated(unsafe) static var until = 0.0

    @MainActor static func arm(seconds: Double) {
        _ = frames
        count = 0
        answered = CACurrentMediaTime()
        until = answered + seconds
        signal(SIGUSR1, takeStack)
        nonisolated(unsafe) let main = pthread_self()
        let thread = Thread {
            while CACurrentMediaTime() < until {
                DispatchQueue.main.async { answered = CACurrentMediaTime() }
                usleep(40_000)
                let held = CACurrentMediaTime() - answered
                guard held > 0.12 else { continue }
                count = 0
                pthread_kill(main, SIGUSR1)
                usleep(20_000)
                let stack = (2..<max(2, Int(count))).map { name(frames[$0]) }.joined(separator: " < ")
                let ms = Int(held * 1000)
                DispatchQueue.main.async { ProbeTrace.add("HELD \(ms) ms: \(stack)") }
                usleep(80_000)
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private static func name(_ address: UnsafeMutableRawPointer?) -> String {
        var info = Dl_info()
        guard let address, dladdr(address, &info) != 0 else { return "?" }
        let image = info.dli_fname.map { String(cString: $0).split(separator: "/").last.map(String.init) ?? "" } ?? ""
        let symbol = info.dli_sname.map { String(String(cString: $0).prefix(110)) } ?? "?"
        return "\(image.prefix(18))`\(symbol)"
    }
}

/// Its label is the trace, set past SwiftUI, so that a trace draws nothing again; a tap takes the next mode
struct ProbeTraceText: UIViewRepresentable {
    final class Trace: UIView {
        @objc func tapped() { ProbeTrace.shared.next() }
    }

    func makeUIView(context: Context) -> Trace {
        let view = Trace()
        ProbeTrace.shared.view = view
        view.isAccessibilityElement = true
        view.accessibilityLabel = "trace"
        view.accessibilityTraits = .button
        view.accessibilityIdentifier = "trace"
        view.addGestureRecognizer(UITapGestureRecognizer(target: view, action: #selector(Trace.tapped)))
        return view
    }

    func updateUIView(_ view: Trace, context: Context) {}
}
