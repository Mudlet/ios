import Foundation
import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing

@testable import Mudlet

// Which notice a start shows after the last run's record, that answering the one about iOS stopping Mudlet keeps it
// away, and that a crash's Report opens Report a problem in the window that asked
@MainActor struct LaunchNoticesTests {
    private let defaults: UserDefaults

    init() throws {
        let name = "LaunchNoticesTests.\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    @Test func aFirstStartShowsNothing() {
        #expect(LaunchNotices(defaults: defaults).showing == nil)
    }

    @Test func aRunThatEndedInFrontIsOfferedForAReport() {
        let run = LaunchNotices(defaults: defaults)
        run.moved(to: .active)
        let next = LaunchNotices(defaults: defaults)
        #expect(next.showing == .crashed)
        next.answer(.crashed)
        #expect(next.showing == nil)
    }

    @Test func aRunEndedAwayWithGamesConnectedIsExplainedUntilAnswered() {
        let run = LaunchNotices(defaults: defaults)
        run.connectedGames = { 2 }
        run.moved(to: .background)
        let next = LaunchNotices(defaults: defaults)
        #expect(next.showing == nil, "iOS may report a crash yet")
        #expect(!next.busy(in: UUID()), "what else a start asks does not wait for that")
        next.noReportCame()
        #expect(next.showing == nil)
        #expect(!next.busy(in: UUID()), "nor is it closed for a notice that waits for it to go")
        next.showWaiting()
        #expect(next.showing == .endedAway)
        #expect(next.busy(in: UUID()))
        next.crashReported()
        next.showWaiting()
        #expect(next.showing == .endedAway, "too late to take its place")
        next.answer(.endedAway)
        #expect(next.showing == nil)
        next.connectedGames = { 1 }
        next.moved(to: .background)
        let last = LaunchNotices(defaults: defaults)
        last.noReportCame()
        last.showWaiting()
        #expect(last.showing == nil)
        #expect(!last.busy(in: UUID()))
    }

