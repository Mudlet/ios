import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// Waits until it holds, for 30 seconds in which the app could have come to it: three minutes at most, as an app held up
/// by a lock looks like one that has stood still
@MainActor
func until(_ what: Comment, _ holds: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(180)
    var waited = Duration.zero
    while true {
        let (began, used) = (ContinuousClock.now, clock())
        if holds() { return }
        try #require(waited < .seconds(30) && ContinuousClock.now < end, what)
        try await Task.sleep(for: .milliseconds(50))
        let ran = Duration.seconds(Double(clock() - used) / Double(CLOCKS_PER_SEC))
        waited += timeToAct(in: ContinuousClock.now - began, ran: ran)
    }
}

/// How much of the time from one look to the next, some 50 ms, the app had. The simulator stops for seconds at a time on
/// CI, once for 38, and the app gets no processor time then; one that keeps itself busy does
private func timeToAct(in elapsed: Duration, ran: Duration) -> Duration {
    min(elapsed, .milliseconds(100) + ran)
}

/// The frames the screen has shown: none while the simulator stands still
@MainActor
private final class Frames: NSObject {
    private(set) var shown = 0
    private var link: CADisplayLink?

    override init() {
        super.init()
        link = CADisplayLink(target: self, selector: #selector(count))
        link?.add(to: .main, forMode: .common)
    }

    /// The link holds this until then
    func stop() { link?.invalidate() }

    @objc private func count() { shown += 1 }
}

/// The console in a window of its own, over a fake game logged in to, in the space a screen's bars and keyboard leave
@MainActor
private final class HostedConsole {
    @MainActor @Observable
    final class Space {
        var keyboard: CGFloat = 0
        /// Whether the connection's banner is over the console
        var banner = false
        /// How much narrower than the window the console is
        var beside: CGFloat = 0
        /// Whether this game shows, rather than another in its place
        var shown = true
        /// The pages over it, for a console in pages
        var pages: [Int] = []
        var searchFound: Int?
        var caret = false
    }

    private struct Screen: View {
        let context: UITestScreens.Context
        let space: Space
        let bar: CGFloat
        let inPages: Bool
        @State private var atBottom = true

        var body: some View {
            if inPages {
                @Bindable var space = space
                NavigationStack(path: $space.pages) {
                    console
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationDestination(for: Int.self) { Text(verbatim: "Page \($0)") }
                }
            } else {
                console
            }
        }

        @ViewBuilder private var console: some View {
            // As a game screen made again while the game goes on, which gives the console other actions each time
            let _ = (context.game.statuses["health"], context.game.statuses["lag"])
            if space.shown {
                ConsoleView(
                    game: context.game, place: context.kept.place, atBottom: $atBottom, searchFound: space.searchFound,
                    searchSteps: space.searchFound ?? 0,
                    lineActions: ConsoleLineActions(search: endSearch), caret: space.caret
                )
                .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: bar) }
                .padding(.vertical, 100)
                .padding(.top, space.banner ? 90 : 0)
                .padding(.bottom, space.keyboard)
                .padding(.trailing, space.beside)
                .environment(context.engine)
            }
        }

