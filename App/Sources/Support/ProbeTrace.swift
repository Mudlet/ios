import SwiftUI
import UIKit

/// Probe only: what happened when, for a test to read
@MainActor @Observable
final class ProbeTrace {
    static let shared = ProbeTrace()
    static let on = has("-probeTrace")
    private(set) var text = ""
    @ObservationIgnored private let start = ContinuousClock.now

    static func has(_ argument: String) -> Bool { CommandLine.arguments.contains(argument) }

    static func add(_ what: @autoclosure () -> String) {
        guard on else { return }
        let ms = Int((ContinuousClock.now - shared.start) / .milliseconds(1))
        shared.text += "\(ms) \(what()); "
    }

    /// The view with the keyboard's focus in any of the app's windows
    static var responder: UIView? {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                if let found = first(in: window) { return found }
            }
        }
        return nil
    }

    private static func first(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for child in view.subviews {
            if let found = first(in: child) { return found }
        }
        return nil
    }

    static var responderName: String { responder.map { String(describing: type(of: $0)) } ?? "none" }

    /// The game screen's fields, the command line among them
    static func fields(in view: UIView? = nil) -> [UITextField] {
        if let view { return (view as? UITextField).map { [$0] } ?? view.subviews.flatMap { fields(in: $0) } }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .flatMap { fields(in: $0) }
    }
}

struct ProbeTraceText: View {
    var body: some View {
        if ProbeTrace.on {
            Text(verbatim: ProbeTrace.shared.text)
                .font(.system(size: 4))
                .frame(width: 20, height: 6)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityIdentifier("trace")
        }
    }
}
