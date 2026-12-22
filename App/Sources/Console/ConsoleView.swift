import MudletCore
import SwiftUI

/// The main console: the game's lines, then the line still being written, in their colours on the console's own
/// background (`ConsoleColors.of` status `consoleColors`), each a `ConsoleLineView`. It follows the newest line until
/// the player scrolls back; then a button counts the lines that came since and jumps to the newest (⌘↓), as does each
/// of jumpRequests, which the input line's ⌘↓ makes. Each of searchSteps scrolls to the line searchFound.
///
/// The text is the "Text size" setting (`AppSetting.textSize`), scaled by Dynamic Type; a two-finger pinch changes
/// the setting, as Android's `pinchToZoom` does. The engine is told the columns and rows that fit
/// (`setScreenSize`, which a game that asks hears as NAWS) once they have held for a moment.
///
/// With `caret`, desktop Mudlet's caret mode, a hardware keyboard's focus is on one line, the last until it moves,
/// which VoiceOver reads and a frame marks: Up and Down move it a line, Page Up and Page Down a screen less a line,
/// Control with Home or End, or Command with Up or Down, to the first or the last (`HardwareKeys.caretTarget`); Return
/// opens the line's menu.
/// `onCaretLeft` gets a key that types, which goes to the input line; an empty string for Esc, as Android's Back, or
/// for a device that gives the text no keyboard focus; and nil when there is no line or the focus went elsewhere, where
/// it stays.
struct ConsoleView: View {
    let game: GameSession
    @Binding var atBottom: Bool
    var jumpRequests = 0
    var searchFound: Int?
    var searchSteps = 0
    /// Where the movement pad is over the text, which the jump to the newest keeps clear of
    var padOverText: PxRect?
    /// What a line's menu does beyond copying and sharing
    var lineActions = ConsoleLineActions()
    var caret = false
    var onCaretLeft: (_ typed: String?) -> Void = { _ in }

    @Environment(AppEngine.self) private var appEngine
    // A hundred, so the scale keeps its fraction
    @ScaledMetric(relativeTo: .body) private var dynamicTypePercent: CGFloat = 100
    @State private var unseen = 0
    // Whether new text is followed, which only the player's own scrolls end; the view's geometry alone would read a
    // batch of lines laid out before the scroll to them as a scroll back
    @State private var following = true
    @State private var playerScrolling = false
    @State private var pinchFrom: Int?
    @State private var consoleSize = CGSize.zero
    @State private var scroll = ScrollPosition()
    @State private var wholeLines = KeptWholeLines()
    @State private var probeEnd: TextEnd?
    @State private var wheel = ConsoleWheel()
    @State private var wheelRoom: WheelRoom?
    // The caret's line by its id once it moves; nil for the last, which new lines carry it to
    @State private var caretAt: Int?
    @FocusState private var caretFocused: Bool
    // The caret's line's menu, which Enter opens; leaving, once one of its items takes the player elsewhere
    @State private var caretMenu = false
    @State private var caretMenuLeaves = false
    @AccessibilityFocusState private var readLine: Int?

    private static let sidePadding: CGFloat = 16
    // How near the bottom still counts as at it, and following new text
    private static let bottomSlack: CGFloat = 24
    // The keyboard and a pinch resize the console in many small steps: only where it comes to rest goes to the game
    private static let screenSizeSettle = Duration.milliseconds(200)