        // This view's own, as the game screen's are, which SwiftUI takes for others each time the view is made
        private func endSearch() { space.searchFound = nil }
    }

    private let window: UIWindow
    private let context: UITestScreens.Context
    private let space = Space()
    private let frames = Frames()

    /// height is the window's, the screen's by default; bar is that of one over the console's top, under which it
    /// scrolls; inPages is whether other pages may open over it, as over the game screen
    init(height: CGFloat? = nil, bar: CGFloat = 0, inPages: Bool = false) async throws {
        context = try ScreenHost.context()
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        if let height { window.frame.size.height = height }
        window.rootViewController = UIHostingController(
            rootView: Screen(context: context, space: space, bar: bar, inPages: inPages))
        window.isHidden = false
        try await Task.sleep(for: .milliseconds(200))
        context.game.engine.send("Ann")
        context.game.engine.sendHidden("secret")
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
        frames.stop()
    }

    /// Another game's console takes this one's place, or this one's comes back
    func show(_ shown: Bool) async throws {
        space.shown = shown
        try await until("the console \(shown ? "is not back" : "is still there")") {
            (Self.scrollView(in: window) != nil) == shown
        }
    }

    /// A page opens over the console, which keeps its view, or closes
    func page(_ open: Bool) async throws {
        space.pages = open ? [1] : []
        try await until("the page is not \(open ? "open" : "closed")") {
            (Self.scrollView(in: window) == nil) == open
        }
    }

    /// A page opens over the console and closes as soon as the console has left the window
    func pageOpensAndCloses() async throws {
        space.pages = [1]
        let end = ContinuousClock.now + .seconds(30)
        while Self.scrollView(in: window) != nil, ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(1))
        }
        try #require(Self.scrollView(in: window) == nil, "the page is not open")
        try await page(false)
    }

    /// The size the game has been told its screen has
    var screenSize: Size? { (context.game.engine as? FakeEngine)?.screenSize }

    func choose(_ font: ConsoleFontChoice) { context.engine.fonts.choose(font) }

    /// The player makes the text half as large
    func halveText() { context.engine.settings[AppSetting.textSize] /= 2 }

    /// The text four points larger
    func enlargeText() { context.engine.settings[AppSetting.textSize] += 4 }

    /// The text of this many points
    func setText(points: Int) { context.engine.settings[AppSetting.textSize] = points }

    /// The console is as much narrower as this leaves beside it, as a turn of the phone or a split window has it
    func leave(beside: CGFloat) { space.beside = beside }

    /// The console, as wide as the window, is as much narrower as wraps the lines of a fight over more rows: a phone's
    /// 180 points wrap none of them elsewhere on an iPad
    func narrow() { space.beside = (window.frame.width * 0.45).rounded() }

    /// The phone is turned on its side, which leaves the console this much lower, or back
    func turn(_ onItsSide: Bool, height: CGFloat) {
        space.keyboard = onItsSide ? height : 0
        if onItsSide { narrow() } else { leave(beside: 0) }
    }

    /// A search finds the line, which scrolls to it
    func find(_ line: Int) { space.searchFound = line }

    /// A search finds the last line; the line
    @discardableResult func findTheLast() throws -> Int {
        let last = try #require(context.game.lines.last?.id)
        find(last)
        return last
    }

    /// 600 uneven lines come, and a search finds one this many fifths of a view's lines above the last, with the text's
    /// end still in view; the line
    func findAboveTheEnd(fifths: Int) async throws -> Int {
        unevenLines(600)
        _ = try await settled()
        let last = try findTheLast()
        _ = try await settled()
        let line = try last - (last - #require(top)) * fifths / 5
        find(line)
        _ = try await settled()
        #expect(try await belowTheView() < 24, "the text's end is in view")
        return line
    }

    /// Whether all of the line shows, to within half a row: by the rows from it to the text's end
    func shows(_ line: Int) async throws -> Bool {
        let scroll = try await settled()
        let cell = ConsoleMetrics.cell(
            context.engine.fonts.current, points: CGFloat(context.engine.settings[AppSetting.textSize]))
        let screen = try #require(ConsoleMetrics.fit(scroll.bounds.size, sidePadding: 16, cell: cell))
        let lines = context.game.lines.filter { $0.id >= line } + [context.game.tailLine].compactMap(\.self)
        let heights = lines.map { CGFloat(LineWrap.rows($0.text, columns: screen.columns)) * cell.height }
        let top = scroll.contentSize.height - heights.reduce(0, +)
        let bottom = try top + #require(heights.first)
        let from = scroll.bounds.minY + scroll.adjustedContentInset.top
        return top > from - cell.height / 2 && bottom < scroll.bounds.maxY + cell.height / 2
    }

    func endSearch() { space.searchFound = nil }

    /// A script clears the console
    func clear() { context.game.cleared() }

    var following: Bool { context.kept.place.following }

    /// The lines that came since the player scrolled back, as Jump to newest counts them
    var unseen: Int { context.kept.place.unseen(linesAdded: context.game.linesAdded) }

    /// 55 lines of art that a phone wraps, in one batch, then a question and the prompt
    func burst() { context.game.engine.send("burst") }

    /// The line at the top of what shows
    var top: Int? { context.kept.place.top(clears: context.game.clears) }

    var linesAdded: Int { context.game.linesAdded }

    var firstKept: Int? { context.game.lines.first?.id }

    /// Lines of a fight, in the colours of one, some of them of more rows than others
    func fight(_ numbers: Range<Int>) {
        for number in numbers {
            let text =
                "You hit the city guard with your steel longsword for \(number % 97) damage."
                + String(repeating: " Blood runs down the guard's armour.", count: number % 3)
            context.game.line(
                text,
                runs: [
                    ColorRun(start: 0, length: 8, fg: 2), ColorRun(start: 8, length: 14, fg: 11),
                    ColorRun(start: 22, length: text.utf16.count - 22, fg: 7),
                ], isPrompt: false, time: 0, lineId: Int64(number))
        }
    }

    /// Text from the game, every third line of which wraps over several rows
    func unevenLines(_ count: Int) {
        for number in 1...count {
            let text = "Line \(number)" + (number % 3 == 0 ? String(repeating: " and more of it", count: 20) : "")
            context.game.line(text, runs: [], isPrompt: false, time: 0, lineId: 0)
        }
    }

    /// A script colours the line, which fight made
    func colour(_ number: Int) {
        guard let line = context.game.lines.last(where: { $0.lineId == Int64(number) }) else { return }
        context.game.lineUpdated(
            Int64(number), text: line.text,
            runs: [ColorRun(start: 0, length: line.text.utf16.count, fg: number % 7 + 1)],
            isPrompt: false, deleted: false)
    }

    func status(_ name: String, _ value: String) { context.game.status(name, value: value) }

    /// Lines from the game of one link each, numbered as the line
    func linkedLines(_ numbers: Range<Int>) throws {
        try nameLinks(numbers, "first")
        for number in numbers {
            context.game.line(
                "A link", runs: [ColorRun(start: 0, length: 6, link: number)], isPrompt: false, time: 0, lineId: 0)
        }
    }

    /// The game's scripts give these links another tool tip
    func nameLinks(_ links: Range<Int>, _ tooltip: String) throws {
        let engine = try #require(context.game.engine as? FakeEngine)
        for link in links { engine.links[link] = ConsoleLink(tooltip: tooltip) }
        context.game.links.linksChanged([])
    }

    /// The link's tool tip as the engine last told the console; nil for one not asked about
    func told(_ link: Int) -> String? { context.game.links.info(link)?.tooltip }

    /// The keyboard opens, animated as the system's
    func openKeyboard(_ height: CGFloat = 290) { withAnimation(.easeOut(duration: 0.25)) { space.keyboard = height } }

    func closeKeyboard() { withAnimation(.easeOut(duration: 0.25)) { space.keyboard = 0 } }

    /// The connection is lost, or back
    func showBanner(_ shown: Bool) { space.banner = shown }

    /// The console's scroll view, once it has kept still for half a second of the frames shown
    func settled() async throws -> UIScrollView {
        try await until("the console has no scroll view") { Self.scrollView(in: window) != nil }
        let scroll = try #require(Self.scrollView(in: window))
        var last = (CGPoint.zero, CGSize.zero)
        var still = 0
        var seen = frames.shown
        try await until("the console does not come to rest") {
            guard frames.shown > seen else { return false }
            seen = frames.shown
            let now = (scroll.contentOffset, scroll.contentSize)
            still = now == last ? still + 1 : 0
            last = now
            return still == 10
        }
        return scroll
    }

    /// Until the screen has shown what changed: the frame under way may have been made before it
    func shown() async throws {
        let from = frames.shown
        try await until("the screen shows no frames") { frames.shown >= from + 3 }
    }

    /// How far the text's end is below what shows
    func belowTheView() async throws -> CGFloat {
        let scroll = try await settled()
        return scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.maxY
    }

    /// Taps the clock, which scrolls to the text's start
    func scrollToStart() async throws {
        let scroll = try await settled()
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
        try await until("the console still follows the newest line") { !following }
    }

    /// Scrolls up by distance as a keyboard or VoiceOver does, which animate
    func scrollUp(by distance: CGFloat) async throws {
        let scroll = try await settled()
        let start = -scroll.adjustedContentInset.top
        scroll.setContentOffset(CGPoint(x: 0, y: max(scroll.contentOffset.y - distance, start)), animated: true)
        try await until("the console still follows the newest line") { !following }
    }

    /// Scrolls to a little above the text's end, which the keyboard keeps from view
    func scrollNearTheEnd() async throws {
        let scroll = try await settled()
        scroll.setContentOffset(
            CGPoint(x: 0, y: scroll.contentSize.height - scroll.bounds.height - 100), animated: true)
        #expect((25..<280).contains(try await belowTheView()), "the end is not where the keyboard was")
        #expect(!following)
    }

    /// Scrolls up a screen at a time to the text's start, each before the last has come to rest, as a key held down does;
    /// the line at the top as the last begins
    func pageUpToStart() async throws -> Int? {
        let scroll = try await settled()
        let start = -scroll.adjustedContentInset.top
        for _ in 0..<200 where scroll.contentOffset.y > start {
            let next = max(start, scroll.contentOffset.y - scroll.bounds.height)
            let from = top
            scroll.setContentOffset(CGPoint(x: 0, y: next), animated: true)
            if next == start { return from }
            try await Task.sleep(for: .milliseconds(150))
        }
        return top
    }

    /// A finger goes down on the text, or up
    func touch(_ down: Bool) async throws {
        context.kept.place.touched = down
        try await shown()
    }

    /// The line still being written, which an empty text takes away, as a script deletes it
    func write(_ text: String) { context.game.tail(text, runs: [], isPrompt: false, time: 0) }

    /// The lines selected with the mouse
    var selection: LineSelection? {
        get { context.kept.place.selection }
        set { context.kept.place.selection = newValue }
    }

    /// The text's caret has the keys, on the newest line
    func giveTheTextTheCaret() { space.caret = true }

    func takeTheCaret() { space.caret = false }

    /// Something opens over the console, as a line's menu does, or closes
    func cover(_ covered: Bool) async throws {
        let root = try #require(window.rootViewController)
        if covered { root.present(UIViewController(), animated: false) } else { root.dismiss(animated: false) }
        try await until("it is not \(covered ? "open" : "closed")") { (root.presentedViewController != nil) == covered }
    }

    private static func scrollView(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }
}

