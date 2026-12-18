import Foundation
import Testing
@testable import MudletCore

/// The PTB's check for a newer build, with a fake clock and a fake GitHub: never a real request.
@MainActor
struct PtbUpdateCheckTests {
    private final class MemoryStore: PtbUpdateCheck.Store {
        var lastCheckMs: Int64 = 0
        var newestVersion: Int64 = 0
        var dismissedVersion: Int64 = 0
    }

    private final class World {
        var now: Int64 = 1_763_000_000_000
        var wanted = true
        var asked = 0
    }

    private static let installed: Int64 = 263181530
    private static let day = PtbUpdateCheck.dayMs

    private let store = MemoryStore()
    private let world = World()
    private let check: PtbUpdateCheck

    init() {
        let world = world
        check = PtbUpdateCheck(store: store, installedVersion: Self.installed, nowMs: { world.now }, wanted: { world.wanted })
    }

    // GitHub's answer for the pre-release, as the release workflow writes its notes
    private static func release(_ version: Int64, tag: String = "ptb", newline: String = "\n", draft: Bool? = nil) -> String {
        var json: [String: Any] = [
            "tag_name": tag, "prerelease": true, "html_url": "https://github.com/Mudlet/android/releases/tag/\(tag)",
            "body": ["Mudlet for Android, public test build.", "", "<!-- mudlet: abc -->", "<!-- versionCode: \(version) -->", "<!-- play: uploaded -->"]
                .joined(separator: newline),
        ]
        if let draft { json["draft"] = draft }
        return String(decoding: try! JSONSerialization.data(withJSONObject: json), as: UTF8.self)
    }

    private func answering(_ answer: String?) -> () async -> String? {
        let world = world
        return {
            world.asked += 1
            return answer
        }
    }

    @Test func theVersionIsTheNotesMarker() {
        #expect(PtbUpdateCheck.versionCode(Self.release(263181530)) == 263181530)
        #expect(PtbUpdateCheck.versionCode(Self.release(263181530, newline: "\r\n")) == 263181530, "notes edited on github.com have \\r\\n")
        #expect(PtbUpdateCheck.versionCode(Self.release(263181530, tag: "android-v1.0")) == nil, "another release")
        #expect(PtbUpdateCheck.versionCode(Self.release(263181530, draft: true)) == nil, "a draft")
        #expect(PtbUpdateCheck.versionCode(Self.release(263181530, draft: false)) == 263181530, "not a draft")
        #expect(PtbUpdateCheck.versionCode(#"{"tag_name":"ptb","body":"versionCode 263181530"}"#) == nil, "no marker")
        #expect(PtbUpdateCheck.versionCode(#"{"tag_name":"ptb"}"#) == nil, "no notes")
        #expect(PtbUpdateCheck.versionCode(#"{"tag_name":"ptb","body":"<!-- versionCode: 1 -->\n<!-- versionCode: 2 -->"}"#) == nil, "two markers")
        #expect(PtbUpdateCheck.versionCode(#"{"tag_name":"ptb","body":"x <!-- versionCode: 263181530 -->"}"#) == nil, "the marker within a line")
        #expect(PtbUpdateCheck.versionCode(#"{"tag_name":"ptb","body":"<!-- versionCode: -1 -->"}"#) == nil, "not a number")
        #expect(PtbUpdateCheck.versionCode(#"{"tag_name":"ptb","body":"<!-- versionCode: 0 -->"}"#) == nil, "zero")
        #expect(PtbUpdateCheck.versionCode(#"{"tag_name":"ptb","body":"<!-- versionCode: 12345678901 -->"}"#) == nil, "longer than a versionCode")
        #expect(PtbUpdateCheck.versionCode("<html>rate limited</html>") == nil, "not JSON")
        #expect(PtbUpdateCheck.versionCode("[]") == nil, "a JSON array")
        #expect(PtbUpdateCheck.versionCode("") == nil, "nothing")
    }

    @Test func onlyAVersionAboveTheInstalledOneIsOffered() async {
        _ = await check.runIfDue(answering(Self.release(Self.installed)))
        #expect(check.offered == nil, "the same build")
        world.now += Self.day
        _ = await check.runIfDue(answering(Self.release(Self.installed - 1)))
        #expect(check.offered == nil, "an older build")
        world.now += Self.day
        _ = await check.runIfDue(answering(Self.release(Self.installed + 1)))
        #expect(check.offered == Self.installed + 1, "a newer build")
        let now = world.now
        #expect(PtbUpdateCheck(store: store, installedVersion: Self.installed + 1, nowMs: { now }).offered == nil, "a newer build installed since")
    }

