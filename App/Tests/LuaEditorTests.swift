import MudletCore
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

// The Lua field's text view, apart from its page: what typing, an Undo from elsewhere and a long line do to it
@MainActor
@Suite struct LuaEditorTests {
    private let model = LuaFieldModel()
    private let view: LuaEditorView

    init() {
        view = LuaEditorView(keys: LuaKeys(model: model))
        model.attach(view)
    }

    /// The text view typed in, not the one of the numbers
    private func field(_ view: UIView) -> UITextView? {
        if let text = view as? UITextView, text.isEditable { return text }
        return view.subviews.lazy.compactMap { field($0) }.first
    }

    private func texts(_ view: UIView) -> [UITextView] {
        (view as? UITextView).map { [$0] } ?? view.subviews.flatMap(texts)
    }

    @Test func returnIndentsWhereTheCursorIs() throws {
        view.show("if x then\nend")
        let text = try #require(field(view))
        var told: [String] = []
        view.onChange = { told.append($0) }
        #expect(!view.textView(text, shouldChangeTextIn: NSRange(location: 9, length: 0), replacementText: "\n"))
        #expect(view.code == "if x then\n  \nend")
        #expect(view.selection == NSRange(location: 12, length: 0))
        #expect(told.last == view.code)
    }

    @Test func returnBesideAnOldLineEndAddsALine() throws {
        view.show("a\rb")
        let text = try #require(field(view))
        text.selectedRange = NSRange(location: 1, length: 0)
        #expect(!view.textView(text, shouldChangeTextIn: text.selectedRange, replacementText: "\n"))
        #expect(view.code == "a\n\nb")
        #expect(view.selection.location == 2)
    }

    @Test func returnWithNothingToIndentIsTheTextViewsOwn() throws {
        view.show("x = 1")
        let text = try #require(field(view))
        #expect(view.textView(text, shouldChangeTextIn: NSRange(location: 5, length: 0), replacementText: "\n"))
    }

    // A Discard puts back a line's end the player deleted, which is not typed
    @Test func whatAnotherPartOfThePageChangesIsNotIndentedNorToldBack() {
        view.show("if x then  send('a')")
        var told = 0
        view.onChange = { _ in told += 1 }
        view.show("if x then\n  send('a')")
        #expect(view.code == "if x then\n  send('a')")
        #expect(told == 0)
    }

    // As a Discard and an Undo do on One page, with the field still up
    @Test func aCursorPastTheEndOfWhatTheCodeGoesBackToStartsOver() throws {
        view.show("send('a')")
        let text = try #require(field(view))
        text.selectedRange = NSRange(location: 9, length: 0)
        text.insertText("\nsend('b')")
        #expect(view.selection.location == 19)
        let sideways = try #require(text.superview as? UIScrollView)
        sideways.contentOffset.x = 40
        view.show("send('a')")
        #expect(sideways.contentOffset == .zero)
        #expect(view.code == "send('a')")
        #expect(view.selection == NSRange(location: 0, length: 0))
    }

    @Test func eachLineHasItsNumberAndALongOneIsNotWrapped() throws {
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        view.show((1...12).map { "x\($0)" }.joined(separator: "\n"))
        let height = view.fittingHeight
        let numbers = try #require(texts(view).first { !$0.isEditable })
        #expect(numbers.text.hasPrefix(" 1\n 2\n"))
        #expect(numbers.text.hasSuffix("11\n12"))
        #expect(numbers.accessibilityElementsHidden)
        view.show(view.code.replacingOccurrences(of: "x12", with: String(repeating: "long ", count: 100)))
        #expect(view.fittingHeight == height)
        view.layoutIfNeeded()
        let text = try #require(field(view))
        #expect(text.frame.width > 1000, "it scrolls sideways")
        // The last line is beside its number
        let last = text.caretRect(for: text.endOfDocument)
        let beside = numbers.caretRect(for: numbers.endOfDocument)
        #expect(abs(last.midY - beside.midY) < 1)
    }