/// The console follows the newest line to its end, whatever moves as it comes
@MainActor
@Suite(.serialized)
struct ConsoleFollowTests {
    // Lines longer than the console is wide, more than are drawn with the newest in view: how high the others are is
    // guessed, and wrongly for these, but neither where the text ends nor how high it is once all have been drawn
    @Test(arguments: [1, 3]) func aBurstEndsWhereItDoesOnceItsLinesAreDrawn(bursts: Int) async throws {
        // Tall enough to show every line, so each is laid out
        let tall = try await HostedConsole(height: 10_000)
        defer { tall.close() }
        for _ in 0..<bursts { tall.burst() }
        let height = try await tall.settled().contentSize.height
        let console = try await HostedConsole()
        defer { console.close() }
        for _ in 0..<bursts { console.burst() }
        #expect(abs(try await console.belowTheView()) < 1)
        let top = try #require(try await topSettled(console))
        _ = try await console.pageUpToStart()
        // Where the last page ends short of the start, as the lines it drew are higher than they were taken to be
        for _ in 0..<5 where try await topSettled(console) != console.firstKept { try await console.scrollToStart() }
        #expect(try await topSettled(console) == console.firstKept)
        let measured = try await console.settled().contentSize.height
        #expect(abs(measured - height) < 2, "\(measured), and \(height) with every line laid out")
        try await console.scrollUp(by: -console.belowTheView())
        #expect(try await topSettled(console) == top)
    }

    @Test(arguments: [0, 60, 150])
    func aBurstAsTheKeyboardOpensIsFollowed(afterMilliseconds delay: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.openKeyboard()
        try await Task.sleep(for: .milliseconds(delay))
        console.burst()
        let below = try await console.belowTheView()
        #expect(below < 24, "\(below) pt short")
    }

