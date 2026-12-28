#if DEBUG
    import MudletCore
    import MudletCoreTesting
    import SwiftUI
    import UIKit

    /// A fight played by the app itself: how long each frame took to come, with no test attached
    @MainActor
    final class FightProbe: NSObject {
        static let shared = FightProbe()

        private var started = false
        private var game: GameSession?
        private var next = 0
        private var last = 0.0
        private var began = 0.0
        private var ends = 0.0
        private var gaps: [Double] = []
        private var mode = ""
        private var speed = 0.0
        private var fed = 0
        private var scroll: UIScrollView?
        private var done: CheckedContinuation<Void, Never>?
        private var frames = 0

        func run(_ context: UITestScreens.Context) async {
            guard !started else { return }
            started = true
            game = context.game
            context.game.engine.send("Ann")
            context.game.engine.sendHidden("secret")
            let defaults = UserDefaults.standard
            let way = defaults.string(forKey: "fightWay") ?? "fix"
            mode = defaults.string(forKey: "fightMode") ?? "follow"
            let kept = defaults.integer(forKey: "fightKept")
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            try? await Task.sleep(for: .seconds(2))
            let before = ContinuousClock.now
            for _ in 0..<kept { line() }
            let from = frames
            while frames < from + 3 { try? await Task.sleep(for: .milliseconds(5)) }
            let first = ContinuousClock.now - before
            try? await Task.sleep(for: .seconds(2))
            let views = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            scroll = views.first.flatMap { Self.scrolls(in: $0).max { $0.contentSize.height < $1.contentSize.height } }
            let mb = Self.footprint()
            var length = 10.0
            switch mode {
            case "back":
                await up()
                if let scroll { scroll.contentOffset.y = scroll.contentSize.height / 2 }
                try? await Task.sleep(for: .seconds(1))
            case "scroll":
                await up()
                speed = 2_500
            case "through":
                await up()
                speed = (scroll?.contentSize.height ?? 0) / 20
                length = 21
            default: break
            }
            let offset = scroll?.contentOffset.y ?? -1
            if mode == "leave" {
                await leave(way, kept, context)
                link.invalidate()
                return
            }
            Self.say("begin \(way) \(mode) \(kept) height \(scroll?.contentSize.height ?? -1) offset \(offset)")
            let cpu = Self.cpu()
            last = 0
            gaps = []
            fed = 0
            began = CACurrentMediaTime()
            ends = began + length
            await withCheckedContinuation { done = $0 }
            let took = CACurrentMediaTime() - began
            let used = Self.cpu() - cpu
            let sorted = gaps.sorted()
            let ms = { (gap: Double) in Int((gap * 1000).rounded()) }
            Self.say(
                """
                end \(way) \(mode) \(kept) first \(first) frames \(gaps.count) in \(took) s fed \(fed) longest \
                \(ms(sorted.last ?? 0)) ms p95 \(ms(sorted.isEmpty ? 0 : sorted[sorted.count * 95 / 100])) median \
                \(ms(sorted.isEmpty ? 0 : sorted[sorted.count / 2])) over100 \(gaps.count { $0 > 0.1 }) over50 \
                \(gaps.count { $0 > 0.05 }) cpu \(used / took) MB \(mb) to \(Self.footprint()) offset \
                \(offset) to \(scroll?.contentOffset.y ?? -1) kept \(context.game.lines.count) \
                following \(context.kept.place.following)
                """)
            link.invalidate()
        }

        /// Follows for 3 s, scrolls back without moving, moves up a little, and jumps to the newest
        private func leave(_ way: String, _ kept: Int, _ context: UITestScreens.Context) async {
            Self.say("begin \(way) leave \(kept)")
            last = 0
            fed = 0
            began = CACurrentMediaTime()
            ends = began + 1_000
            var told = ""
            func stage(_ name: String, _ seconds: Double) async {
                gaps = []
                try? await Task.sleep(for: .seconds(seconds))
                let longest = Int((gaps.max() ?? 0) * 1000)
                told += " | \(name) longest \(longest) frames \(gaps.count) top \(ConsoleView.probeTop ?? -1) offset "
                let below = scroll.map { $0.contentSize.height + $0.adjustedContentInset.bottom - $0.bounds.maxY } ?? -1
                told += "\(Int(scroll?.contentOffset.y ?? -1)) below \(Int(below)) newest \(next - 1) following "
                told += "\(context.kept.place.following) lines \(context.game.lines.count)"
            }
            stepping = true
            let post = { NotificationCenter.default.post(name: Notification.Name($0), object: nil) }
            await stage("follow", 3)
            scroll?.setContentOffset(CGPoint(x: 0, y: (scroll?.contentOffset.y ?? 0) - 300), animated: true)
            await stage("leave", 0.7)
            await stage("then", 1)
            speed = 1_000
            await stage("up", 1.5)
            speed = 0
            await stage("rest", 1)
            post("probeNewest")
            await stage("newest", 1.5)
            post("probeWheel")
            await stage("wheel", 0.3)
            await stage("then", 1)
            post("probeNewest")
            await stage("newest", 1)
            scroll?.setContentOffset(CGPoint(x: 0, y: -(scroll?.adjustedContentInset.top ?? 0)), animated: true)
            await stage("top", 0.7)
            await stage("then", 1)
            stepping = false
            Self.say("end \(way) leave \(kept)\(told) newest line \(context.game.lines.last?.id ?? -1)")
        }

        private var stepping = false

        /// Leaves the end as a keyboard's or VoiceOver's scroll does
        private func up() async {
            scroll?.setContentOffset(CGPoint(x: 0, y: (scroll?.contentOffset.y ?? 0) - 300), animated: true)
            try? await Task.sleep(for: .seconds(1))
        }

        @objc private func tick(_ link: CADisplayLink) {
            frames += 1
            let now = CACurrentMediaTime()
            guard done != nil || stepping else { return }
            if last > 0 { gaps.append(now - last) }
            if now >= ends {
                let done = self.done
                self.done = nil
                done?.resume()
                return
            }
            if mode == "tasks" {
                while Double(fed) < (now - began) * 30 {
                    let turn = fed
                    // Each by itself, some between two frames and some in a turn of their own
                    Task {
                        try? await Task.sleep(for: .milliseconds(turn % 7 * 5))
                        line()
                        game?.status("lag", value: "\(turn)")
                    }
                    fed += 1
                }
            } else if mode != "idle", mode != "through" {
                while Double(fed) < (now - began) * 30 {
                    line()
                    game?.status("lag", value: "\(fed)")
                    fed += 1
                }
            }
            if speed > 0, last > 0, let scroll {
                scroll.contentOffset.y = max(-scroll.adjustedContentInset.top, scroll.contentOffset.y - speed * (now - last))
            }
            last = now
        }

        private func line() {
            let text = "You hit the city guard with your steel longsword for \(next % 97) damage. [\(next)]"
                + String(repeating: " Blood runs down the guard's armour.", count: next % 3)
            game?.line(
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

        private static func cpu() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }

        private static func footprint() -> Int {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            _ = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            return Int(info.phys_footprint >> 20)
        }

        private static func say(_ text: String) {
            guard let handle = try? FileHandle(forWritingTo: URL(filePath: "/tmp/fight/alone.log")) else { return }
            handle.seekToEndOfFile()
            handle.write(Data("\(text)\n".utf8))
            try? handle.close()
        }
    }
#endif