    @Test func itAsksAtMostOnceADay() async {
        #expect(await check.runIfDue(answering(Self.release(Self.installed + 1))) == Self.installed + 1, "GitHub's version")
        #expect(world.asked == 1, "the first time")
        world.now += Self.day - 1
        #expect(!check.due())
        #expect(await check.runIfDue(answering(Self.release(Self.installed + 2))) == nil, "not asked")
        #expect(world.asked == 1, "not within the day")
        #expect(check.offered == Self.installed + 1)
        world.now += 1
        #expect(check.due())
        _ = await check.runIfDue(answering(Self.release(Self.installed + 2)))
        #expect(world.asked == 2, "a day later")
        #expect(check.offered == Self.installed + 2)
    }

    @Test func aFailedOrOddAnswerIsNotAskedAgainThatDay() async {
        for answer in [nil, "<html>rate limited</html>", Self.release(Self.installed + 1, tag: "other")] {
            let before = world.asked
            #expect(await check.runIfDue(answering(answer)) == nil, "no version from \(answer ?? "nil")")
            #expect(world.asked == before + 1, "asked once for \(answer ?? "nil")")
            #expect(check.offered == nil, "nothing offered for \(answer ?? "nil")")
            world.now += Self.day - 1
            _ = await check.runIfDue(answering(Self.release(Self.installed + 1)))
            #expect(world.asked == before + 1, "not again within the day after \(answer ?? "nil")")
            world.now += 1
        }
    }

    @Test func turnedOffItDoesNotAsk_butStillKnowsWhatItFound() async {
        _ = await check.runIfDue(answering(Self.release(Self.installed + 1)))
        world.wanted = false
        world.now += 2 * Self.day
        #expect(!check.due())
        _ = await check.runIfDue(answering(Self.release(Self.installed + 2)))
        #expect(world.asked == 1, "not asked while off")
        #expect(check.offered == Self.installed + 1)
        world.wanted = true
        #expect(check.due())
        _ = await check.runIfDue(answering(Self.release(Self.installed + 2)))
        #expect(world.asked == 2, "asked once on again")
    }

    @Test func aClockSetBackDoesNotStopTheChecks() async {
        _ = await check.runIfDue(answering(nil))
        world.now -= 365 * Self.day
        #expect(check.due())
        _ = await check.runIfDue(answering(Self.release(Self.installed + 1)))
        #expect(world.asked == 2)
        #expect(check.offered == Self.installed + 1)
    }

    @Test func aDismissedVersionIsNotOfferedAgain_butANewerOneIs() async {
        _ = await check.runIfDue(answering(Self.release(Self.installed + 1)))
        check.dismiss()
        #expect(check.offered == nil)
        world.now += Self.day
        _ = await check.runIfDue(answering(Self.release(Self.installed + 1)))
        #expect(check.offered == nil, "the same one again")
        world.now += Self.day
        _ = await check.runIfDue(answering(Self.release(Self.installed + 2)))
        #expect(check.offered == Self.installed + 2, "a newer one")
    }

    @Test func aRollingBackAnswerKeepsTheNewestSeen() async {
        _ = await check.runIfDue(answering(Self.release(Self.installed + 2)))
        world.now += Self.day
        _ = await check.runIfDue(answering(Self.release(Self.installed + 1)))
        #expect(check.offered == Self.installed + 2)
    }

    @Test func askedNowItAsksWithinTheDayAndWhileTurnedOff_andSaysWhetherThisIsTheNewest() async {
        _ = await check.runIfDue(answering(Self.release(Self.installed)))
        world.wanted = false
        #expect(await check.runNow(answering(Self.release(Self.installed))) == .newest, "this build")
        #expect(await check.runNow(answering(Self.release(Self.installed - 1))) == .newest, "an older one")
        #expect(await check.runNow(answering(Self.release(Self.installed + 1))) == .newer(version: Self.installed + 1), "a newer one")
        #expect(world.asked == 4, "asked each time, within the day and turned off")
        #expect(check.offered == Self.installed + 1, "what it found is offered as the daily check's is")
        #expect(await check.runNow(answering(nil)) == .failed, "no answer")
        #expect(await check.runNow(answering("<html>rate limited</html>")) == .failed, "an odd answer")
        world.wanted = true
        world.now += Self.day - 1
        _ = await check.runIfDue(answering(Self.release(Self.installed + 2)))
        #expect(world.asked == 6, "the daily check counts from the last ask")
    }

    @Test func aSecondCheckWhileTheFirstWaitsDoesNotAsk() async {
        let world = world
        let check = check
        _ = await check.runIfDue {
            world.asked += 1
            #expect(!check.due(), "the time is kept before the answer comes")
            return Self.release(Self.installed + 1)
        }
        #expect(world.asked == 1)
    }
}