    // The game's last words come with the banner, or the game is silent
    @Test(arguments: [0, 3], [false, true])
    func theConnectionsBannerLeavesTheNewestLineInView(words: Int, keyboard: Bool) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<3000)
        if keyboard { console.openKeyboard() }
        _ = try await console.settled()
        for (round, shown) in [true, false, true, false].enumerated() {
            console.showBanner(shown)
            let from = 3000 + round * words
            console.fight(from..<from + words)
            let below = try await console.belowTheView()
            #expect(abs(below) < 1, "\(below) pt from the end, the banner \(shown ? "there" : "gone")")
            #expect(console.following)
        }
    }

    @Test func aGameSwitchedBackToIsWhereThePlayerScrolledBackTo() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(1..<181)
        _ = try await console.settled()
        console.find(60)
        let left = try await console.settled().contentOffset.y
        let below = try await console.belowTheView()
        #expect(below > 500, "scrolled back")
        try await console.show(false)
        try console.linkedLines(181..<201)
        try await console.show(true)
        let back = try await console.settled().contentOffset.y
        // The line at the top was in part above the view: it comes back whole
        #expect(abs(back - left) < 30, "\(back), and \(left) when left")
        #expect(console.unseen == 20)
    }

    @Test func aGameSwitchedBackToFollowsTheNewestLineIfThePlayerDid() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(1..<181)
        _ = try await console.settled()
        try await console.show(false)
        try console.linkedLines(181..<201)
        try await console.show(true)
        let below = try await console.belowTheView()
        #expect(below < 24, "\(below) pt short")
        #expect(console.unseen == 0)
    }

    // Once with all of its text in view, once with more than fits
    @Test(arguments: [184, 281])
    func aGameClearedWhileAwayIsAtItsNewestLine(upTo end: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(1..<181)
        _ = try await console.settled()
        console.find(60)
        #expect(try await console.belowTheView() > 500, "scrolled back")
        try await console.show(false)
        console.clear()
        try console.linkedLines(181..<end)
        try await console.show(true)
        #expect(try await console.belowTheView() < 24)
        #expect(console.following)
    }

    @Test(arguments: [2, 1000, 5000])
    func aSearchScrollsToTheLineFoundInALongGame(_ line: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(6000)
        _ = try await console.settled()
        console.find(line)
        let top = try #require(try await topSettled(console), "nothing at the top")
        #expect(top <= line && line < top + 40, "\(line) was found, and \(top) is at the top")
        #expect(!console.following)
    }

    // The lines above those being read are then higher than the space there is for them
    @Test func aSearchScrollsToTheFirstLinesOnceTheTextIsLarger() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<1_000)
        _ = try await console.settled()
        console.find(100)
        // On its way to the first: the lines above have grown, and the text has not been moved down for it
        try await Task.sleep(for: .milliseconds(70))
        console.enlargeText()
        try await Task.sleep(for: .milliseconds(30))
        console.find(2)
        let top = try await topSettled(console)
        #expect(top == console.firstKept)
    }

    // One with a screen of lines after it, one with fewer, and one that leaves the view at the text's very end
    @Test(arguments: [500, 597, 606]) func aMatchNearTheEndIsNotScrolledAwayByNewLines(_ line: Int) async throws {
        let alone = try await HostedConsole()
        defer { alone.close() }
        alone.unevenLines(600)
        _ = try await alone.settled()
        alone.find(line)
        let expected = try #require(try await topSettled(alone))
        #expect(expected <= line && line < expected + 40, "\(expected) is at the top")

        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        console.find(line + 1)
        // Another before the view has come to rest at the first
        try await Task.sleep(for: .milliseconds(20))
        console.find(line)
        let top = try await topSettled(console)
        #expect(top == expected)
        #expect(!console.following)
        // By itself, a row is within what counts as the end
        for count in [1, 1, 20] {
            console.unevenLines(count)
            let now = try await topSettled(console)
            #expect(now == top, "with \(count) more")
        }
        #expect(!console.following)
        #expect(console.unseen == 22)
    }

    // The view is at the text's end, which it goes on with once nothing there is being read
    @Test(arguments: [false, true])
    func theEndIsFollowedAgainOnceTheSearchThatWentThereIsClosed(atOnce: Bool) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        try console.findTheLast()
        if atOnce {
            try await until("the view is not on its way") { !console.following }
        } else {
            // Within what counts as the end
            _ = try await console.settled()
            console.unevenLines(1)
            #expect(try await console.belowTheView() > 5)
            #expect(!console.following)
        }
        console.endSearch()
        try await until("the newest line is not followed") { console.following }
        #expect(abs(try await console.belowTheView()) < 1)
    }

    @Test(arguments: [20, 50, 70, 90, 110, 130, 150])
    func aLineThatComesOnTheWayToAMatchLeftAtOnceIsAllInView(delay: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        try console.findTheLast()
        try await until("the view is not on its way") { !console.following }
        console.endSearch()
        try await Task.sleep(for: .milliseconds(delay))
        console.unevenLines(1)
        try await until("the newest line is not followed") { console.following }
        let below = try await console.belowTheView()
        #expect(abs(below) < 1, "\(below) pt from the end")
    }

    @Test func aMatchAtTheEndStaysThereAsTheCaretComesAndGoes() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        try console.findTheLast()
        _ = try await console.settled()
        console.giveTheTextTheCaret()
        _ = try await console.settled()
        console.takeTheCaret()
        try await console.shown()
        #expect(!console.following)
    }

    @Test func aMatchAtTheEndStaysInViewAsTheKeyboardOpens() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        try console.findTheLast()
        _ = try await console.settled()
        console.openKeyboard()
        #expect(abs(try await console.belowTheView()) < 1)
        let top = try await topSettled(console)
        console.unevenLines(1)
        #expect(try await topSettled(console) == top)
        #expect(!console.following)
    }

    // The view goes back to where the text ended as the keyboard opened, short of where it ends by then
    @Test(arguments: [4, 8, 12, 20]) func aMatchReadAsLinesComeStaysAsTheKeyboardOpensAgain(apart: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        try console.findTheLast()
        _ = try await console.settled()
        console.openKeyboard()
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(apart))
            console.unevenLines(3)
        }
        let top = try #require(try await topSettled(console))
        #expect(!console.following)
        console.closeKeyboard()
        #expect(try await topSettled(console) == top)
        console.openKeyboard()
        #expect(try await topSettled(console) == top)
    }

    @Test(arguments: [(10, 1), (20, 3), (80, 3)])
    func aMatchAtTheEndIsNotCoveredByTheKeyboardAsLinesCome(apart: Int, lines: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        try console.findTheLast()
        let end = try await console.settled().contentSize.height
        console.openKeyboard()
        for _ in 0..<(240 / apart) {
            try await Task.sleep(for: .milliseconds(apart))
            console.unevenLines(lines)
        }
        let shows = try await console.settled().bounds
        #expect(end - shows.maxY < 1, "the match ends \(end - shows.maxY) pt below what shows")
        #expect(shows.minY < end - 10, "the match ends \(shows.minY - end) pt above what shows")
        console.closeKeyboard()
        _ = try await console.settled()
        #expect(!console.following)
    }

    // Halfway up a view at the text's end: a keyboard over more than half of it leaves no room for both
    @Test(arguments: [0.3, 0.7]) func aMatchAboveTheEndStaysInViewAsTheKeyboardOpens(share: Double) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        let line = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        // Within the slack
        #expect(try await console.belowTheView() < 24)
        console.openKeyboard(share * height)
        #expect(try await console.shows(line))
        #expect(!console.following)
        // The keyboard alone keeps the end from view
        console.endSearch()
        try await until("the newest line is not followed") { console.following }
        #expect(abs(try await console.belowTheView()) < 1)
    }

    // In the middle of the view it would be under the keyboard, over more than half of it
    @Test(arguments: [0, 100]) func aMatchFarFromTheEndIsNotCoveredByTheKeyboard(under bar: CGFloat) async throws {
        let console = try await HostedConsole(bar: bar)
        defer { console.close() }
        // Of one row each
        try console.linkedLines(0..<1000)
        _ = try await console.settled()
        console.find(500)
        let scroll = try await console.settled()
        let row = scroll.contentSize.height / CGFloat(console.linesAdded)
        console.openKeyboard(0.7 * scroll.bounds.height)
        let shows = try await console.settled().bounds.height - bar
        let rows = Int(shows / row)
        let top = try #require(console.top)
        #expect((top..<top + rows).contains(500), "\(top) is at the top of \(rows) rows")
        console.closeKeyboard()
        #expect(try await topSettled(console) == top)
        console.openKeyboard(0.7 * scroll.bounds.height)
        #expect(try await topSettled(console) == top)
    }

    // Down or up, two screens or a few rows
    @Test(arguments: [2, 0.6, -0.6]) func aMatchScrolledAwayFromIsLeftAsTheKeyboardOpens(by: Double) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(0..<1000)
        _ = try await console.settled()
        console.find(500)
        let scroll = try await console.settled()
        scroll.setContentOffset(
            CGPoint(x: 0, y: scroll.contentOffset.y + by * scroll.bounds.height), animated: true)
        let top = try #require(try await topSettled(console))
        console.openKeyboard()
        #expect(try await topSettled(console) == top)
    }

    // Nothing is read any more, so the text's end, come to as the keyboard goes, is followed
    @Test func theEndIsFollowedPastAMatchScrolledAwayFrom() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        console.find(300)
        _ = try await console.settled()
        console.openKeyboard()
        try await console.scrollNearTheEnd()
        console.closeKeyboard()
        try await until("the newest line is not followed") { console.following }
    }

    @Test func theEndIsFollowedPastAMatchScrolledAwayFromInAGameComeBackTo() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        console.find(300)
        _ = try await console.settled()
        console.openKeyboard()
        try await console.scrollNearTheEnd()
        try await console.show(false)
        console.closeKeyboard()
        try await console.show(true)
        try await until("the newest line is not followed") { console.following }
    }

    @Test func theEndIsFollowedPastAMatchScrolledAwayFromAsTheGameIsLeft() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        console.find(300)
        _ = try await console.settled()
        console.openKeyboard()
        let scroll = try await console.settled()
        // Wherever on its way the scroll stops, the end is no further than the keyboard is high
        let end = scroll.contentSize.height - scroll.bounds.height
        scroll.setContentOffset(CGPoint(x: 0, y: end - 250), animated: false)
        _ = try await console.settled()
        let from = scroll.contentOffset.y
        scroll.setContentOffset(CGPoint(x: 0, y: end - 60), animated: true)
        try await until("the text is not scrolled") { scroll.contentOffset.y > from + 5 }
        try await console.show(false)
        #expect(!console.following)
        console.closeKeyboard()
        try await console.show(true)
        try await until("the newest line is not followed") { console.following }
    }

    @Test func theEndIsFollowedPastAMatchDroppedWithTheOldestLines() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<9_990)
        _ = try await console.settled()
        let match = try #require(console.firstKept) + 5
        console.find(match)
        _ = try await console.settled()
        console.fight(9_990..<12_000)
        _ = try await console.settled()
        #expect(try #require(console.firstKept) > match, "it is still there")
        console.openKeyboard()
        try await console.scrollNearTheEnd()
        console.closeKeyboard()
        try await until("the newest line is not followed") { console.following }
    }

    // The end was just below the view, which has room for it with smaller text
    @Test func aMatchStaysInViewByNewLinesOnceTheTextIsSmaller() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        let line = try await console.findAboveTheEnd(fifths: 2)
        try await console.scrollUp(by: 60)
        #expect(try await console.belowTheView() > 24, "the end is in view")
        console.halveText()
        #expect(try await console.belowTheView() < 24, "the end is not in view")
        #expect(!console.following)
        console.unevenLines(20)
        #expect(try await console.shows(line))
        #expect(!console.following)
    }

    @Test func aMatchDroppedWithTheOldestLinesIsLeft() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<9_990)
        _ = try await console.settled()
        let match = try #require(console.firstKept) + 5
        console.find(match)
        _ = try await console.settled()
        console.openKeyboard()
        _ = try await console.settled()
        console.fight(9_990..<12_000)
        _ = try await console.settled()
        #expect(try #require(console.firstKept) > match, "it is still there")
        console.closeKeyboard()
        let top = try await topSettled(console)
        console.openKeyboard()
        #expect(try await topSettled(console) == top)
        console.endSearch()
        _ = try await console.settled()
        #expect(!console.following)
    }

    // The keyboard took the text up to its end, which then shows without it, and covers it again
    @Test func theEndTheKeyboardShowedAndCoversAgainIsFollowedOnceTheSearchCloses() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(0..<1000)
        let row = try await console.settled().contentSize.height / CGFloat(console.linesAdded)
        try console.findTheLast()
        let height = try await console.settled().bounds.height
        // In the middle of the view, whose end is then ten rows above the text's
        console.find(console.linesAdded - 10 - Int(height / row / 2))
        #expect(try await console.belowTheView() > 100)
        console.openKeyboard()
        _ = try await console.settled()
        console.closeKeyboard()
        #expect(try await console.belowTheView() < 1)
        console.openKeyboard()
        #expect(try await console.belowTheView() > 24)
        #expect(!console.following)
        console.endSearch()
        try await until("the newest line is not followed") { console.following }
    }

    // The end comes back into view as the keyboard goes, not as the player scrolls there
    @Test func textMadeLargerUnderTheKeyboardLeavesAMatchRead() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        let line = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.openKeyboard(0.7 * height)
        _ = try await console.settled()
        console.enlargeText()
        _ = try await console.settled()
        console.closeKeyboard()
        #expect(try await console.shows(line))
        #expect(!console.following)
    }

    @Test func aSearchClosedOnceTheTextIsLargerUnderTheKeyboardFollowsTheNewestLine() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        _ = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.openKeyboard(0.7 * height)
        _ = try await console.settled()
        console.enlargeText()
        #expect(try await console.belowTheView() > 24, "no room for the end")
        console.endSearch()
        try await until("the newest line is not followed") { console.following }
        #expect(abs(try await console.belowTheView()) < 1)
    }

    // Found at the text's end, which the keyboard had covered
    @Test func theNextMatchAtTheEndUnderTheKeyboardIsLeftInViewByNewLines() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        _ = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.openKeyboard(0.7 * height)
        #expect(try await console.belowTheView() > 24, "no room for the end")
        try console.findTheLast()
        let end = try await console.settled().contentSize.height
        console.unevenLines(5)
        let shows = try await console.settled().bounds
        #expect(!console.following)
        #expect(abs(end - shows.maxY) < 24)
    }

    // On its side, it wraps the lines elsewhere and shows fewer
    @Test func aTurnOfThePhoneKeepsAMatchAtTheEndInView() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        _ = try await console.settled()
        try console.findTheLast()
        let height = try await console.settled().bounds.height
        for onItsSide in [true, false] {
            console.turn(onItsSide, height: height / 2)
            #expect(try await console.belowTheView() < 24)
            #expect(!console.following)
        }
    }

    // The end, for which the phone on its side has no room, comes back into view
    @Test func aMatchAboveTheEndIsLeftAsThePhoneIsTurnedBack() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        let line = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.turn(true, height: height / 2)
        #expect(try await console.belowTheView() > 24, "no room for the end")
        console.turn(false, height: height / 2)
        #expect(try await console.shows(line))
        #expect(!console.following)
    }

    // The keyboard, or the phone on its side, covers the text's end, which then comes into view, and not by the player
    @Test(arguments: [false, true]) func aMatchFoundInAShorterViewStaysAsThatGrows(onItsSide: Bool) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        let line = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.find(300)
        _ = try await console.settled()
        if onItsSide { console.turn(true, height: 0.7 * height) } else { console.openKeyboard(0.7 * height) }
        _ = try await console.settled()
        console.find(line)
        #expect(try await console.belowTheView() > 24, "no room for the end")
        if onItsSide { console.turn(false, height: 0) } else { console.closeKeyboard() }
        #expect(try await console.belowTheView() < 24)
        #expect(!console.following)
        #expect(try await console.shows(line))
        console.unevenLines(20)
        #expect(try await console.shows(line))
        #expect(!console.following)
    }

    @Test(arguments: [0, 2]) func aMatchNearTheEndStaysInViewAsTheTextGetsLarger(fifths: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        let line = try await console.findAboveTheEnd(fifths: fifths)
        console.enlargeText()
        #expect(try await console.shows(line))
        #expect(!console.following)
    }

    // The view goes back down to the text's end as the keyboard goes
    @Test func aMatchAtTheEndStaysInViewEachTimeTheKeyboardOpens() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        _ = try await console.findAboveTheEnd(fifths: 0)
        for _ in 0..<3 {
            console.openKeyboard()
            #expect(abs(try await console.belowTheView()) < 1)
            console.closeKeyboard()
            #expect(abs(try await console.belowTheView()) < 1)
        }
        #expect(!console.following)
    }

    // The keyboard comes before the text, wrapped anew, is at the match again
    @Test func aMatchIsNotCoveredByAKeyboardThatOpensAsThePhoneTurns() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        let line = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.turn(true, height: height / 3)
        try await Task.sleep(for: .milliseconds(20))
        console.openKeyboard(0.7 * height)
        #expect(try await console.shows(line))
    }

    // A window's edge dragged, by less than wraps a line elsewhere
    @Test func aMatchStaysInViewAsTheKeyboardOpensOverAViewALittleNarrower() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        let line = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.leave(beside: 1)
        console.openKeyboard(0.7 * height)
        #expect(try await console.shows(line))
        #expect(!console.following)
    }

    // Of more rows than fit above the keyboard: its end, as while it is followed. With the caret, nothing else is read
    @Test func theEndOfANewestLineTallerThanTheViewStaysInViewAsTheKeyboardOpens() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        console.write(String(repeating: "What now? ", count: 60))
        _ = try await console.settled()
        console.find(604)
        let height = try await console.settled().bounds.height
        console.giveTheTextTheCaret()
        _ = try await console.settled()
        console.openKeyboard(0.85 * height)
        #expect(try await console.belowTheView() < 24)
    }

    @Test func aSearchClosedOnceThePhoneIsOnItsSideFollowsTheNewestLine() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        _ = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.turn(true, height: height / 2)
        #expect(try await console.belowTheView() > 24, "no room for the end")
        console.endSearch()
        try await until("the newest line is not followed") { console.following }
        #expect(abs(try await console.belowTheView()) < 1)
    }

    // Kept in view as the keyboard came, on the upright phone; the line at the top is kept as that turns
    @Test func aMatchATurnLeavesBelowTheViewTakesNoTextUpWithTheKeyboard() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(0..<1000)
        _ = try await console.settled()
        console.find(500)
        let height = try await console.settled().bounds.height
        console.openKeyboard(60)
        _ = try await console.settled()
        console.closeKeyboard()
        _ = try await console.settled()
        console.turn(true, height: 0.75 * height)
        let top = try #require(try await topSettled(console))
        console.openKeyboard(0.75 * height + 80)
        #expect(try await topSettled(console) == top)
    }

    @Test func theCaretFollowsTheNewestLineFromAMatchTheKeyboardCameOver() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(0..<1000)
        _ = try await console.settled()
        console.find(500)
        _ = try await console.settled()
        console.openKeyboard()
        _ = try await console.settled()
        console.closeKeyboard()
        _ = try await console.settled()
        console.giveTheTextTheCaret()
        try await until("the newest line is not followed") { console.following }
    }

    // On the last line, which the arrows and Return go by, though a match shows above it
    @Test func theCaretsLineIsNotCoveredByTheKeyboardForAMatch() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        _ = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.giveTheTextTheCaret()
        _ = try await console.settled()
        console.openKeyboard(0.7 * height)
        #expect(try await console.belowTheView() < 24)
    }

    // The caret's too, on the last line
    @Test func aTurnOfThePhoneKeepsThePromptInView() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(600)
        console.write(String(repeating: "What now? ", count: 30))
        _ = try await console.settled()
        console.find(604)
        let height = try await console.settled().bounds.height
        console.giveTheTextTheCaret()
        _ = try await console.settled()
        console.turn(true, height: height / 2)
        #expect(try await console.belowTheView() < 24)
    }

    // A banner, say, once a keyboard has gone that took the text further up
    @Test func aViewALittleShorterDoesNotGoBackDown() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(0..<1000)
        _ = try await console.settled()
        console.find(500)
        _ = try await console.settled()
        console.openKeyboard()
        let top = try #require(try await topSettled(console))
        console.closeKeyboard()
        _ = try await console.settled()
        console.openKeyboard(90)
        #expect(try await topSettled(console) == top)
    }

    // While the match is still sought, and lines come before it is found
    @Test(arguments: [0, 5]) func aSearchClosedAsTheKeyboardOpensFollowsTheNewestLine(lines: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        _ = try await console.findAboveTheEnd(fifths: 2)
        let height = try await console.settled().bounds.height
        console.openKeyboard(0.7 * height)
        try await Task.sleep(for: .milliseconds(20))
        console.endSearch()
        try await Task.sleep(for: .milliseconds(10))
        if lines > 0 { console.unevenLines(lines) }
        try await until("the newest line is not followed") { console.following }
        #expect(abs(try await console.belowTheView()) < 1)
    }

    // The suggestions above its keys come after it
    @Test(arguments: [0, 2]) func aKeyboardThatOpensInTwoStepsCoversNoMatch(fifths: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        let line = try await console.findAboveTheEnd(fifths: fifths)
        let height = try await console.settled().bounds.height
        console.openKeyboard(0.5 * height)
        try await Task.sleep(for: .milliseconds(20))
        console.openKeyboard(0.7 * height)
        #expect(try await console.shows(line))
    }

    // It gives all the lines above other heights
    @Test func aFontPickedLeavesTheLineBeingReadAtTheTop() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<3000)
        _ = try await console.settled()
        console.find(1500)
        let top = try #require(try await topSettled(console))
        let height = try await console.settled().contentSize.height
        for font in [ConsoleFontChoice.ubuntuMono, .device] {
            console.choose(font)
            let now = try await topSettled(console)
            #expect(now == top, "in \(font)")
            let anew = try await console.settled().contentSize.height
            #expect((abs(anew - height) > 100) == (font == .ubuntuMono), "from \(height) high to \(anew)")
        }
    }

    // As that does, and the lines in view have moved by the time the columns that fit are known
    @Test func aTurnOfThePhoneLeavesTheLineBeingReadAtTheTop() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<3000)
        _ = try await console.settled()
        console.find(1500)
        let top = try #require(try await topSettled(console))
        let height = try await console.settled().contentSize.height
        for narrow in [true, false] {
            if narrow { console.narrow() } else { console.leave(beside: 0) }
            let now = try await topSettled(console)
            #expect(now == top, "\(narrow ? "narrow" : "wide")")
            let anew = try await console.settled().contentSize.height
            #expect((anew > height + 100) == narrow, "from \(height) high to \(anew)")
        }
    }

    @Test func aTurnOfThePhoneAndAnotherGameLeaveTheLineBeingReadAtTheTop() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<3000)
        _ = try await console.settled()
        console.find(1500)
        let top = try #require(try await topSettled(console))
        console.narrow()
        try await Task.sleep(for: .milliseconds(20))
        try await console.show(false)
        try await console.show(true)
        let now = try await topSettled(console)
        #expect(now == top)
    }

    // For longer than one search for a line goes on
    @Test func aWindowsDividerDraggedLeavesTheLineBeingReadAtTheTop() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<3000)
        _ = try await console.settled()
        console.find(1500)
        let top = try #require(try await topSettled(console))
        for step in 1...50 {
            console.leave(beside: CGFloat(step * 4))
            try await Task.sleep(for: .milliseconds(40))
        }
        let now = try await topSettled(console)
        #expect(now == top)
    }

    @Test func aGameClearedAsASearchScrollsIsAtItsNewestLine() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(6000)
        _ = try await console.settled()
        console.find(2)
        try await Task.sleep(for: .milliseconds(20))
        console.clear()
        try await Task.sleep(for: .milliseconds(20))
        console.unevenLines(200)
        #expect(try await console.belowTheView() < 24)
        #expect(console.following)
    }

    // A few points that wrap no line elsewhere: the line's top is above the view, and stays there
    @Test func aWidthThatWrapsNothingElsewhereMovesNothing() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(3000)
        let view = try await console.settled()
        console.find(1500)
        _ = try #require(try await topSettled(console), "nothing at the top")
        view.contentOffset.y += 7
        _ = try await topSettled(console)
        let offset = view.contentOffset.y
        console.leave(beside: 1)
        _ = try await topSettled(console)
        #expect(abs(view.contentOffset.y - offset) < 1, "moved by \(view.contentOffset.y - offset)")
    }

    @Test func aGameLeftAsASearchScrollsIsAtTheLineFound() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(6000)
        _ = try await console.settled()
        console.find(2000)
        try await Task.sleep(for: .milliseconds(20))
        try await console.show(false)
        try await console.show(true)
        let top = try #require(try await topSettled(console), "nothing at the top")
        #expect(top <= 2000 && 2000 < top + 40, "\(top) is at the top")
    }

    // The older lines are drawn as the player gets near them, above those being read
    @Test func aPlayerWhoScrollsBackInALongGameStaysWhereTheyScrolledTo() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<3000)
        let newest = try #require(try await topSettled(console))
        try await console.scrollUp(by: 400)
        let below = try await console.belowTheView()
        #expect(abs(below - 400) < 2, "\(below) pt from the end")
        let top = try #require(console.top)
        #expect((newest - 20..<newest).contains(top), "line \(top), and \(newest) before")
        console.fight(3000..<3010)
        #expect(try await topSettled(console) == top)
        #expect(console.unseen == 10)
    }

    // In a fight the line pressed would otherwise be gone before its menu opens
    @Test(arguments: [false, true]) func theTextHoldsStillUnderAFingerAndWhatItOpens(caret: Bool) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        if caret { console.giveTheTextTheCaret() }
        console.fight(0..<10_000)
        let top = try #require(try await topSettled(console))
        try await console.touch(true)
        console.fight(10_000..<10_100)
        #expect(try await topSettled(console) == top, "under the finger")
        try await console.cover(true)
        try await console.touch(false)
        console.fight(10_100..<10_200)
        #expect(try await topSettled(console) == top, "under the menu")
        #expect(console.following)
        try await console.cover(false)
        try await until("the newest line is not gone to") { (console.top ?? 0) > top + 150 }
        let below = try await console.belowTheView()
        #expect(abs(below) < 1, "\(below) pt from the end")
    }

    @Test func onlyAStandstillIsNoTimeToAct() {
        #expect(timeToAct(in: .milliseconds(55), ran: .milliseconds(2)) == .milliseconds(55))
        #expect(timeToAct(in: .seconds(38), ran: .milliseconds(10)) < .seconds(1))
        #expect(timeToAct(in: .seconds(38), ran: .seconds(37)) > .seconds(37))
    }

    // As a hint's page, or a script's, may open by itself
    @Test(arguments: [false, true]) func aPageThatOpensUnderAFingerLeavesNoTextHeld(atOnce: Bool) async throws {
        let console = try await HostedConsole(inPages: true)
        defer { console.close() }
        console.fight(0..<1000)
        let top = try #require(try await topSettled(console))
        try await console.touch(true)
        console.fight(1000..<1040)
        #expect(try await topSettled(console) == top, "under the finger")
        if atOnce {
            try await console.pageOpensAndCloses()
        } else {
            try await console.page(true)
        }
        console.fight(1040..<1060)
        if !atOnce { try await console.page(false) }
        try await until("the newest line is not gone to") { (console.top ?? 0) > top + 50 }
        let below = try await console.belowTheView()
        #expect(abs(below) < 1, "\(below) pt from the end")
    }

    @Test func theLinesThatComeAsAFingerLandsAreNotShownUnderIt() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<1000)
        let top = try #require(try await topSettled(console))
        // Before the view has drawn them
        console.fight(1000..<1040)
        try await console.touch(true)
        #expect(try await topSettled(console) == top)
        try await console.touch(false)
        try await until("the newest line is not gone to") { (console.top ?? 0) > top + 30 }
    }

    @Test(arguments: [false, true]) func theLinesThatCameUnderAFingerAreNewOnceItScrolls(caret: Bool) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        if caret { console.giveTheTextTheCaret() }
        console.fight(0..<1000)
        _ = try await console.settled()
        try await console.touch(true)
        console.fight(1000..<1040)
        try await console.scrollUp(by: 400)
        _ = try await console.settled()
        #expect(console.unseen == 40)
        #expect(!console.following)
    }

    @Test func aSelectedLineDeletedUnderAFingerLeavesTheSelection() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.write("half a line")
        try await console.shown()
        let last = Int64(console.linesAdded)
        console.selection = LineSelection(last - 1, last)
        try await console.touch(true)
        console.write("")
        try await console.shown()
        console.fight(0..<5)
        try await console.touch(false)
        // For the text to go on
        try await Task.sleep(for: .milliseconds(500))
        #expect(console.selection == LineSelection(last - 1, last - 1))
    }

    @Test func thePinchOfTheTextKeepsTheNewestLineInView() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<1000)
        _ = try await console.settled()
        try await console.touch(true)
        // A second finger ends the first's hold
        try await console.touch(false)
        console.enlargeText()
        let below = try await console.belowTheView()
        #expect(abs(below) < 1, "\(below) pt from the end")
    }

    @Test func aTouchOfTheTextIsOneFingerUntilItLiftsOrAnotherLands() {
        let watch = ConsoleTouch.Recognizer()
        var told: [Bool] = []
        watch.onTouch = { told.append($0) }
        let (first, second) = (UITouch(), UITouch())
        watch.touchesBegan([first], with: UIEvent())
        watch.touchesEnded([first], with: UIEvent())
        #expect(told == [true, false], "a finger that lifts")
        watch.touchesBegan([first], with: UIEvent())
        watch.touchesBegan([second], with: UIEvent())
        #expect(told == [true, false, true, false], "a pinch")
        watch.touchesEnded([first], with: UIEvent())
        watch.touchesEnded([second], with: UIEvent())
        watch.touchesBegan([first, second], with: UIEvent())
        #expect(told == [true, false, true, false], "two fingers at once")
    }

    // The largest text the setting takes, too
    @Test(arguments: [14, 32]) func theOldestLinesGoWithoutMovingThoseBeingRead(points: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.setText(points: points)
        console.fight(0..<10_000)
        _ = try await console.settled()
        try await console.scrollUp(by: 400)
        let top = try #require(try await topSettled(console))
        let first = try #require(console.firstKept)
        console.fight(10_000..<10_200)
        #expect(try await topSettled(console) == top)
        #expect(try #require(console.firstKept) > first, "none have gone")
    }

    // A low view, so that the lines that go at once are more than it draws above what shows
    @Test func theOldestLinesGoAsTheNextComeWithoutMovingSomeoneNearTheEnd() async throws {
        let console = try await HostedConsole(height: 500)
        defer { console.close() }
        console.fight(0..<10_040)
        _ = try await console.settled()
        try await console.scrollUp(by: 400)
        let top = try #require(try await topSettled(console))
        let first = try #require(console.firstKept)
        for number in 10_040..<10_160 {
            console.fight(number..<number + 1)
            if number % 5 == 0 { try await console.shown() }
        }
        #expect(try await topSettled(console) == top)
        #expect(!console.following)
        #expect(try #require(console.firstKept) >= first + 100, "too few have gone")
    }

    // The text is then much shorter than how far down it was scrolled
    @Test func aSmallerTextLeavesSomeoneNearTheEndOfAShortGameThere() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<150)
        _ = try await console.settled()
        // Further than the lines of twice as many that then fit in the view
        try await console.scrollUp(by: 2_700)
        let top = try #require(try await topSettled(console))
        console.halveText()
        let now = try await topSettled(console)
        #expect(now == top)
        #expect(!console.following)
        #expect(try await console.belowTheView() > 100)
        try await console.scrollToStart()
        let start = try await topSettled(console)
        #expect(start == console.firstKept)
        let offset = try await console.settled().contentOffset.y
        #expect(offset < 1)
    }

    @Test func theOldestLinesGoWithoutMovingAMatch() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<10_000)
        _ = try await console.settled()
        console.find(9_000)
        let top = try #require(try await topSettled(console))
        for start in [10_000, 10_200, 10_400] {
            console.fight(start..<start + 200)
            #expect(try await topSettled(console) == top)
        }
        // Lines never drawn come from below
        var last = top
        for _ in 0..<5 {
            try await console.scrollUp(by: -300)
            let next = try #require(try await topSettled(console))
            #expect((last..<last + 20).contains(next), "from line \(last) to \(next)")
            last = next
        }
    }

    @Test func theOldestLinesGoWithoutMovingAGameComeBackTo() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<10_000)
        _ = try await console.settled()
        console.find(9_000)
        _ = try await console.settled()
        try await console.show(false)
        try await console.show(true)
        let top = try #require(try await topSettled(console))
        #expect(abs(top - 9_000) < 40, "line \(top) at the top")
        for start in [10_000, 10_200, 10_400] {
            console.fight(start..<start + 200)
            #expect(try await topSettled(console) == top)
        }
    }

    // As when someone reads back through a long fight: the space of the lines gone does not stay empty above
    @Test func theSpaceOfTheOldestLinesGoesWithThem() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<10_000)
        _ = try await console.settled()
        try await console.scrollUp(by: 400)
        let top = try #require(try await topSettled(console))
        for start in stride(from: 10_000, to: 19_900, by: 1_100) {
            console.fight(start..<start + 1_100)
            _ = try await console.settled()
        }
        #expect(try await topSettled(console) == top)
        #expect(!console.following)
        let scroll = try await console.settled()
        let above = CGFloat(top - (try #require(console.firstKept)))
        #expect(above < 200, "\(above) lines are left above")
        #expect(scroll.contentOffset.y < above * 80 + 4 * scroll.bounds.height, "\(scroll.contentOffset.y) pt above")
    }

    // A screen at a time, as VoiceOver's three fingers do
    @Test(arguments: [(14, 500), (32, 150)])
    func theLinesAreReadUpToTheFirst(points: Int, lines: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.setText(points: points)
        console.fight(0..<lines)
        var top = try #require(try await topSettled(console))
        for _ in 0..<80 where top != console.firstKept {
            try await console.scrollUp(by: console.settled().bounds.height * 0.9)
            let next = try #require(try await topSettled(console))
            #expect((top - 30..<top).contains(next), "from line \(top) to \(next)")
            top = next
        }
        #expect(top == console.firstKept)
        #expect(try await console.settled().contentOffset.y < 1)
    }

    @Test(arguments: [0, 100])
    func theStartOfALongGameIsScrolledTo(under bar: CGFloat) async throws {
        let console = try await HostedConsole(bar: bar)
        defer { console.close() }
        console.fight(0..<3000)
        _ = try await console.settled()
        try await console.scrollToStart()
        #expect(try await topSettled(console) == console.firstKept)
        let scroll = try await console.settled()
        #expect(scroll.adjustedContentInset.top == bar)
        #expect(abs(scroll.contentOffset.y + bar) < 1, "at \(scroll.contentOffset.y)")
    }

    @Test func pagesUpInQuickSuccessionSkipNoLines() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        // More rows to a line further up
        console.fight(0..<900)
        try console.linkedLines(900..<1050)
        let last = try #require(try await console.pageUpToStart())
        let top = try #require(try await topSettled(console))
        #expect((last - 40...last).contains(top), "from line \(last) to \(top)")
    }

    private func topSettled(_ console: HostedConsole) async throws -> Int? {
        _ = try await console.settled()
        return console.top
    }

    // Each question waits for the engine on the main thread, but an answer missing has VoiceOver read a concealed link
    @Test func changedLinksAreAskedAboutAgainOnlyInView() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        // Of which about 40 are in view, and those of two screens above are drawn
        try console.linkedLines(1..<101)
        _ = try await console.settled()
        #expect((1..<101).allSatisfy { console.told($0) == "first" })
        try console.nameLinks(1..<101, "second")
        _ = try await console.settled()
        #expect(console.told(100) == "second")
        #expect((1..<101).count { console.told($0) == "second" } < 60)
        #expect(console.told(1) == "first")
    }
}

