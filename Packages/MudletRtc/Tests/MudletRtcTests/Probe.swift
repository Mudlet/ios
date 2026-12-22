import Foundation
import MudletCore
@testable import MudletRtc
import Testing

final class ProbeIntroducer: RemoteIntroducer {
    let inner: LoopbackPC; let start: ContinuousClock.Instant; let tag: String
    init(_ i: LoopbackPC, _ s: ContinuousClock.Instant, _ t: String) { inner = i; start = s; tag = t }
    func answer(to offer: String, mac: String, from p: RemotePairing) async throws -> String {
        print("PROBE \(tag) offer \(start.duration(to: .now)) complete=\(offer.contains("end-of-candidates"))")
        let a = try await inner.answer(to: offer, mac: mac, from: p)
        print("PROBE \(tag) answered \(start.duration(to: .now))")
        return a
    }
}
struct Probe {
    // Which stands still: Swift's tasks, or every thread
    @Test func heartbeat() async throws {
        let t0 = ContinuousClock.now
        let thread = Thread {
            var last = ContinuousClock.now
            for _ in 0..<300 { Thread.sleep(forTimeInterval: 0.05); let g = last.duration(to: .now); last = .now
                if g > .milliseconds(400) { print("PROBE thread-gap \(g) at \(t0.duration(to: .now))") } }
        }
        thread.start()
        var last = ContinuousClock.now
        while t0.duration(to: .now) < .seconds(14) { try await Task.sleep(for: .milliseconds(50)); let g = last.duration(to: .now); last = .now
            if g > .milliseconds(400) { print("PROBE task-gap \(g) at \(t0.duration(to: .now))") } }
    }
    @Test(arguments: ["stun", "none"]) func phases(_ kind: String) async throws {
        let s0 = ContinuousClock.now
        let pc = try LoopbackPC()
        print("PROBE \(kind) pc-made \(s0.duration(to: .now))")
        var timing = IntroducedWayIn.Timing(); timing.gather = .milliseconds(300)
        let start = ContinuousClock.now
        let p = try RtcPeer(stunServers: kind == "stun" ? ["stun:127.0.0.1:9"] : [])
        print("PROBE \(kind) peer-init \(start.duration(to: .now))"); p.close()
        let s2 = ContinuousClock.now
        let c = try await IntroducedWayIn(pairing: pc.pairing, introducer: ProbeIntroducer(pc, s2, kind), stunServers: kind == "stun" ? ["stun:127.0.0.1:9"] : [], timing: timing).open()
        print("PROBE \(kind) open \(s2.duration(to: .now))"); c.close()
    }
}
