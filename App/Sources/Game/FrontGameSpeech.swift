import UIKit

/// Says the front game's new text and scripts' speech while another screen than the game's is up, after what VoiceOver
/// is saying of that screen, as Android's polite live region does
@MainActor
final class FrontGameSpeech {
    /// How long one is taken to be still said, or waiting to be, where VoiceOver never tells that it ended: longer than
    /// a burst's longest lines take
    static let longest: TimeInterval = 60

    private var last: (text: String, since: TimeInterval)?
    private let post: (String) -> Void
    /// The clock; tests hold it still
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    init(post: @escaping (String) -> Void = { GameSession.post($0, assertive: false) }) {
        self.post = post
        // Never taken away: the engine that has it lives as long as the app
        NotificationCenter.default.addObserver(
            forName: UIAccessibility.announcementDidFinishNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let said = notification.userInfo?[UIAccessibility.announcementStringValueUserInfoKey]
            guard let text = said as? String ?? (said as? NSAttributedString)?.string else { return }
            MainActor.assumeIsolated { self?.ended(text) }
        }
    }

    /// Whether the last is still to be said to its end. A game's lines wait for it, to be said together: posted each as
    /// they come, those of a game that never pauses would be heard ever longer after they came
    var busy: Bool { last.map { now() - $0.since < Self.longest } ?? false }

    /// The game's lines
    func say(_ text: String) {
        last = (text, now())
        post(text)
    }

    /// A script's speech, which `busy` leaves out
    func sayBeside(_ text: String) { post(text) }

    /// VoiceOver ended an announcement, which may be another's
    func ended(_ text: String) {
        if last?.text == text { last = nil }
    }
}
