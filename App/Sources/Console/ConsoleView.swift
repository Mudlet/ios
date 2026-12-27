import MudletCore
import SwiftUI

/// The main console: the game's lines, then the line still being written, in their colours on the console's own
/// background (`ConsoleColors.of` status `consoleColors`), each a `ConsoleLineView`. It follows the newest line until
/// the player scrolls back; then a button counts the lines that came since and jumps to the newest (⌘↓), as does each
/// of jumpRequests, which the input line's ⌘↓ makes. Each of searchSteps scrolls to the line searchFound, and each match
/// of searchQuery is marked, as desktop's search marks them.
///
/// The text is the "Text size" setting (`AppSetting.textSize`), scaled by Dynamic Type; a two-finger pinch changes the
/// setting, as Android's `pinchToZoom` does. Its font is the "Font" setting (`ConsoleFonts`). The engine is told the
/// columns and rows that fit (`setScreenSize`, which a game that asks hears as NAWS) once they have held for a moment.
///
/// With `caret`, desktop Mudlet's caret mode, a hardware keyboard's focus is on one line, the last until it moves,
/// which VoiceOver reads and a frame marks: Up and Down move it a line, Page Up and Page Down a screen less a line,
/// Control with Home or End, or Command with Up or Down, to the first or the last (`HardwareKeys.caretTarget`); Return
/// opens the line's menu.
///
/// A drag with a mouse's button held selects whole lines, as Android's `mouseSelect` does, scrolling at the console's
/// top and bottom; `place` keeps them, for `LineSelectionBar` to copy, until a click or a tap on the text.
///
/// `onCaretLeft` gets a key that types, which goes to the input line; an empty string for Esc, as Android's Back, or
/// for a device that gives the text no keyboard focus; and nil when there is no line or the focus went elsewhere, where
/// it stays.
struct ConsoleView: View {
    let game: GameSession
    /// Where the player is in the text, which outlives this view: one made for a player scrolled back returns there
    let place: ConsolePlace
    @Binding var atBottom: Bool
    var jumpRequests = 0
    var searchFound: Int?
    var searchSteps = 0
    /// What the search looks for while its bar shows
    var searchQuery = ""
    /// Where the movement pad is over the text, which the jump to the newest keeps clear of
    var padOverText: PxRect?
    /// What a line's menu does beyond copying and sharing
    var lineActions = ConsoleLineActions()
    var caret = false
    var onCaretLeft: (_ typed: String?) -> Void = { _ in }

    @Environment(AppEngine.self) private var appEngine
    @Environment(\.unsentLinks) private var unsentLinks
    @Environment(\.startSizes) private var startSizes
    // A hundred, so the scale keeps its fraction
    @ScaledMetric(relativeTo: .body) private var dynamicTypePercent: CGFloat = 100
    // Whether the view shows `place`: it opens at the newest line, which a player scrolled back is not at
    @State private var placed = false
    @State private var playerScrolling = false
    /// The line a search found, until the view shows it
    @State private var sought: Int?
    @State private var seeks = 0
    @State private var pinchFrom: Int?
    @State private var consoleSize = CGSize.zero
    @State private var scroll = ScrollPosition()
    @State private var laidOut = LaidOut()
    @State private var wheel = ConsoleWheel()
    @State private var wheelRoom: WheelRoom?
    // Whether a drag of the mouse selects lines, which has them say where they are, and those it has selected so far
    @State private var dragging = false
    @State private var dragged: LineSelection?
    @State private var drags = 0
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
    static let screenSizeSettle = Duration.milliseconds(200)
    static let space = "console"
    // Android's: how near an edge a drag scrolls, and by how much at most each 16 ms
    private static let edgeScrollZone: Float = 32
    private static let edgeScrollMost: Float = 12
    // How far towards an edge a drag goes before it scrolls: one along a line near the edge does not
    private static let edgeScrollSlop: CGFloat = 8

    static let way = UserDefaults.standard.string(forKey: "fightWay") ?? ""
    private var scrollsOnLine: Bool { !Self.way.contains("s") }