/// The console draws in the font chosen, and tells the game the columns that fit in it
@MainActor
@Suite(.serialized)
struct ConsoleFontPickedTests {
    @Test func aFontPickedDrawsTheConsoleAtOnceAndTellsTheGameTheColumnsThatFitInIt() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(1..<11)
        try await until("the game is told no size") { (console.screenSize?.width ?? 0) > 0 }
        let device = try #require(console.screenSize)
        let height = try await console.settled().contentSize.height

        console.choose(.ubuntuMono)
        // Half as wide as high, where the device's is three fifths
        try await until("no more columns fit") { (console.screenSize?.width ?? 0) > device.width * 11 / 10 }
        #expect(try await console.settled().contentSize.height < height)

        console.choose(.device)
        try await until("the device's font is not back") { console.screenSize == device }
    }
}

@MainActor
struct ConsoleLinkAskingTests {
    @Test func aLineOutOfViewAsksWhereVoiceOverCouldReadAnOldAnswer() {
        #expect(ConsoleLineView.asks(inView: false, voiceOver: true, last: ConsoleLink()))
        #expect(ConsoleLineView.asks(inView: false, voiceOver: false, last: nil))
        #expect(!ConsoleLineView.asks(inView: false, voiceOver: false, last: ConsoleLink()))
        #expect(ConsoleLineView.asks(inView: true, voiceOver: false, last: ConsoleLink()))
    }
}