    var body: some View {
        ScrollViewReader { proxy in
            let blinkText = game.blinkText
            ScrollView {
                Group {
                    if FollowProbe.variant == 0 {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(game.lines) { line in
                                lineView(line, blinkText: blinkText)
                                    .id(line.id)
                            }
                            if let tail = game.tailLine {
                                lineView(tail, blinkText: blinkText)
                                    .id(tail.id)
                            }
                        }
                    } else {
                        let whole = wholeFrom
                        VStack(alignment: .leading, spacing: 0) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(game.lines[..<whole]) { line in
                                    lineView(line, blinkText: blinkText)
                                        .id(line.id)
                                }
                            }
                            ForEach(game.lines[whole...]) { line in
                                lineView(line, blinkText: blinkText)
                                    .id(line.id)
                            }
                            if let tail = game.tailLine {
                                lineView(tail, blinkText: blinkText)
                                    .id(tail.id)
                            }
                        }
                    }
                }
                .font(.system(size: points, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Self.sidePadding / 2)
            }
            // Behind the console and out to the screen's sides: the ShapeStyle background would run under the bars too,
            // which keep the system's colours
            .background { Color(colors.background).ignoresSafeArea(edges: .horizontal) }
            .defaultScrollAnchor(.bottom)
            .scrollPosition($scroll)
            .onScrollGeometryChange(for: WheelRoom.self) {
                WheelRoom($0)
            } action: { _, room in
                wheelRoom = room
            }
            .gesture(ConsoleWheelScroll { notches, shift, control in turned(notches, shift: shift, control: control) })
            .focusable(caret)
            .focused($caretFocused)
            .onKeyPress(phases: [.down, .repeat, .up]) { press in caretKey(press, proxy) }
            .onChange(of: caret, initial: true) { startCaret(proxy) }
            // The focus asked for once the console is focusable, after the update that made it so. Without Full
            // Keyboard Access an iPhone gives keyboard focus to a text field only, never to a view: the keys, which
            // would reach nothing here, go back to the input line. A task of the caret's, so one that ends is
            // cancelled, rather than one that would read the caret as it was.
            .task(id: caret) {
                guard caret, !caretLines.isEmpty else { return }
                caretFocused = true
                guard (try? await Task.sleep(for: .milliseconds(250))) != nil, !caretFocused else { return }
                onCaretLeft("")
            }
            .onChange(of: caretLine) {
                caretMenu = false
                guard caret, let caretLine else { return }
                // The last line is followed as new ones come; a line above it stays in view
                following = caretAt == nil
                follow(caretLine, proxy)
            }
            .onChange(of: caretFocused) { wasFocused, focused in
                // The line's menu takes the focus while it shows
                if caret && wasFocused && !focused && !caretMenu { onCaretLeft(nil) }
            }
            .task(id: caretMenu) {
                guard !caretMenu, caret, !caretMenuLeaves else { return }
                caretFocused = true
                // A popover still going away may keep the focus from the console: asked again once it has gone
                guard (try? await Task.sleep(for: .milliseconds(400))) != nil, !caretFocused else { return }
                caretFocused = true
            }
            // With the text's height and the view's end, so each change that leaves a followed view short of the end,
            // a scroll that landed short among them, scrolls it again
            .onScrollGeometryChange(for: TextEnd.self) {
                let end = TextEnd(
                    atBottom: Self.atBottom($0), height: $0.contentSize.height, shownTo: $0.visibleRect.maxY.rounded())
                FollowProbe.note("seen \(end.atBottom) h=\(Int(end.height)) to=\(Int(end.shownTo))")
                return end
            } action: { _, end in
                FollowProbe.note(
                    "told \(end.atBottom) h=\(Int(end.height)) to=\(Int(end.shownTo)) f=\(following) p=\(playerScrolling)"
                )
                probeEnd = end
                // A drag from the bottom is still within its slack at first: the player's scroll decides once it ends
                guard !playerScrolling else { return }
                if end.atBottom {
                    following = true
                } else if following {
                    // New lines, a keyboard or a pinch moved the bottom: still followed
                    scrollToNewest(proxy)
                }
            }
            .task(id: ProbeStep(lines: game.linesAdded, end: probeEnd)) {
                guard FollowProbe.scroll == .settled else { return }
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil, following, !playerScrolling,
                    probeEnd?.atBottom == false
                else { return }
                FollowProbe.note("settle")
                scrollNow(proxy)
            }
            .onScrollPhaseChange { old, new, context in
                FollowProbe.note("phase \(old) \(new) f=\(following)")
                // A touch's, VoiceOver's or a keyboard's scroll, which animate, as the app's own scrolls do not
                let moving: [ScrollPhase] = [.interacting, .decelerating, .animating]
                if moving.contains(new) && !moving.contains(old) {
                    playerScrolling = true
                    following = false
                } else if new == .idle && playerScrolling {
                    playerScrolling = false
                    following = Self.atBottom(context.geometry)
                    if following { scrollToNewest(proxy) }
                }
            }
            .onChange(of: following, initial: true) {
                atBottom = following
                if following { unseen = 0 }
            }
            .onChange(of: jumpRequests) { jumpToNewest(proxy) }
            .onChange(of: searchSteps) {
                guard let searchFound else { return }
                following = false
                proxy.scrollTo(searchFound, anchor: .center)
            }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                consoleSize = $0
            }
            .task(id: screen) {
                try? await Task.sleep(for: Self.screenSizeSettle)
                guard !Task.isCancelled, let screen else { return }
                game.engine.setScreenSize(columns: screen.columns, rows: screen.rows)
            }
            .simultaneousGesture(pinch)
            .environment(
                \.openURL,
                OpenURLAction { url in
                    MainActor.assumeIsolated {
                        guard let link = ConsoleRendering.linkID(url) else { return .systemAction }
                        game.links.follow(link, item: nil)
                        return .handled
                    }
                }
            )
            // By the lines added, not those kept: once the oldest are dropped as new ones come, the count kept stays
            .onChange(of: game.linesAdded) { old, new in
                if following {
                    scrollToNewest(proxy)
                } else {
                    unseen += max(new - old, 0)
                }
            }
            .overlay {
                if !atBottom {
                    JumpPlace(clearOf: padOverText) {
                        Button {
                            jumpToNewest(proxy)
                        } label: {
                            Label {
                                unseen > 0 ? Text(.gameJumpToNewestCount(unseen)) : Text(.gameJumpToNewest)
                            } icon: {
                                Image(systemName: "arrow.down")
                            }
                        }
                        .buttonStyle(SeeThroughButtonStyle())
                        // ⌘↓ moves the caret to the last line while it has the keys
                        .keyboardShortcut(caret ? nil : KeyboardShortcut(.downArrow, modifiers: .command))
                    }
                }
            }
        }
    }

    /// Where the lines laid out whole start among the game's
    private var wholeFrom: Int {
        wholeLines.lines.update(added: game.linesAdded, following: following)
        return wholeLines.lines.start(in: game.lines.lazy.map(\.id))
    }

    private func lineView(_ line: ConsoleLine, blinkText: Bool) -> some View {
        ConsoleLineView(
            line: line, colors: colors, links: game.links, timeStamps: game.timeStampsShown, blinkText: blinkText,
            actions: lineActions
        )
        .overlay {
            if caret && line.id == caretLine {
                Rectangle().stroke(Color(colors.foreground), lineWidth: 2)
                    .popover(isPresented: $caretMenu) {
                        VStack(alignment: .leading, spacing: 12) {
                            ConsoleLineMenu.Items(text: line.text, actions: lineActions) { leaving in
                                caretMenuLeaves = leaving
                                caretMenu = false
                                if leaving { onCaretLeft(nil) }
                            }
                        }
                        .padding()
                        .presentationCompactAdaptation(.popover)
                    }
            }
        }
        .accessibilityFocused($readLine, equals: line.id)
    }

    /// The caret's line's text
    private var caretLineText: String? {
        guard let id = caretLine else { return nil }
        if let tail = game.tailLine, tail.id == id { return tail.text }
        return game.lines.last { $0.id == id }?.text
    }

    /// The lines the caret moves over, by id, the line still being written last
    private var caretLines: [Int] {
        game.lines.map(\.id) + (game.tailLine.map { [$0.id] } ?? [])
    }

    /// The caret's line: the last while it has not moved, and once its own is dropped the next one kept after it, the
    /// oldest when the buffer's top goes
    private var caretLine: Int? {
        let lines = caretLines
        return caretAt.flatMap { at in lines.first { $0 >= at } } ?? lines.last
    }

    private func startCaret(_ proxy: ScrollViewProxy) {
        caretAt = nil
        caretMenu = false
        guard caret else {
            readLine = nil
            return
        }
        // No line to read: the input line keeps the keys
        guard let last = caretLines.last else {
            onCaretLeft(nil)
            return
        }
        follow(last, proxy)
    }

    private func follow(_ line: Int, _ proxy: ScrollViewProxy) {
        proxy.scrollTo(line)
        readLine = line
    }

    private func caretKey(_ press: KeyPress, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        guard caret else { return .ignored }
        let held = HardwareKeys.Held(press.modifiers)
        if HardwareKeys.opensCaretLineMenu(held, press.characters) {
            // On the key's release, as on Android: a menu opened on its press would take the release as a choice
            if press.phase == .up, let line = caretLineText, ConsoleLineMenu.offered(for: line) {
                caretMenuLeaves = false
                caretMenu = true
            }
            return .handled
        }
        guard press.phase != .up else { return .ignored }
        let step: HardwareKeys.CaretStep? =
            switch press.key {
            case .upArrow: .up
            case .downArrow: .down
            case .pageUp: .pageUp
            case .pageDown: .pageDown
            case .home: .home
            case .end: .end
            default: nil
            }
        if let step {
            let lines = caretLines
            guard let line = caretLine, let from = lines.firstIndex(of: line),
                let to = HardwareKeys.caretTarget(
                    step, held: held, from: from, page: (screen?.rows ?? 2) - 1, last: lines.count - 1)
            else { return .ignored }
            // The last line is followed rather than pinned: the line still being written has no id that orders it
            caretAt = to == lines.count - 1 ? nil : lines[to]
            return .handled
        }
        if press.key == .escape {
            onCaretLeft("")
            return .handled
        }
        guard press.phase == .down, HardwareKeys.typesFromCaret(held, press.characters) else { return .ignored }
        onCaretLeft(press.characters)
        return .handled
    }

    /// A mouse wheel's turn scrolls as far as desktop's console does, a row's height for each of its rows
    private func turned(_ notches: Double, shift: Bool, control: Bool) {
        // Text shorter than the view sits at its bottom, where the offset's ends do not reach
        guard var room = wheelRoom, room.ends.lowerBound < room.ends.upperBound, let screen else { return }
        let rows = wheel.rows(notches: notches, shift: shift, control: control, screenRows: screen.rows)
        guard rows != 0 else { return }
        room.offset = ConsoleWheel.offset(
            room.offset, rows: rows, rowHeight: ConsoleMetrics.cell(points: points).height, within: room.ends)
        // Any turn up leaves the bottom, as on desktop, though a small text's rows fall within its slack: else new text
        // would scroll it back
        if rows < 0 {
            room.offset = max(min(room.offset, room.ends.upperBound - Self.bottomSlack - 1), room.ends.lowerBound)
        }
        following = room.offset >= room.ends.upperBound - Self.bottomSlack
        // Kept at once, as a quick turn's next notch may come before the scroll view reports where it went
        wheelRoom = room
        scroll.scrollTo(y: room.offset)
    }

    /// The console's own colours, where a run sets none; the screen around it keeps the system's, as on Android
    private var colors: ConsoleColors {
        ConsoleColors.of(game.statuses["consoleColors"])
    }

    /// The text's size in points: the setting's, at the default Dynamic Type size, scaled by the player's
    private var points: CGFloat {
        CGFloat(appEngine.settings[AppSetting.textSize]) * dynamicTypePercent / 100
    }

    /// The columns and rows that fit; nil before the console is laid out
    private var screen: StartSizes.Screen? {
        ConsoleMetrics.fit(consoleSize, sidePadding: Self.sidePadding, cell: ConsoleMetrics.cell(points: points))
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let from = pinchFrom ?? appEngine.settings[AppSetting.textSize]
                pinchFrom = from
                appEngine.settings[AppSetting.textSize] = ConsoleMetrics.pinched(
                    from: from, magnification: value.magnification)
            }
            .onEnded { _ in pinchFrom = nil }
    }

    private func jumpToNewest(_ proxy: ScrollViewProxy) {
        following = true
        scrollToNewest(proxy)
        unseen = 0
    }

    /// Whether the view shows the text's end. Text that fits the view is all at the bottom, wherever the offset puts
    /// it: on a short console the offset read as scrolled back, and Jump to newest showed over text all in view
    private static func atBottom(_ geometry: ScrollGeometry) -> Bool {
        geometry.contentSize.height <= geometry.visibleRect.height
            || geometry.visibleRect.maxY >= geometry.contentSize.height - bottomSlack
    }

    private func scrollToNewest(_ proxy: ScrollViewProxy) {
        switch FollowProbe.scroll {
        case .plain, .settled: scrollNow(proxy)
        case .still:
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { scrollNow(proxy) }
        case .later:
            scrollNow(proxy)
            Task { if following && !playerScrolling { scrollNow(proxy) } }
        }
    }

    private func scrollNow(_ proxy: ScrollViewProxy) {
        FollowProbe.note("scroll")
        if let last = game.tailLine?.id ?? game.lines.last?.id {
            proxy.scrollTo(last, anchor: .bottom)
        }
    }
}