    var body: some View {
        list.onReceive(NotificationCenter.default.publisher(for: Notification.Name("probeBack"))) { _ in
            placed = true
            setFollowing(false)
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            let row = rows()
            ScrollView {
                let lines = game.lines
                let pages = laidOut.pages(of: lines.lazy.map(\.id), following: following)
                VStack(alignment: .leading, spacing: 0) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        pageViews(pages.older, of: lines, row: row)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        pageViews(pages.whole, of: lines, row: row)
                    }
                    LazyVStack(alignment: .leading, spacing: 0) {
                        pageViews(pages.newer, of: lines, row: row)
                    }
                    if let tail = game.tailLine {
                        row(tail)
                            .equatable()
                            .id(tail.id)
                    }
                }
                .consoleFace(ConsoleFace(font, points: points))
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
            .coordinateSpace(.named(Self.space))
            .gesture(
                ConsoleMouseDrag(width: consoleSize.width, onPress: { laidOut.pressedAt = scrolledTo }) {
                    from, to, state in
                    if state == .began {
                        laidOut.drag = MouseSelection(from: from, to: to, pressedAt: laidOut.pressedAt)
                        dragging = true
                        drags += 1
                    } else {
                        laidOut.drag?.to = to
                        laidOut.drag?.ended = state != .changed
                    }
                }
            )
            .task(id: drags) { await selectDragged() }
            // The lines a drag has selected so far are gone, and a new one may take the number of the line being
            // written: it selects nothing more until the button goes down again
            .onChange(of: game.clears) {
                laidOut.drag = nil
                laidOut.drawn = [:]
                dragged = nil
                caretAt = nil
                // Not leaveSought: the line at the top is gone
                if sought != nil { (sought, placed) = (nil, true) }
            }
            // A script deleted the line being written: the next line takes its number, not its place in the selection
            .onChange(of: lastNumber) { _, last in cutSelection(to: last) }
            .onChange(of: game.takenTail) { _, taken in
                if let taken { cutSelection(to: Int64(taken) - 1) }
            }
            // Before a line's links
            .highPriorityGesture(
                TapGesture().onEnded { place.selection = nil }, isEnabled: place.selection != nil && !dragging
            )
            .focusable(caret)
            .focused($caretFocused)
            .onKeyPress(phases: [.down, .repeat, .up]) { press in caretKey(press, proxy) }
            .onChange(of: caret, initial: true) { startCaret(proxy) }
            // The focus asked for once the console is focusable, after the update that made it so. Where it never comes,
            // the keys, which would reach nothing here, go back to the input line. A task of the caret's, so one that
            // ends is cancelled, rather than one that would read the caret as it was.
            .task(id: caret) {
                guard caret, !caretLines.isEmpty, await focusCaret() == false else { return }
                onCaretLeft("")
            }
            .onChange(of: caretLine) {
                caretMenu = false
                // A script deleted the caret's line and all after it: the ones that come are followed
                if let caretAt, game.lines.last.map({ $0.id < caretAt }) ?? true { self.caretAt = nil }
                guard caret, let caretLine else { return }
                leaveSought()
                // The last line is followed as new ones come; a line above it stays in view
                setFollowing(caretAt == nil)
                follow(caretLine, proxy)
            }
            .onChange(of: caretFocused) { wasFocused, focused in
                // The line's menu takes the focus while it shows
                if caret && wasFocused && !focused && !caretMenu { onCaretLeft(nil) }
            }
            .putAwayForAGame { caretMenu = false }
            .task(id: caretMenu) {
                guard !caretMenu, caret, !caretMenuLeaves else { return }
                _ = await focusCaret()
            }
            // With the text's height and the view's end, so each change that leaves a followed view short of the end,
            // a scroll that landed short among them, scrolls it again
            .onScrollGeometryChange(for: TextEnd.self) {
                TextEnd(
                    atBottom: Self.atBottom($0), height: $0.contentSize.height, shownTo: $0.visibleRect.maxY.rounded())
            } action: { _, end in
                laidOut.atBottom = end.atBottom
                // A drag from the bottom is still within its slack at first: the player's scroll decides once it ends
                guard !playerScrolling, placed || following else { return }
                if end.atBottom {
                    // A drag of the mouse, or a caret, that scrolls up is within the slack at first
                    if !dragging && (caretAt == nil || UserDefaults.standard.integer(forKey: "probeCaret") == 1) { setFollowing(true) }
                } else if following {
                    // New lines, a keyboard or a pinch moved the bottom: still followed
                    scrollToNewest(proxy)
                }
            }
            .onScrollPhaseChange { old, new, context in
                // A touch's, VoiceOver's or a keyboard's scroll, which animate, as the app's own scrolls do not
                let moving: [ScrollPhase] = [.interacting, .decelerating, .animating]
                // A finger that catches a scroll slowing down too
                if new == .interacting { leaveSought() }
                if moving.contains(new) && !moving.contains(old) {
                    playerScrolling = true
                    leaveSought()
                    placed = true
                    setFollowing(false)
                } else if new == .idle && playerScrolling {
                    playerScrolling = false
                    // A search as the scroll slowed down
                    guard sought == nil else { return }
                    setFollowing(Self.atBottom(context.geometry))
                    if following { scrollToNewest(proxy) }
                }
            }
            .onChange(of: following, initial: true) { was, following in
                atBottom = following
                // Now that the newest lines are laid out whole: those that came while scrolled back were not
                if following && !was { scrollToNewest(proxy) }
            }
            // A tenth of a line: a line taller than the view shows no more of itself than that
            .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.1) { ids in
                // None as the view goes, which leaves the place as it was
                guard let top = ids.min() else { return }
                laidOut.top = top
                laidOut.inView = Set(ids)
                if placed { place.shows(top: top, clears: game.clears) }
            }
            .task { await bringBack(proxy) }
            // The scroll that would say where it ended goes with the view
            .onDisappear {
                laidOut.caretScroll?.cancel()
                let seeking = sought != nil
                sought = nil
                guard playerScrolling else { return }
                playerScrolling = false
                if !seeking { setFollowing(laidOut.atBottom) }
            }
            .onChange(of: jumpRequests) { jumpToNewest(proxy) }
            .onChange(of: searchSteps) {
                guard let searchFound else { return }
                laidOut.caretScroll?.cancel()
                setFollowing(false)
                // Where to come back to, should the game be left before the view gets there
                placed = false
                place.shows(top: searchFound, clears: game.clears)
                sought = searchFound
                seeks += 1
            }
            .task(id: seeks) { await seek(proxy) }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                consoleSize = $0
            }
            .task(id: screen) {
                try? await Task.sleep(for: Self.screenSizeSettle)
                guard !Task.isCancelled, let screen else { return }
                game.engine.whenFree("screen") { [engine = game.engine] in
                    engine.setScreenSize(columns: screen.columns, rows: screen.rows)
                }
            }
            .task(id: startSizes.map { StartSizesMeasured(value: screen, window: $0.window) }) {
                try? await Task.sleep(for: Self.screenSizeSettle)
                guard !Task.isCancelled, let screen, let startSizes else { return }
                startSizes.keeper.keep(screen: screen, in: startSizes.window)
            }
            .simultaneousGesture(pinch)
            .modifier(ConsoleLinkTaps(place: place, links: game.links, unsentLinks: unsentLinks))
            // By the lines added, not those kept: once the oldest are dropped as new ones come, the count kept stays
            .onChange(of: game.linesAdded) {
                if following, scrollsOnLine { scrollToNewest(proxy) }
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

    private func mainLineViews(_ lines: ArraySlice<ConsoleLine>, blinkText: Bool, boxed: Int?) -> some View {
        ForEach(lines) { line in
            lineView(line, blinkText: blinkText, boxed: boxed)
                .id(line.id)
        }
    }

    /// boxed is the caret's line while the console has the keys
    private func lineView(_ line: ConsoleLine, blinkText: Bool, boxed: Int?) -> some View {
        ConsoleLineView(
            line: line, colors: colors, links: game.links, timeStamps: game.timeStampsShown ? .current : nil, blinkText: blinkText,
            searchQuery: searchQuery, actions: lineActions
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { selectionMark(line) }
        .accessibilityAddTraits(isSelected(line) ? .isSelected : [])
        .overlay {
            if line.id == boxed {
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

    /// The line's number in a selection: the line still being written has the one it takes once ended
    private func number(_ line: ConsoleLine) -> Int64 {
        Int64(line.id == game.tailLine?.id ? game.linesAdded : line.id)
    }

    private func isSelected(_ line: ConsoleLine) -> Bool {
        (dragged ?? place.selection)?.contains(number(line)) == true
    }

    /// A selected line's background, which while the mouse is dragged is behind each line, to say where it is: the
    /// lines' places as they scroll would cost every scroll
    @ViewBuilder private func selectionMark(_ line: ConsoleLine) -> some View {
        let selected = isSelected(line)
        if selected || dragging {
            let id = number(line)
            Color(colors.foreground).opacity(selected ? 0.3 : 0)
                .onGeometryChange(for: DrawnLine?.self) { [dragging] geometry in
                    guard dragging else { return nil }
                    let frame = geometry.frame(in: .named(Self.space))
                    return DrawnLine(Int(id), top: Int(frame.minY.rounded()), bottom: Int(frame.maxY.rounded()))
                } action: {
                    laidOut.drawn[id] = $0
                }
        }
    }

    static var probeAsOnMain = way == "main"
    static var probeAsPartOne = way == "fix"

    @ViewBuilder private func pageViews(
        _ pages: Range<Int>, of lines: [ConsoleLine], row: @escaping (ConsoleLine) -> ConsoleRow
    ) -> some View {
        if Self.probeAsOnMain || Self.probeAsPartOne {
            let ids = lines.lazy.map(\.id)
            let mine = lines[ids.place(of: pages.lowerBound * 10)..<ids.place(of: pages.upperBound * 10)]
            if Self.probeAsOnMain {
                let blinkText = game.blinkText
                let boxed = caret ? caretLine : nil
                mainLineViews(mine, blinkText: blinkText, boxed: boxed).scrollTargetLayout()
            } else {
                ForEach(mine) { line in row(line).equatable().id(line.id) }.scrollTargetLayout()
            }
        } else {
        ForEach(pages.lazy.map(LinePage.init(number:))) { page in
            ConsolePage(rows: lines[page.places(in: lines.lazy.map(\.id))].map(row))
                .equatable()
        }
        }
    }

    /// Makes a line's row. The game is read here and not in the function returned, which every row made calls: each would
    /// observe the game by itself, and a change of it would then cost as many updates as there are rows
    private func rows() -> (ConsoleLine) -> ConsoleRow {
        let (colors, links) = (self.colors, game.links)
        let (timeStamps, blinkText) = (game.timeStampsShown ? TimeZone.current : nil, game.blinkText)
        let (tail, linesAdded) = (game.tailLine?.id, game.linesAdded)
        let boxed = caret ? caretLine : nil
        let selection = dragged ?? place.selection
        let read = readLine
        let atCaret =
            boxed == nil
            ? nil
            : ConsoleRow.Caret(menu: $caretMenu) { leaving in
                caretMenuLeaves = leaving
                caretMenu = false
                if leaving { onCaretLeft(nil) }
            }
        return { [laidOut, dragging, searchQuery, lineActions, readLine = $readLine] line in
            // The line still being written has the number it takes once ended
            let number = Int64(line.id == tail ? linesAdded : line.id)
            return ConsoleRow(
                line: line, number: number, colors: colors, links: links, timeStamps: timeStamps, blinkText: blinkText,
                searchQuery: searchQuery, selected: selection?.contains(number) == true, tellsPlace: dragging,
                caret: line.id == boxed ? atCaret : nil, actions: lineActions, readLine: readLine,
                isRead: line.id == read
            ) {
                laidOut.drawn[number] = $0
            }
        }
    }

    /// The newest line's number, the line still being written counted
    private var lastNumber: Int64 { Int64(game.tailLine == nil ? game.linesAdded - 1 : game.linesAdded) }

    /// The number of the line at y down from the console's top, or of the nearest in view
    private func lineNumber(at y: CGFloat) -> Int64? {
        // A line scrolled away leaves the place it last had
        let drawn = laidOut.drawn.values.filter {
            laidOut.inView.contains($0.index) || (game.tailLine != nil && $0.index == game.linesAdded)
        }
        return LineSelection.lineUnder(Int(y.rounded()), drawn: drawn.sorted { $0.index < $1.index }).map { Int64($0) }
    }

    /// Keeps the selection, and the drag that makes one, to the lines up to last
    private func cutSelection(to last: Int64) {
        dragged = dragged?.cut(to: last)
        laidOut.drag = laidOut.drag?.cut(to: last, left: dragged)
        if let selection = place.selection { place.selection = selection.cut(to: last) }
    }

    private var scrolledTo: MouseSelection.ScrolledTo? {
        wheelRoom.map { MouseSelection.ScrolledTo(offset: $0.offset, first: game.lines.first?.id) }
    }

    /// Selects from the line a drag of the mouse began on to the one it is over, each 16 ms until the button is let go,
    /// as the text scrolls under a mouse held still near an edge
    private func selectDragged() async {
        guard dragging else { return }
        // A quick drag may be over before the lines have said where they are
        var waits = 10
        while let drag = laidOut.drag {
            if let anchor = drag.anchor ?? lineNumber(at: drag.began(at: scrolledTo)) {
                laidOut.drag?.anchor = anchor
                let scrolled = LineSelection.edgeScroll(
                    y: Float(drag.to), height: Float(consoleSize.height), edge: Self.edgeScrollZone,
                    most: Self.edgeScrollMost)
                let towards = scrolled < 0 ? drag.from - drag.to : drag.to - drag.from
                if scrolled != 0, towards > Self.edgeScrollSlop, !drag.ended { edgeScrolled(by: Double(scrolled)) }
                if let line = lineNumber(at: drag.to), dragged != LineSelection(anchor, line) {
                    dragged = LineSelection(anchor, line)
                }
                if drag.ended { break }
            } else if drag.ended {
                waits -= 1
                if waits == 0 { break }
            }
            // A drag that has begun since has a loop of its own
            guard (try? await Task.sleep(for: .milliseconds(16))) != nil else { return }
        }
        if let dragged { place.selection = dragged }
        dragged = nil
        laidOut.drag = nil
        laidOut.drawn = [:]
        dragging = false
        if laidOut.atBottom { setFollowing(true) }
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
        if let caretAt {
            let place = game.lines.lazy.map(\.id).place(of: caretAt)
            if place < game.lines.endIndex { return game.lines[place].id }
        }
        return game.tailLine?.id ?? game.lines.last?.id
    }

    /// Whether the console took the keyboard's focus, or nil once the task is cancelled or the line's menu, which takes
    /// it from the console, shows. Asked again until it does: a request made while a text field, or the menu's popover,
    /// is still giving the focus up is dropped.
    private func focusCaret() async -> Bool? {
        for _ in 0..<10 {
            caretFocused = true
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil, !caretMenu else { return nil }
            if caretFocused { return true }
        }
        return false
    }

    private func startCaret(_ proxy: ScrollViewProxy) {
        laidOut.caretScroll?.cancel()
        let wasAbove = caretAt != nil
        caretAt = nil
        caretMenu = false
        guard caret else {
            readLine = nil
            // A caret above the last line kept the view from following, near its end or not
            if wasAbove, UserDefaults.standard.integer(forKey: "probeCaret") != 2, placed, !playerScrolling, laidOut.atBottom { setFollowing(true) }
            return
        }
        // No line to read: the input line keeps the keys
        guard let last = caretLines.last else {
            onCaretLeft(nil)
            return
        }
        leaveSought()
        follow(last, proxy)
    }

    private func follow(_ line: Int, _ proxy: ScrollViewProxy) {
        laidOut.caretScroll?.cancel()
        scroll(to: line, anchor: nil, proxy)
        guard !laidOut.has(line) else {
            readLine = line
            return
        }
        laidOut.caretScroll = Task {
            // More than once, as bringBack
            for _ in 0..<20 {
                guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                scroll(to: line, anchor: nil, proxy)
                if line < 0 || laidOut.inView.contains(line) { break }
            }
            // VoiceOver's focus goes to no line that is not laid out
            readLine = line
        }
    }

    /// Scrolls to the line, or to its page where that is not laid out: its lines can be scrolled to only once it is
    private func scroll(to line: Int, anchor: UnitPoint?, _ proxy: ScrollViewProxy) {
        if laidOut.has(line) {
            proxy.scrollTo(line, anchor: anchor)
        } else {
            proxy.scrollTo(LinePage(of: line), anchor: anchor)
        }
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
            // The selection's Esc comes first, as without the caret
            if place.selection != nil {
                place.selection = nil
            } else {
                onCaretLeft("")
            }
            return .handled
        }
        guard press.phase == .down, HardwareKeys.typesFromCaret(held, press.characters) else { return .ignored }
        onCaretLeft(press.characters)
        return .handled
    }

    /// A mouse wheel's turn scrolls as far as desktop's console does, a row's height for each of its rows
    private func turned(_ notches: Double, shift: Bool, control: Bool) {
        // Text shorter than the view sits at its bottom, where the offset's ends do not reach
        guard let room = wheelRoom, room.ends.lowerBound < room.ends.upperBound, let screen else { return }
        let rows = wheel.rows(notches: notches, shift: shift, control: control, screenRows: screen.rows)
        guard rows != 0 else { return }
        var offset = ConsoleWheel.offset(
            room.offset, rows: rows, rowHeight: ConsoleMetrics.cell(font, points: points).height, within: room.ends)
        // Any scroll up leaves the bottom, as on desktop, though a small text's rows fall within its slack: else new
        // text would scroll it back
        if rows < 0 {
            offset = max(min(offset, room.ends.upperBound - Self.bottomSlack - 1), room.ends.lowerBound)
        }
        scrolled(room, to: offset, following: offset >= room.ends.upperBound - Self.bottomSlack)
    }

    /// The mouse, held near the console's top or bottom, scrolls down by the distance, or up by one below 0
    private func edgeScrolled(by distance: Double) {
        guard let room = wheelRoom, room.ends.lowerBound < room.ends.upperBound else { return }
        let offset = min(max(room.offset + distance, room.ends.lowerBound), room.ends.upperBound)
        // Not up, though the first steps are within the bottom's slack: new text would scroll it back. Down never ends
        // it, though lines that have come since are below
        scrolled(
            room, to: offset,
            following: distance > 0 && (following || offset >= room.ends.upperBound - Self.bottomSlack))
    }

    private func scrolled(_ from: WheelRoom, to offset: Double, following: Bool) {
        var room = from
        room.offset = offset
        leaveSought()
        placed = true
        setFollowing(following)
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

    private var font: ConsoleFont { appEngine.fonts.current }

    /// The columns and rows that fit; nil before the console is laid out
    private var screen: StartSizes.Screen? {
        ConsoleMetrics.fit(consoleSize, sidePadding: Self.sidePadding, cell: ConsoleMetrics.cell(font, points: points))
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
        laidOut.caretScroll?.cancel()
        placed = true
        sought = nil
        setFollowing(true)
        scrollToNewest(proxy)
    }

    private var following: Bool { place.following }

    /// The lines that came since the player scrolled back
    private var unseen: Int { place.unseen(linesAdded: game.linesAdded) }

    private func setFollowing(_ follows: Bool) { place.follow(follows, linesAdded: game.linesAdded) }

    /// Scrolls a view made for a player scrolled back to the line that was at its top, or the next one kept after it
    private func bringBack(_ proxy: ScrollViewProxy) async {
        guard !following else {
            placed = true
            if let top = laidOut.top { place.shows(top: top, clears: game.clears) }
            return
        }
        guard let top = place.top(clears: game.clears).flatMap({ top in game.lines.first { $0.id >= top } })?.id else {
            jumpToNewest(proxy)
            return
        }
        // A view kept while another screen showed is still there
        guard !placed else { return }
        // More than once, as the first scroll goes by the heights guessed for lines not laid out
        for _ in 0..<20 {
            scroll(to: top, anchor: .top, proxy)
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil, !placed, sought == nil else { return }
            if laidOut.top == top { break }
        }
        placed = true
        // The line may be so near the end that the view shows the end too
        if laidOut.atBottom { setFollowing(true) }
    }

    /// Scrolls to the line a search found
    private func seek(_ proxy: ScrollViewProxy) async {
        guard let line = sought else { return }
        let wasAtBottom = laidOut.atBottom
        var inView: Set<Int> = []
        // More than once, as bringBack: in a long game the heights guessed put the line many screens away, and those of
        // its neighbours keep it from the middle
        for _ in 0..<20 {
            scroll(to: line, anchor: .center, proxy)
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil, sought == line else { return }
            if laidOut.inView.contains(line), laidOut.inView == inView { break }
            inView = laidOut.inView
        }
        leaveSought()
        // As a player's scroll to the end. A line found in what already showed is not scrolled away by new text
        if laidOut.atBottom, !wasAtBottom { setFollowing(true) }
    }

    /// The view is where it is to stay: at the line a search found, or where the player went meanwhile
    private func leaveSought() {
        laidOut.caretScroll?.cancel()
        guard sought != nil else { return }
        sought = nil
        placed = true
        if let top = laidOut.top { place.shows(top: top, clears: game.clears) }
    }

    /// Whether the view shows the text's end. Text that fits the view is all at the bottom, wherever the offset puts
    /// it: on a short console the offset read as scrolled back, and Jump to newest showed over text all in view
    private static func atBottom(_ geometry: ScrollGeometry) -> Bool {
        geometry.contentSize.height <= geometry.visibleRect.height
            || geometry.visibleRect.maxY >= geometry.contentSize.height - bottomSlack
    }

    private func scrollToNewest(_ proxy: ScrollViewProxy) {
        guard let last = game.tailLine?.id ?? game.lines.last?.id else { return }
        // In the update that opens the keyboard it would be animated with it: an animated scroll reads as the player's,
        // which ends the following, and goes on to where the text ended as it began
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { proxy.scrollTo(last, anchor: .bottom) }
    }
}

/// What a tap on a line's link does: it ends a selection, or follows the link. A modifier of its own, made again only as
/// what it is given changes: an action made with each line from the game would have every line in view drawn again
private struct ConsoleLinkTaps: ViewModifier {
    let place: ConsolePlace
    let links: MainConsoleLinks
    let unsentLinks: UnsentLinks?

    func body(content: Content) -> some View {
        content.environment(
            \.openURL,
            OpenURLAction { url in
                MainActor.assumeIsolated {
                    guard let link = ConsoleRendering.linkID(url) else { return .systemAction }
                    guard place.selection == nil else {
                        place.selection = nil
                        return .handled
                    }
                    if links.follow(link, item: nil) { unsentLinks?.add() }
                    return .handled
                }
            })
    }
}

/// What the console's layouts keep, in a class so that one can bring it up to date
@MainActor
private final class LaidOut {
    /// As the view's state it would be one layout late, and a long game's first would lay out every line
    private var whole = WholeLines()
    /// The pages laid out whole, by their numbers
    private var wholePages = 0..<0
    /// The line at the view's top, by its id
    var top: Int?
    /// The whole lines in view, by their ids
    var inView: Set<Int> = []
    var atBottom = false
    var drag: MouseSelection?
    /// Where the text was scrolled to as the mouse's button last went down
    var pressedAt: MouseSelection.ScrolledTo?
    /// Where the lines are while the mouse is dragged, by their numbers
    var drawn: [Int64: DrawnLine] = [:]
    /// On its way to the caret's line, whose page was not laid out
    var caretScroll: Task<Void, Never>?

    /// The pages of the lines, whose ids are in order: the older, those laid out whole and the newer
    func pages<IDs: RandomAccessCollection<Int>>(
        of ids: IDs, following: Bool
    ) -> (older: Range<Int>, whole: Range<Int>, newer: Range<Int>) where IDs.Index == Int {
        let pages = LinePage.parts(of: ids, whole: whole.among(ids, following: following))
        wholePages = pages.whole
        return pages
    }

    /// Whether the line is sure to be laid out: the line still being written, which is on no page, and those on a page
    /// laid out whole or with a line in view
    func has(_ line: Int) -> Bool {
        let page = LinePage(of: line)
        return line < 0 || wholePages.contains(page.number) || inView.contains { LinePage(of: $0) == page }
    }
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