/// What a console that keeps many lines draws as the game goes on
@MainActor
@Suite(.serialized)
struct ConsoleDrawingTests {
    /// How many lines are drawn as change is shown: the least of ten, as other suites' tests draw lines of theirs between
    private static func drawn(in console: HostedConsole, by change: () -> Void) async throws -> Int {
        var least = Int.max
        for _ in 0..<10 {
            let before = ConsoleRow.drawings
            change()
            try await console.shown()
            least = min(least, ConsoleRow.drawings - before)
        }
        return least
    }

    // In a fight a game sends some thirty lines a second, and 10,000 are kept: where each line drew those before it
    // again, the app stood still for as long as the fight went on
    @Test func aLineFromTheGameIsDrawnAlone() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<500)
        _ = try await console.settled()
        var next = 500
        let drawn = try await Self.drawn(in: console) {
            console.fight(next..<next + 1)
            console.status("health", "\(next)")
            next += 1
        }
        #expect((1..<10).contains(drawn), "\(drawn) lines drawn for one")
    }

    @Test func aStatusFromTheGameDrawsNoLine() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<500)
        _ = try await console.settled()
        var lag = 0
        let drawn = try await Self.drawn(in: console) {
            lag += 1
            console.status("lag", "\(lag)")
        }
        #expect(drawn == 0)
    }

    // A block goes through each of its lines when it is drawn
    @Test func aLineFromTheGameLeavesTheOtherBlocksAlone() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<500)
        try await console.scrollUp(by: 400)
        _ = try await console.settled()
        var next = 500
        var least = Int.max
        for _ in 0..<10 {
            let before = ConsoleBlock.drawings
            console.fight(next..<next + 1)
            console.colour(next)
            next += 1
            try await console.shown()
            least = min(least, ConsoleBlock.drawings - before)
        }
        #expect(least == 1)
    }
}

/// A blinking line pulses only while it is in view
@MainActor
struct ConsolePulseTests {
    @MainActor
    private final class Drawn {
        var times: [Int: Int] = [:]
    }

    @Test func aLineOutOfViewIsNotDrawnAgain() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let drawn = Drawn()
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        window.rootViewController = UIHostingController(
            rootView: ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<2) { line in
                        ConsolePulse { _ in
                            let _ = drawn.times[line, default: 0] += 1
                            Text(verbatim: "Line \(line)").frame(height: 1000, alignment: .top)
                        }
                    }
                }
            })
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        // The line below is drawn too until it is known to be out of view
        for _ in 0..<2 {
            drawn.times = [:]
            try await until("the line in view is not drawn again") { drawn.times[0, default: 0] >= 5 }
        }
        #expect(drawn.times[1, default: 0] == 0, "the line below it")
    }
}