    @Test func aKeyTypesOverWhatIsSelectedAndASnippetLeavesTheCursorInIt() throws {
        view.show("a b")
        let text = try #require(field(view))
        text.selectedRange = NSRange(location: 1, length: 1)
        model.type("=")
        #expect(view.code == "a=b")
        #expect(view.selection.location == 2)
        view.show("")
        model.type(snippet: "matches[|]")
        #expect(view.code == "matches[]")
        #expect(view.selection.location == 8)
    }

    @Test func indentMovesTheLinesSelectedDeeperAndKeepsThem() throws {
        view.show("if x then\na()\nb()\nend")
        let text = try #require(field(view))
        text.selectedRange = NSRange(location: 10, length: 7)
        model.indent()
        #expect(view.code == "if x then\n  a()\n  b()\nend")
        #expect(view.selection == NSRange(location: 10, length: 11))
    }

    @Test func aTabFarAlongALineDoesNotWrapIt() throws {
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        view.show(String(repeating: "x", count: 80) + "\t-- comment\nlast")
        view.layoutIfNeeded()
        let text = try #require(field(view))
        let numbers = try #require(texts(view).first { !$0.isEditable })
        #expect(
            abs(text.caretRect(for: text.endOfDocument).midY - numbers.caretRect(for: numbers.endOfDocument).midY) < 1)
    }

    @Test func whatTheSystemsFindReplacesIsTold() async throws {
        view.show("send('a')")
        let text = try #require(field(view))
        #expect(text.isFindInteractionEnabled)
        let key = try #require(text.keyCommands?.first { $0.input == "f" })
        #expect(key.modifierFlags == .command && key.wantsPriorityOverSystemBehavior)
        var told: [String] = []
        view.onChange = { told.append($0) }
        text.textStorage.replaceCharacters(in: NSRange(location: 6, length: 1), with: "b")
        try await Task.sleep(for: .milliseconds(100))
        #expect(told == ["send('b')"])
    }

    @Test func whatTheSystemsFindFindsIsScrolledTo() throws {
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        view.show(String(repeating: "x", count: 200) + "y")
        view.layoutIfNeeded()
        let text = try #require(field(view))
        let sideways = try #require(text.superview as? UIScrollView)
        #expect(sideways.contentOffset.x == 0)
        text.scrollRangeToVisible(NSRange(location: 200, length: 1))
        #expect(sideways.contentOffset.x > 1_000)
        text.scrollRangeToVisible(NSRange(location: 0, length: 1))
        #expect(sideways.contentOffset.x < 50)
    }

    // Each line's end asks the layout manager's delegate about the text
    @Test func aLongScriptIsLaidOutAtOnce() throws {
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        let started = ContinuousClock.now
        view.show(String(repeating: "\tsend('a line of a long script, as long as most')\n", count: 10_000))
        view.layoutIfNeeded()
        let took = ContinuousClock.now - started
        #expect(took < .seconds(10), "\(took)")
    }

    /// A window with page in it, for what only a field on the screen does; hidden, it is gone
    private func show(_ page: UIView) throws -> UIWindow {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        page.frame = window.bounds
        window.addSubview(page)
        window.makeKeyAndVisible()
        return window
    }

    /// Long enough for a scroll that should not come to have moved the page, as UIKit animates its own
    private static let stays = Duration.milliseconds(400)

    /// Waits for the scroll that brings `holds`, whose way there a slow Mac was seen half through after 100 ms
    private func until(_ what: Comment, _ holds: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(30)
        while !holds(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(holds(), what)
    }

    // Throwaway: what moves the page, and when
    @Test(arguments: ["at once", "settled", "at once", "settled", "no keyboard"], ["all", "range"])
    func probeWhatMovesThePage(_ when: String, _ how: String) async throws {
        let window = try show(view)
        defer { window.isHidden = true }
        view.show(String(repeating: "x", count: 200))
        view.layoutIfNeeded()
        let text = try #require(field(view))
        let sideways = try #require(text.superview as? UIScrollView)
        let start = ContinuousClock.now
        var stacks: Set<String> = []
        var heard: [String] = []
        let names: [Notification.Name] = [
            UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification,
        ]
        let tokens = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { heard.append("\(name.rawValue) \(ContinuousClock.now - start)") }
            }
        }
        defer { tokens.forEach(NotificationCenter.default.removeObserver) }
        let watch = sideways.observe(\.contentOffset) { _, _ in
            MainActor.assumeIsolated {
                let calls = Thread.callStackSymbols.dropFirst(4).prefix(26)
                    .map { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).joined(separator: " ") }
                let stack = calls.joined(separator: " < ")
                if stacks.insert(stack).inserted {
                    print("PROBE \(when) \(how) moved to \(sideways.contentOffset.x) at \(ContinuousClock.now - start) by \(stack)")
                }
            }
        }
        defer { watch.invalidate() }
        if when == "no keyboard" { text.inputView = UIView() }
        #expect(text.becomeFirstResponder())
        text.selectedRange = NSRange(location: 2, length: 0)
        try await Task.sleep(for: when == "settled" ? .seconds(3) : .milliseconds(100))
        print("PROBE \(when) \(how) selects at \(ContinuousClock.now - start)")
        if how == "all" { text.selectAll(nil) } else { text.selectedRange = NSRange(location: 0, length: 200) }
        var path: [Int] = []
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(50))
            path.append(Int(sideways.contentOffset.x))
        }
        print("PROBE \(when) \(how) path \(path) keyboard \(heard)")
    }

    @Test func selectAllLeavesThePageWhereItIs() async throws {
        let window = try show(view)
        defer { window.isHidden = true }
        view.show(String(repeating: "x", count: 200))
        view.layoutIfNeeded()
        let text = try #require(field(view))
        let sideways = try #require(text.superview as? UIScrollView)
        #expect(text.becomeFirstResponder())
        text.selectedRange = NSRange(location: 2, length: 0)
        try await Task.sleep(for: .milliseconds(100))
        text.selectAll(nil)
        try await Task.sleep(for: Self.stays)
        #expect(text.selectedRange.length == 200)
        #expect(sideways.contentOffset.x < 50)
        text.selectedRange = NSRange(location: 200, length: 0)
        try await until("a cursor that moves is followed") { sideways.contentOffset.x > 1_000 }
    }

    // Shift and Down, held to the last line, and Shift and Up past where the selection started
    @Test func theEndOfASelectionThatMovesIsFollowed() async throws {
        let window = try show(view)
        defer { window.isHidden = true }
        view.show(String(repeating: "x", count: 200))
        view.layoutIfNeeded()
        let text = try #require(field(view))
        let sideways = try #require(text.superview as? UIScrollView)
        #expect(text.becomeFirstResponder())
        text.selectedRange = NSRange(location: 0, length: 1)
        text.selectedRange = NSRange(location: 0, length: 200)
        try await until("the end that moved is followed") { sideways.contentOffset.x > 1_000 }
        text.selectedRange = NSRange(location: 190, length: 10)
        text.selectedRange = NSRange(location: 0, length: 190)
        try await until("the start is, once it is what moves") { sideways.contentOffset.x < 50 }
    }

    // One page's Discard is under the Lua, whose field may still have the focus
    @Test func codeThatGoesBackLeavesThePageWhereItIs() async throws {
        let page = UIScrollView()
        let window = try show(page)
        defer { window.isHidden = true }
        page.addSubview(view)
        func fit() {
            view.frame = CGRect(x: 0, y: 0, width: 300, height: view.fittingHeight)
            page.contentSize = view.frame.size
            view.layoutIfNeeded()
        }
        let code = String(repeating: "a()\n", count: 100)
        view.show(code + "b()\nc()")
        fit()
        let text = try #require(field(view))
        #expect(text.becomeFirstResponder())
        text.selectedRange = NSRange(location: text.text.utf16.count, length: 0)
        try await until("the cursor is followed") { page.contentOffset.y > 1_000 }
        view.show(code)
        fit()
        try await Task.sleep(for: Self.stays)
        #expect(page.contentOffset.y > 1_000)
        view.go(toLine: 1)
        try await until("a line asked for is gone to") { page.contentOffset.y < 50 }
    }

    // As a list's row is updated late while the player types on
    @Test func theCodeAsItWasAKeyEarlierIsNotPutBack() async throws {
        view.show("x =")
        let text = try #require(field(view))
        var page = view.code
        view.onChange = { page = $0 }
        text.selectedRange = NSRange(location: 3, length: 0)
        text.insertText(" ")
        view.follow("x =") { page }
        #expect(view.code == "x = ")
        try await Task.sleep(for: .milliseconds(100))
        #expect(view.code == "x = ")
        #expect(view.selection.location == 4)
        page = "y"
        view.follow(page) { page }
        try await Task.sleep(for: .milliseconds(100))
        #expect(view.code == "y", "another part of the page's change")
        #expect(view.selection.location == 0)
    }

    @Test(arguments: ["\u{0C}", "\u{2028}", "\u{2029}"])
    func whatLuaCountsNoLineForStartsNone(_ separator: String) throws {
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        view.show("a\(separator)b\n\rlast")
        view.layoutIfNeeded()
        let text = try #require(field(view))
        let numbers = try #require(texts(view).first { !$0.isEditable })
        #expect(numbers.text == "1\n2")
        #expect(
            abs(text.caretRect(for: text.endOfDocument).midY - numbers.caretRect(for: numbers.endOfDocument).midY) < 1)
    }

    // Wider than the 16,384 pixels one layer can draw
    @Test func aVeryLongLineIsDrawnToItsEnd() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        window.overrideUserInterfaceStyle = .light
        window.backgroundColor = .white
        view.frame = window.bounds
        window.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        view.show(String(repeating: "M", count: 2_000))
        view.layoutIfNeeded()
        let sideways = try #require(field(view)?.superview as? UIScrollView)
        #expect(sideways.contentSize.width * window.traitCollection.displayScale > 16_384)
        let end = sideways.contentSize.width - sideways.bounds.width
        for place in [0, end / 2, end] {
            sideways.contentOffset.x = place
            try await Task.sleep(for: .milliseconds(200))
            let dark = try darkPixels(in: window, CGRect(x: 100, y: 0, width: 100, height: 60))
            #expect(dark > 100, "at \(place) of \(end)")
        }
    }

    private func darkPixels(in window: UIWindow, _ part: CGRect) throws -> Int {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let drawn = UIGraphicsImageRenderer(bounds: part, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let image = try #require(drawn.cgImage)
        let context = try #require(
            CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<image.width * image.height).count { pixels[$0] < 100 }
    }

    // Of no height, the keyboard covers it
    @Test func theKeysOverTheKeyboardHaveRoomForARow() throws {
        let bar = try #require(field(view)?.inputAccessoryView)
        #expect((44...100).contains(bar.intrinsicContentSize.height))
        #expect(bar.autoresizingMask.contains(.flexibleHeight))
    }

    @Test func aFunctionIsNotTypedWhereNoNameIs() {
        view.show("x = 1")
        model.complete(LuaFunction("sendAll", signature: ""))
        #expect(view.code == "x = 1")
    }

    @Test func aLineAskedForBeforeTheFieldIsMadeIsGoneToOnceItIs() {
        let model = LuaFieldModel()
        model.go(toLine: 2)
        view.show("a\nb")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        window.addSubview(view)
        model.attach(view)
        #expect(view.selection.location == 2)
    }
}
