import Foundation
import SwiftUI
import Testing

@testable import Mudlet

// Which notice a start shows after the last run's record, that answering the one about iOS stopping Mudlet keeps it
// away, and what a crash's report says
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
        #expect(next.showing == .endedAway)
        next.answer(.endedAway)
        #expect(next.showing == nil)
        next.connectedGames = { 1 }
        next.moved(to: .background)
        #expect(LaunchNotices(defaults: defaults).showing == nil)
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

    @Test func aCrashsIssueHasTheVersionsAndNothingElse() throws {
        let url = try #require(LaunchNotices.crashIssue(app: "0.1", build: "7", system: "18.6", device: "iPhone"))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.absoluteString.hasPrefix("https://github.com/Mudlet/ios/issues/new?"))
        #expect(items.first { $0.name == "title" }?.value == "Crash")
        let body = try #require(items.first { $0.name == "body" }?.value)
        #expect(body.contains("Mudlet 0.1 (7), iOS 18.6, iPhone"))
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
