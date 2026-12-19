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
/// With `caret`, desktop Mudlet's caret mode, a hardware keyboard's focus is on one line, the last at first, which
/// VoiceOver reads and a frame marks: Up and Down move it a line, Page Up and Page Down a screen, Control with Home or
/// End, or Command with an arrow, to the first or the last (`HardwareKeys.caretTarget`). A key that types goes to
/// `onCaretLeft`, for the input line, as does nil when there is no line or the focus went elsewhere, where it stays.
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
    @State private var pinchFrom: Int?
    @State private var consoleSize = CGSize.zero
    @State private var scroll = ScrollPosition()
    @State private var wheel = ConsoleWheel()
    @State private var wheelRoom: WheelRoom?
    // The caret's line by its id; nil for the last, as lines come
    @State private var caretAt: Int?
    @FocusState private var caretFocused: Bool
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
            .onKeyPress(phases: [.down, .repeat]) { press in caretKey(press, proxy) }
            .onChange(of: caret, initial: true) { startCaret(proxy) }
            .onChange(of: caretFocused) { wasFocused, focused in
                guard caret, wasFocused, !focused else { return }
                // A frame on: the focus may only be passing, as the caret's line scrolls in
                Task {
                    await Task.yield()
                    if caret && !caretFocused { onCaretLeft(nil) }
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // Text that fits the view is all at the bottom, wherever the offset puts it: on a short console the
                // offset read as scrolled back, and Jump to newest showed over text all in view
                geometry.contentSize.height <= geometry.visibleRect.height
                    || geometry.visibleRect.maxY >= geometry.contentSize.height - Self.bottomSlack
            } action: { _, bottom in
                atBottom = bottom
                if bottom { unseen = 0 }
            }
            .onChange(of: jumpRequests) { jumpToNewest(proxy) }
            .onChange(of: searchSteps) {
                if let searchFound { proxy.scrollTo(searchFound, anchor: .center) }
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
                if atBottom {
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
                        // The caret's own, while it has the keys
                        .keyboardShortcut(caret ? nil : KeyboardShortcut(.downArrow, modifiers: .command))
                    }
                }
            }
        }
    }

    private func lineView(_ line: ConsoleLine, blinkText: Bool) -> some View {
        ConsoleLineView(
            line: line, colors: colors, links: game.links, timeStamps: game.timeStampsShown, blinkText: blinkText,
            actions: lineActions
        )
        .overlay {
            if caret && line.id == caretLine {
                Rectangle().stroke(Color(colors.foreground), lineWidth: 2)
            }
        }
        .accessibilityFocused($readLine, equals: line.id)
    }

    /// The lines the caret moves over, by id, the line still being written last
    private var caretLines: [Int] {
        game.lines.map(\.id) + (game.tailLine.map { [$0.id] } ?? [])
    }

    /// The caret's line, the last while it has not moved, or one the oldest dropped
    private var caretLine: Int? {
        caretAt.flatMap { at in caretLines.contains(at) ? at : nil } ?? caretLines.last
    }

    private func startCaret(_ proxy: ScrollViewProxy) {
        caretAt = nil
        guard caret else {
            readLine = nil
            return
        }
        // No line to read: the input line keeps the keys
        guard let last = caretLines.last else {
            onCaretLeft(nil)
            return
        }
        caretFocused = true
        moveCaret(to: last, proxy)
    }

    private func moveCaret(to line: Int, _ proxy: ScrollViewProxy) {
        caretAt = line
        proxy.scrollTo(line)
        readLine = line
    }

    private func caretKey(_ press: KeyPress, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        guard caret else { return .ignored }
        let held = HardwareKeys.Held(press.modifiers)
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
                    step, held: held, from: from, page: max((screen?.rows ?? 2) - 1, 1), last: lines.count - 1)
            else { return .ignored }
            moveCaret(
                to: lines[HardwareKeys.caretStop(from: from, to: to, last: lines.count - 1) { _ in false }], proxy)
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
        scrollToNewest(proxy)
        unseen = 0
    }

    private func scrollToNewest(_ proxy: ScrollViewProxy) {
        if let last = game.tailLine?.id ?? game.lines.last?.id {
            proxy.scrollTo(last, anchor: .bottom)
        }
    }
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