    // As the app wires it: the games counted are the engine's
    @Test func aRunEndedAwayWithAGameTheEngineHasConnectedIsExplained() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
        control.host = engine
        let run = LaunchNotices(defaults: defaults)
        run.follow(engine)
        run.moved(to: .background)
        #expect(LaunchNotices(defaults: defaults).lastEnding == .endedAway(connected: false))
        let game = try #require(try engine.connect("Fake"))
        #expect(engine.gamesConnected == ["Fake"])
        run.moved(to: .background)
        let next = LaunchNotices(defaults: defaults)
        next.noReportCame()
        next.showWaiting()
        #expect(next.showing == .endedAway)
        // One that ends, or only tries to connect, in the time away has nothing to lose
        run.moved(to: .background)
        game.status("connection", value: "connecting fake.example 23")
        #expect(LaunchNotices(defaults: defaults).lastEnding == .endedAway(connected: false))
        run.moved(to: .background)
        game.status("connection", value: "connected")
        #expect(LaunchNotices(defaults: defaults).lastEnding == .endedAway(connected: true))
        run.moved(to: .background)
        game.status("connection", value: "error: busy")
        #expect(LaunchNotices(defaults: defaults).lastEnding == .endedAway(connected: true), "it stays connected")
        run.moved(to: .background)
        run.ending()
        game.status("connection", value: "connected")
        #expect(LaunchNotices(defaults: defaults).lastEnding == .clean)
        run.moved(to: .active)
        game.status("connection", value: "disconnected")
        #expect(LaunchNotices(defaults: defaults).lastEnding == .crashed, "in front, a connection moves nothing")
    }

    // With games connected or none, and though the notice that iOS stopped Mudlet was answered long ago
    @Test(arguments: [0, 1], [true, false])
    func aRunThatCrashedAwayIsOfferedForAReport(connected: Int, beforeTheWaitEnds: Bool) {
        let run = LaunchNotices(defaults: defaults)
        run.answer(.endedAway)
        run.connectedGames = { connected }
        run.moved(to: .background)
        let next = LaunchNotices(defaults: defaults)
        if beforeTheWaitEnds {
            next.crashReported()
            next.noReportCame()
        } else {
            next.noReportCame()
            next.crashReported()
        }
        next.showWaiting()
        #expect(next.showing == .crashed)
        // A report that comes late, or again, asks nothing after a clean ending
        next.ending()
        let clean = LaunchNotices(defaults: defaults)
        clean.crashReported()
        clean.showWaiting()
        #expect(clean.showing == nil)
    }

    @Test func inactiveIsStillOnTheScreen() {
        let run = LaunchNotices(defaults: defaults)
        run.connectedGames = { 1 }
        run.moved(to: .inactive)
        #expect(LaunchNotices(defaults: defaults).showing == .crashed)
    }

    @Test func aRunThatEndedCleanlyShowsNothing() {
        let run = LaunchNotices(defaults: defaults)
        run.ending()
        #expect(LaunchNotices(defaults: defaults).showing == nil)
    }

    @Test func aUITestsRunShowsNothing() {
        LaunchNotices(defaults: defaults).moved(to: .active)
        defaults.set(true, forKey: "resetForUITests")
        #expect(LaunchNotices(defaults: defaults).showing == nil)
    }

    @Test func reportOpensReportAProblemInTheWindowThatAsked() {
        LaunchNotices(defaults: defaults).moved(to: .active)
        let notices = LaunchNotices(defaults: defaults)
        let window = UUID()
        notices.claim(for: window)
        notices.report(in: window)
        #expect(notices.showing == nil)
        #expect(notices.reportIn == window)
        notices.reportClosed()
        #expect(notices.reportIn == nil)
    }

    @Test func aWindowsOtherQuestionsWaitForItsNoticeAndItsReport() {
        let window = UUID()
        let other = UUID()
        #expect(!LaunchNotices(defaults: defaults).busy(in: window))
        LaunchNotices(defaults: defaults).moved(to: .active)
        let notices = LaunchNotices(defaults: defaults)
        #expect(notices.busy(in: window), "before any window has claimed it")
        notices.claim(for: window)
        #expect(notices.busy(in: window))
        #expect(!notices.busy(in: other), "another window asks at once, before anything opens there")
        notices.report(in: window)
        #expect(notices.busy(in: window))
        // Its Close, while the sheet is still on its way out
        notices.reportClosed()
        #expect(notices.busy(in: window))
        notices.reportGone()
        #expect(!notices.busy(in: window))
    }

    @Test func aNoticeAnsweredWithoutAReportHoldsNothingBack() {
        LaunchNotices(defaults: defaults).moved(to: .active)
        let notices = LaunchNotices(defaults: defaults)
        let window = UUID()
        notices.claim(for: window)
        notices.answer(.crashed)
        #expect(!notices.busy(in: window))
    }

    @Test func aWindowClosedAsItsReportGoesHoldsNothingBack() {
        LaunchNotices(defaults: defaults).moved(to: .active)
        let notices = LaunchNotices(defaults: defaults)
        let window = UUID()
        notices.report(in: window)
        notices.reportClosed()
        notices.release(from: window)
        #expect(!notices.busy(in: window))
    }

    @Test func aWindowClosedWithTheNoticeUnansweredHoldsNothingBackInAnother() {
        LaunchNotices(defaults: defaults).moved(to: .active)
        let notices = LaunchNotices(defaults: defaults)
        let window = UUID()
        notices.claim(for: window)
        notices.release(from: window)
        #expect(!notices.busy(in: UUID()))
    }

    @Test func aReportGoesWithItsWindow() {
        LaunchNotices(defaults: defaults).moved(to: .active)
        let notices = LaunchNotices(defaults: defaults)
        let window = UUID()
        notices.claim(for: window)
        notices.report(in: window)
        notices.release(from: UUID())
        #expect(notices.reportIn == window)
        notices.release(from: window)
        #expect(notices.reportIn == nil)
        #expect(!notices.busy(in: window))
    }

    @Test func oneWindowShowsTheNoticeUntilItGoes() {
        let notices = LaunchNotices(defaults: defaults)
        let first = UUID()
        let second = UUID()
        notices.claim(for: first)
        notices.claim(for: second)
        #expect(notices.shownIn == first)
        notices.release(from: second)
        #expect(notices.shownIn == first)
        notices.release(from: first)
        notices.claim(for: second)
        #expect(notices.shownIn == second)
    }
}