/// PROBE, never merged: 0 is main's layout, else the lines of a whole batch
enum FollowProbe {
    nonisolated(unsafe) static var variant = {
        let variant = UserDefaults.standard.integer(forKey: "followVariant")
        if variant > 0 {
            WholeLines.batch = variant
            scroll = .still
        }
        return variant
    }()
    enum Scroll: String, CaseIterable { case plain, still, later, settled }
    nonisolated(unsafe) static var scroll = Scroll.plain
    nonisolated(unsafe) static var trace: [String] = []
    nonisolated(unsafe) static var start = Date.now
    static func note(_ line: String) {
        trace.append("\(Int(Date.now.timeIntervalSince(start) * 1000)) \(line)")
    }
}

private struct ProbeStep: Equatable {
    let lines: Int
    let end: TextEnd?
}

/// The console's `WholeLines`, in a class so that a layout can bring them up to date: as the view's state, they would be
/// one layout late, and a long game's first would lay out every line
@MainActor
private final class KeptWholeLines {
    var lines = WholeLines()
}

/// Whether a console's view shows its text's end, how tall its text is and how far down it shows
private struct TextEnd: Equatable {
    let atBottom: Bool
    let height: CGFloat
    let shownTo: CGFloat
}

/// The jump to the newest line, jump, where `JumpSpot` puts it in the console: its bottom end corner, or clear of the
/// movement pad over the text, clearOf, in the console's space from its left
private struct JumpPlace<Jump: View>: View {
    let clearOf: PxRect?
    @ViewBuilder let jump: Jump

    @Environment(\.layoutDirection) private var direction
    @State private var size = CGSize.zero

    private let margin = 16

    var body: some View {
        GeometryReader { geometry in
            let spot = JumpSpot.jumpSpot(
                area: Size(width: Int(geometry.size.width), height: Int(geometry.size.height)),
                jump: Size(width: Int(size.width.rounded(.up)), height: Int(size.height.rounded(.up))), margin: margin,
                ltr: direction == .leftToRight, clearOf: clearOf)
            jump
                .environment(\.layoutDirection, direction)
                .onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: {
                    size = $0
                }
                .offset(x: Double(spot.x), y: Double(spot.y))
        }
        // The spot is from the console's left, as the pad's place is, in a language written from the right too
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Where the console is scrolled to and how far it can go, which a wheel's turn moves within
private struct WheelRoom: Equatable {
    var offset: Double
    let ends: ClosedRange<Double>

    init(_ geometry: ScrollGeometry) {
        offset = geometry.contentOffset.y
        let top = -geometry.contentInsets.top
        let bottom = geometry.contentSize.height - geometry.containerSize.height + geometry.contentInsets.bottom
        ends = top...max(top, bottom)
    }
}
