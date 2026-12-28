#if DEBUG
    import MudletCore
    import MudletCoreTesting
    import SwiftUI
    import UIKit

    /// Probe, never to merge: what a console costs while it is hidden, played by the app itself
    @MainActor
    final class HiddenProbe {
        static let shared = HiddenProbe()

        private var started = false
        private var next = 0

        func run(_ context: UITestScreens.Context) async {
            guard !started else { return }
            started = true
            let game = context.game
            game.engine.send("Ann")
            game.engine.sendHidden("secret")
            let mode = UserDefaults.standard.string(forKey: "fightMode") ?? "follow"
            let kept = UserDefaults.standard.integer(forKey: "fightKept")
            let away = mode.hasPrefix("away")
            let rate = mode == "away2" ? 2.0 : 30.0
            try? await Task.sleep(for: .seconds(2))
            for _ in 0..<kept { line(game) }
            try? await Task.sleep(for: .seconds(3))
            let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
            let scroll = window.flatMap { Self.scrolls(in: $0).max { $0.contentSize.height < $1.contentSize.height } }
            if mode.contains("back") { scroll?.contentOffset.y = (scroll?.contentSize.height ?? 0) / 2 }
            if mode.hasPrefix("map") { context.kept.map.placement.inFront = true }
            try? await Task.sleep(for: .seconds(1))
            let task = UIApplication.shared.beginBackgroundTask()
            Self.say("ready \(mode) \(kept)")
            if away {
                while UIApplication.shared.applicationState != .background {
                    try? await Task.sleep(for: .milliseconds(20))
                }
                try? await Task.sleep(for: .seconds(1))
            }
            let offset = scroll?.contentOffset.y ?? -1
            let (main, all) = (Self.cpu(CLOCK_THREAD_CPUTIME_ID), Self.cpu(CLOCK_PROCESS_CPUTIME_ID))
            let began = CACurrentMediaTime()
            var (fed, last, longest) = (0, began, 0.0)
            while CACurrentMediaTime() - began < 12 {
                while Double(fed) < (CACurrentMediaTime() - began) * rate {
                    line(game)
                    game.status("lag", value: "\(fed)")
                    fed += 1
                }
                try? await Task.sleep(for: .milliseconds(10))
                let now = CACurrentMediaTime()
                longest = max(longest, now - last)
                last = now
            }
            let took = CACurrentMediaTime() - began
            let share = { (used: Double) in Int((used / took * 100).rounded()) }
            Self.say(
                """
                end \(mode) \(kept) in \(Int(took)) s fed \(fed) longest \(Int(longest * 1000)) ms \
                main \(share(Self.cpu(CLOCK_THREAD_CPUTIME_ID) - main))% \
                all \(share(Self.cpu(CLOCK_PROCESS_CPUTIME_ID) - all))% offset \(Int(offset)) \
                to \(Int(scroll?.contentOffset.y ?? -1))
                """)
            if mode.hasPrefix("map") { context.kept.map.placement.inFront = false }
            while away, UIApplication.shared.applicationState != .active {
                try? await Task.sleep(for: .milliseconds(20))
            }
            let shown = CACurrentMediaTime()
            var steps: [String] = []
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(50))
                steps.append("\(Int((CACurrentMediaTime() - shown) * 1000)) ms \(Self.below(scroll))")
            }
            try? await Task.sleep(for: .seconds(1))
            steps.append("then \(Self.below(scroll))")
            Self.say(
                "back \(mode) \(kept) below \(steps.joined(separator: ", ")) following \(context.kept.place.following)")
            UIApplication.shared.endBackgroundTask(task)
        }

        private static func below(_ scroll: UIScrollView?) -> Int {
            scroll.map { Int($0.contentSize.height + $0.adjustedContentInset.bottom - $0.bounds.maxY) } ?? -1
        }

        private func line(_ game: GameSession) {
            let text = "You hit the city guard with your steel longsword for \(next % 97) damage. [\(next)]"
                + String(repeating: " Blood runs down the guard's armour.", count: next % 3)
            game.line(
                text,
                runs: [
                    ColorRun(start: 0, length: 8, fg: 2), ColorRun(start: 8, length: 14, fg: 11),
                    ColorRun(start: 22, length: text.utf16.count - 22, fg: 7),
                ], isPrompt: false, time: 1_700_000_000_000 + Int64(next), lineId: Int64(next))
            next += 1
        }

        private static func scrolls(in view: UIView) -> [UIScrollView] {
            ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap { scrolls(in: $0) }
        }

        private static func cpu(_ clock: clockid_t) -> Double { Double(clock_gettime_nsec_np(clock)) / 1e9 }

        private static func say(_ text: String) {
            guard let handle = try? FileHandle(forWritingTo: URL(filePath: "/tmp/fight/hidden.log")) else { return }
            handle.seekToEndOfFile()
            handle.write(Data("\(text)\n".utf8))
            try? handle.close()
        }
    }
#endif
