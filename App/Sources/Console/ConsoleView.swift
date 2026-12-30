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
    @State private var pinchFrom: Int?
    @State private var consoleSize = CGSize.zero
    @State private var scroll = ScrollPosition()
    @State private var laidOut = LaidOut()
    // The blocks of lines near what shows, which are drawn; nil until the view is laid out
    @State private var near: Range<Int>?
    // Counts the changes of where the blocks are that no line brought
    @State private var moves = 0
    // The line the view is on its way to, by its id
    @State private var sought: Sought?
    @State private var seeks = 0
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
    // The text as a finger came down on it, until that is up again and what it opened has closed
    @State private var held: Shown?
    @State private var cover = CoverProbe()

    private struct CaretPlace: Equatable {
        let line: Int?
        /// Off the last line, which it otherwise goes on with
        let isMoved: Bool
    }

    /// The text the view shows
    private struct Shown {
        let lines: [ConsoleLine]
        /// The line still being written
        let tail: ConsoleLine?
        /// `GameSession.linesAdded` and `rewrites`
        let added, rewrites: Int
    }

    /// A line to scroll to, and where in the view it goes; nil for as little a scroll as shows it
    private struct Sought: Equatable {
        let line: Int
        let anchor: UnitPoint?
        /// Whether the view showed the text's end already, which then does not have it follow the newest line
        let fromEnd: Bool
        /// Whether it only stays in view, for which VoiceOver does not go to it
        let keeping: Bool
        /// Whether the view stays at what it shows, rather than going to a line found
        var staysPut: Bool { keeping || anchor == .top }
    }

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

    var body: some View {
        ScrollViewReader { proxy in
            // In parts, as the compiler can check no longer chain
            sized(inView(withCaret(withMouse(list(proxy)), proxy), proxy), proxy)
                .overlay { jumpButton(proxy) }
        }
    }

    private func list(_ proxy: ScrollViewProxy) -> some View {
        ScrollView {
            goingToLines(text(rows()), proxy)
        }
        // Behind the console and out to the screen's sides: the ShapeStyle background would run under the bars too,
        // which keep the system's colours
        .background { Color(colors.background).ignoresSafeArea(edges: .horizontal) }
        .defaultScrollAnchor(.bottom)
        // A view at the text's very end would go on with it as new lines come, though a search has found a line there
        .defaultScrollAnchor(following ? .bottom : .top, for: .sizeChanges)
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: WheelRoom.self) {
            WheelRoom($0)
        } action: { _, room in
            laidOut.reported = room.offset
            if let wheelRoom, let from = laidOut.settledFrom, abs(room.offset - from) < 1 {
                // Laid out, and not scrolled yet to where settle has it
                self.wheelRoom = room.movedTo(wheelRoom.offset)
            } else {
                wheelRoom = room
                endSettling()
            }
            drawNear()
            settle()
        }
    }

    private func withMouse(_ content: some View) -> some View {
        content
            .gesture(
                ConsoleWheelScroll { notches, shift, control in turned(notches, shift: shift, control: control) }
            )
            .coordinateSpace(.named(Self.space))
            .gesture(ConsoleTouch { place.touched = $0 })
            .onChange(of: place.touched) { touched(place.touched) }
            .coverProbe(cover) {
                (place.touched, laidOut.touched) = (false, false)
                // A view that has gone is not told that the finger is up
                laidOut.lifted?.cancel()
                held = nil
            }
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
            .onChange(of: game.clears) { cleared() }
            // A script deleted the line being written: the next line takes its number, not its place in the selection
            .onChange(of: lastNumber) { _, last in cutSelection(to: last) }
            .onChange(of: game.takenTail) { _, taken in
                if let taken { cutSelection(to: Int64(taken) - 1) }
            }
            // Before a line's links
            .highPriorityGesture(
                TapGesture().onEnded { place.selection = nil }, isEnabled: place.selection != nil && !dragging
            )
    }

    private func withCaret(_ content: some View, _ proxy: ScrollViewProxy) -> some View {
        content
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
            .onChange(of: CaretPlace(line: caretLine, isMoved: caretAt != nil)) { was, now in
                caretMenu = false
                laidOut.caretAhead = nil
                // The lines that came under a finger show as its scroll begins, which they leave alone
                let keyed = was.isMoved || now.isMoved
                guard caret, let caretLine = now.line, keyed || !playerScrolling else { return }
                leaveSought()
                // The last line is followed as new ones come; a line above it stays in view
                setFollowing(!now.isMoved)
                follow(caretLine, proxy)
            }
            // The oldest lines went, which may have the space they leave show
            .onChange(of: shown.lines.first?.id) { settle() }
            .onChange(of: caretFocused) { wasFocused, focused in
                // The line's menu takes the focus while it shows
                if caret && wasFocused && !focused && !caretMenu { onCaretLeft(nil) }
            }
            .putAwayForAGame { caretMenu = false }
            .task(id: caretMenu) {
                guard !caretMenu, caret, !caretMenuLeaves else { return }
                _ = await focusCaret()
            }
    }

    /// What the lines in view, and a scroll to others, change
    private func inView(_ content: some View, _ proxy: ScrollViewProxy) -> some View {
        content
            // With the text's height and the view's end, so each change that leaves a followed view short of the end,
            // a scroll that landed short among them, scrolls it again
            .onScrollGeometryChange(for: TextEnd.self) { [row = ConsoleMetrics.cell(font, points: points).height] in
                TextEnd(
                    atBottom: Self.atBottom($0), height: $0.contentSize.height,
                    shownTo: $0.visibleRect.maxY.rounded(), view: $0.containerSize.height,
                    width: $0.containerSize.width, bar: $0.contentInsets.top, row: row)
            } action: { old, end in
                endMoved(from: old, to: end, proxy)
            }
            .onScrollPhaseChange { old, new, context in scrollChanged(from: old, to: new, context.geometry, proxy) }
            .onChange(of: following, initial: true) { atBottom = following }
            // A tenth of a line: a line taller than the view shows no more of itself than that
            .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.1) { shows($0) }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: { old, new in
                resized(from: old, to: new)
            }
    }

    /// What the console's size and the lines that come change
    private func sized(_ content: some View, _ proxy: ScrollViewProxy) -> some View {
        content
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
            .onChange(of: shown.added) {
                if following { scrollToNewest(proxy) }
            }
            .onChange(of: held == nil) { settle() }
    }

    @ViewBuilder
    private func jumpButton(_ proxy: ScrollViewProxy) -> some View {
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

    private func cleared() {
        held = nil
        laidOut.drawnTo = nil
        laidOut.caretAhead = nil
        laidOut.drag = nil
        laidOut.drawn = [:]
        dragged = nil
        // Not leaveSought: the line at the top is gone
        if sought != nil { (sought, placed) = (nil, true) }
        // At once, as another width of the same script's would seek the line that was at the top
        if !playerScrolling {
            // Nor is the caret's line there: it goes on from the last
            caretAt = nil
            setFollowing(true)
        }
    }

    private func endMoved(from old: TextEnd, to end: TextEnd, _ proxy: ScrollViewProxy) {
        laidOut.atBottom = end.atBottom
        // The keyboard may open in more than one step, the next while the line is still sought for the first
        let keeps = laidOut.read != nil && (lineRead != nil || dragging)
        // A drag from the bottom is still within its slack at first: the player's scroll decides once it ends
        guard !playerScrolling, sought == nil || keeps, placed || following else { return }
        let covers = end.view < old.view
        // Not by a few points that wrap no line elsewhere, as a window dragged by its corner
        let wrapsAnew = columns(in: end) != columns(in: old) || end.row != old.row
        if !following, old.atBottom, covers || wrapsAnew { laidOut.endedWith = shown.added }
        if !following, old.atBottom || keeps || (covers && lineRead != nil) {
            // Still at the end is not come to it: one more row is within the slack, and the line being read stays. Nor is
            // it once a keyboard that covered the end has gone.
            guard covers, let line = lineToKeep(from: old) else { return }
            // The newest text is the line still being written, which is no line to keep the place by: it is soon another
            let shows = lineRead == nil && old.atBottom ? shown.tail?.id ?? line : line
            if !wrapsAnew {
                keepInView(line, showing: shows, from: old, view: end.view)
            } else if old.atBottom {
                // Turned on its side, which wraps the lines anew. Elsewhere in the text `keepTop` keeps the place
                seek(shows, anchor: nil, keeping: .init(line: line))
            }
        } else if end.atBottom {
            // Nor is the end come to by a keyboard that goes, a turn or smaller text, with a line read above it. A drag
            // of the mouse that scrolls up is within the slack at first, and the view on its way to the caret says once
            // more that it is at the end
            if lineRead == nil, !dragging, laidOut.caretAhead == nil { setFollowing(true) }
        } else if following {
            // New lines, a keyboard or a pinch moved the bottom: still followed
            scrollToNewest(proxy)
        }
    }

    private func columns(in end: TextEnd) -> Int? {
        screen(in: CGSize(width: end.width, height: end.view))?.columns
    }

    /// The line to keep in view as the view gets shorter: the one being read, or the newest at the text's end if none
    /// shows
    private func lineToKeep(from old: TextEnd) -> Int? {
        // Once the text is wrapped anew it may be out of view
        let kept = laidOut.read.flatMap { $0.below != nil || sought?.keeping == true ? $0.line : nil }
        if let lineRead, kept == lineRead || laidOut.shows(lineRead, above: old.shownTo) { return lineRead }
        return old.atBottom ? shown.lines.last?.id ?? shown.tail?.id : kept
    }

    /// As a keyboard opens, the text goes up with it, but no further than the line is in view. To where it was at first,
    /// however often the keyboard comes and whatever new lines do. By a distance, as a scroll to a line goes by the view
    /// as it was before it got shorter.
    private func keepInView(_ line: Int, showing shows: Int, from old: TextEnd, view: CGFloat) {
        // One on its way into a text wrapped anew goes on there, and how far down that shows is not known yet
        guard sought?.keeping != true || laidOut.read?.below != nil, let top = laidOut.blockTop(of: line) else {
            return
        }
        let known = laidOut.read?.line == line ? laidOut.read?.below : nil
        let below = known ?? min(old.shownTo, old.height) - top
        let read = LaidOut.Read(line: line, below: below)
        laidOut.read = read
        let end = top + below - view
        // Since the keyboard last went, the text has stayed as far up as it took it
        guard end > old.shownTo - old.view else { return }
        // The newest needs no room below it, and may be taller than the view
        let isNewest = shows == shown.tail?.id ?? shown.lines.last?.id
        let to = isNewest ? end : min(end, (laidOut.lineTop(shows) ?? top) - old.bar)
        Self.still { scroll.scrollTo(y: max(to, -old.bar)) }
        // The block's top is known, the line's within it only roughly
        if !isNewest, end > top - old.bar { seek(shows, anchor: nil, keeping: read) }
    }

    private func scrollChanged(
        from old: ScrollPhase, to new: ScrollPhase, _ geometry: ScrollGeometry, _ proxy: ScrollViewProxy
    ) {
        // A touch's, VoiceOver's or a keyboard's scroll, which animate, as the app's own scrolls do not
        let moving: [ScrollPhase] = [.interacting, .decelerating, .animating]
        // After the following ends, which counts the lines that came meanwhile as new
        defer { if moving.contains(new) { held = nil } }
        laidOut.phase = new
        if new == .animating { laidOut.animatedFrom = geometry.contentOffset.y }
        // A finger that catches a scroll slowing down too
        if new == .interacting { leaveSought() }
        if moving.contains(new) && !moving.contains(old) {
            playerScrolling = true
            laidOut.caretAhead = nil
            leaveSought()
            placed = true
            setFollowing(false)
        } else if new == .idle && playerScrolling {
            playerScrolling = false
            stayedPut()
            // Further than the scroll view last said, as it says the last step only after this; not where a turn
            // of the wheel since has the view go
            if let wheelRoom, abs(wheelRoom.offset - laidOut.reported) < 1 {
                laidOut.reported = geometry.contentOffset.y
                self.wheelRoom = WheelRoom(geometry)
            }
            // A search as the scroll slowed down
            guard sought == nil else { return }
            setFollowing(Self.atBottom(geometry))
            leaveMatch(at: geometry.contentOffset.y)
            if following {
                scrollToNewest(proxy)
                if caret && caretAt == nil { readLine = caretLine }
            }
            // Further than a page of VoiceOver's or a keyboard's: a tap on the clock
            let far = laidOut.animatedFrom - geometry.contentOffset.y > 1.5 * consoleSize.height
            settle(toStart: old == .animating && far)
        } else if new == .idle {
            settle()
        }
    }

    private func resized(from old: CGSize, to new: CGSize) {
        consoleSize = new
        // Not by a few points that wrap no line elsewhere: a line partly above the view would come down
        if let was = screen(in: old), was.columns != screen(in: new)?.columns { keepTop() }
        drawNear()
    }

    private func shows(_ ids: [Int]) {
        // None as the view goes, which leaves the place as it was
        guard let top = ids.min() else { return }
        laidOut.shows(top: top, inView: Set(ids))
        if placed { place.shows(top: top, clears: game.clears) }
    }

    /// The text as it is sent to a line: a search's, the newest, or the one that was at the top
    private func goingToLines(_ text: some View, _ proxy: ScrollViewProxy) -> some View {
        text
            .task { await bringBack(proxy) }
            // The scroll that would say where it ended goes with the view
            .onDisappear {
                let seeking = sought != nil
                sought = nil
                guard playerScrolling else { return }
                playerScrolling = false
                if !seeking { setFollowing(laidOut.atBottom) }
            }
            .onChange(of: jumpRequests) { jumpToNewest(proxy) }
            .onChange(of: searchSteps) {
                guard let searchFound else { return }
                held = nil
                laidOut.hasMatch = true
                // Before the following ends, which forgets that the view was at the end
                seek(searchFound, anchor: .center)
                setFollowing(false)
                // Where to come back to, should the game be left before the view gets there
                placed = false
                place.shows(top: searchFound, clears: game.clears)
            }
            .onChange(of: searchFound == nil, initial: true) { was, isOver in
                // A view made anew while the search goes on, as each match found since says so itself
                if was == isOver { laidOut.hasMatch = !isOver && !following }
                guard isOver, !was else { return }
                laidOut.hasMatch = false
                followAtEnd(proxy)
                laidOut.read = nil
            }
            .onChange(of: wrap) { keepTop() }
            .task(id: seeks) { await goToSought(proxy) }
    }

    /// The lines near what shows, and the newest, in blocks (`LineBlocks`), with empty space for the others: to a stack
    /// of thousands of lines, lazy or not, each one that comes costs as many. A lazy one also guesses how high those not
    /// drawn are, and again with each change, which moves the text.
    private func text(_ rows: ConsoleRows) -> some View {
        let _ = moves
        laidOut.drawnTo = LaidOut.DrawnTo(added: shown.added, tail: shown.tail)
        let drawn = laidOut.blocks(
            of: shown.lines, near: near, newest: following ? (screen?.rows ?? 0) + 1 : 1,
            kept: [readLine, rows.look.caret], wrap: wrap, following: following)
        let wraps = laidOut.wraps
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(drawn) { block in
                ConsoleBlock(lines: block.lines, rewrites: shown.rewrites, rows: rows)
                    .equatable()
                    // With what it is of, as a height once more the same is not what the block was taken to have since
                    .onGeometryChange(for: BlockHeight.self) {
                        [last = block.lines.last?.id, count = block.lines.count] in
                        BlockHeight(height: $0.size.height, wraps: wraps, last: last, count: count)
                    } action: {
                        if laidOut.drew(block.id, height: $0.height, following: following) {
                            moves += 1
                            settle()
                        }
                    }
                    // Drawn above what shows, a block stands on its bottom edge until its height is known
                    .frame(height: block.held, alignment: .bottom)
                    .padding(.top, block.space)
            }
            if let tail = shown.tail {
                rows.row(tail)
                    .equatable()
                    .id(tail.id)
            }
        }
        .consoleFace(ConsoleFace(font, points: points))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Self.sidePadding / 2)
        .padding(.bottom, laidOut.settling)
    }

    /// What the rows a line takes go by
    private var wrap: LaidOut.Wrap {
        LaidOut.Wrap(
            columns: screen?.columns ?? 80, rowHeight: ConsoleMetrics.cell(font, points: points).height,
            stamps: game.timeStampsShown)
    }

    /// Draws the blocks within two screens of what shows, so that a scroll, and VoiceOver, which goes from line to line,
    /// finds the next ones there
    private func drawNear() {
        guard let wheelRoom, consoleSize.height > 0 else { return }
        laidOut.offset = wheelRoom.offset
        let blocks = laidOut.blocks.ids(
            from: wheelRoom.offset - 2 * consoleSize.height, to: wheelRoom.offset + 3 * consoleSize.height)
        if near != blocks { near = blocks }
    }

    /// Takes away the empty space above the first line once the player is near it. Not under a finger or an animated
    /// scroll, which it would end, nor before the view is where another scroll, or a search, takes it: the scroll view
    /// says when it is, which settles again. toStart is whether an animated scroll to the text's start has just ended.
    private func settle(toStart: Bool = false) {
        let space = laidOut.blocks.space
        // No scroll of a search's reaches lines above the text's top
        guard !following, !playerScrolling, held == nil, sought == nil || space < 0, laidOut.settledFrom == nil,
            let room = wheelRoom, abs(room.offset - laidOut.reported) < 1,
            let there = laidOut.blocks.settle(
                offset: room.offset, start: room.ends.lowerBound, height: consoleSize.height,
                near: 4 * consoleSize.height, toStart: toStart)
        else { return }
        wheelRoom = room.movedTo(there)
        laidOut.moved(by: there - room.offset)
        if abs(there - room.offset) >= 1 {
            laidOut.settledFrom = room.offset
            Task { await settledNowhere(from: room.offset) }
            // The text is laid out before it is scrolled: shorter by the space above, it may end above the view's foot,
            // which takes the view to the text's end, and that is following it again
            laidOut.settling = max(space, 0)
        }
        Self.still {
            moves += 1
            scroll.scrollTo(y: there)
            drawNear()
        }
    }

    /// Another scroll may take the place of settle's and leave the view where it was, which it then does not report
    private func settledNowhere(from offset: Double) async {
        // Several waits, not a long one: a busy main thread may come to the end of one before it lays out the text, and
        // does so between two
        for _ in 0..<5 {
            try? await Task.sleep(for: .milliseconds(20))
            guard laidOut.settledFrom == offset else { return }
        }
        stayedPut()
        settle()
    }

    /// The view is where it last said, whatever settle asked of it
    private func stayedPut() {
        guard laidOut.settledFrom != nil else { return }
        wheelRoom = wheelRoom?.movedTo(laidOut.reported)
        endSettling()
        drawNear()
    }

    /// The view has been scrolled, by settle or since: the text ends at its last line again
    private func endSettling() {
        laidOut.settledFrom = nil
        guard laidOut.settling > 0 else { return }
        laidOut.settling = 0
        Self.still { moves += 1 }
    }

    /// What makes the lines' rows. The game is read here and not in the function, which every row made calls: each would
    /// observe the game by itself, and a change of it would then cost as many updates as there are rows
    private func rows() -> ConsoleRows {
        let links = game.links
        let (tail, linesAdded) = (shown.tail?.id, shown.added)
        let look = ConsoleRows.Look(
            colors: colors, links: ObjectIdentifier(links), timeStamps: game.timeStampsShown ? .current : nil,
            blinkText: game.blinkText, searchQuery: searchQuery, selection: dragged ?? place.selection,
            tellsPlaces: dragging,
            // Once, as it goes through all the lines kept
            caret: caret ? caretLine : nil, caretMenu: caretMenu, read: caret ? readLine : nil,
            searches: lineActions.search != nil,
            makesTriggers: lineActions.makeTrigger != nil)
        let atCaret = ConsoleRow.Caret(menu: $caretMenu) { leaving in
            caretMenuLeaves = leaving
            caretMenu = false
            if leaving { onCaretLeft(nil) }
        }
        return ConsoleRows(look: look) { [laidOut, lineActions, readLine = $readLine] line in
            // The line still being written has the number it takes once ended
            let number = Int64(line.id == tail ? linesAdded : line.id)
            return ConsoleRow(
                line: line, number: number, colors: look.colors, links: links, timeStamps: look.timeStamps,
                blinkText: look.blinkText, searchQuery: look.searchQuery,
                selected: look.selection?.contains(number) == true, tellsPlace: look.tellsPlaces,
                caret: line.id == look.caret ? atCaret : nil, actions: lineActions, readLine: readLine,
                isRead: line.id == look.read
            ) {
                laidOut.drawn[number] = $0
            }
        }
    }

    /// The newest line's number, the line still being written counted: the game's, as a line gone while the text is held
    /// has its number taken by another before that shows
    private var lastNumber: Int64 { Int64(game.tailLine == nil ? game.linesAdded - 1 : game.linesAdded) }

    /// The number of the line at y down from the console's top, or of the nearest in view
    private func lineNumber(at y: CGFloat) -> Int64? {
        // A line scrolled away leaves the place it last had
        let drawn = laidOut.drawn.values.filter {
            laidOut.inView.contains($0.index) || (shown.tail != nil && $0.index == shown.added)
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
        wheelRoom.map { MouseSelection.ScrolledTo(offset: $0.offset, first: shown.lines.first?.id) }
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
                // Not before: the line pressed is looked for where the press had it
                if held != nil { held = nil }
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
        if let tail = shown.tail, tail.id == id { return tail.text }
        return shown.lines.last { $0.id == id }?.text
    }

    /// The lines the caret moves over, by id, the line still being written last
    private var caretLines: [Int] {
        shown.lines.map(\.id) + (shown.tail.map { [$0.id] } ?? [])
    }

    /// The caret's line: the last while it has not moved, and once its own is dropped the next one kept after it, the
    /// oldest when the buffer's top goes
    private var caretLine: Int? {
        let lines = caretLines
        return caretAt.flatMap { at in lines.first { $0 >= at } } ?? lines.last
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
        caretAt = nil
        caretMenu = false
        laidOut.caretAhead = nil
        guard caret else {
            readLine = nil
            followAtEnd(proxy)
            return
        }
        // No line to read: the input line keeps the keys
        guard let last = caretLines.last else {
            onCaretLeft(nil)
            return
        }
        leaveSought()
        // From a match kept in view, to the end
        (laidOut.read, laidOut.endedWith) = (nil, nil)
        follow(last, proxy)
    }

    private func follow(_ line: Int, _ proxy: ScrollViewProxy) {
        guard draws(line) else { return seek(line, anchor: nil) }
        // Not for the line still being written, which the view does not name among those it shows
        if caretAt != nil, line != shown.tail?.id, !laidOut.inView.contains(line) { laidOut.caretAhead = line }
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
        laidOut.caretAhead = nil
        leaveSought()
        placed = true
        setFollowing(following)
        leaveMatch(at: offset)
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
    private var screen: StartSizes.Screen? { screen(in: consoleSize) }

    private func screen(in size: CGSize) -> StartSizes.Screen? {
        ConsoleMetrics.fit(size, sidePadding: Self.sidePadding, cell: ConsoleMetrics.cell(font, points: points))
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
        held = nil
        placed = true
        sought = nil
        setFollowing(true)
        scrollToNewest(proxy)
    }

    private var following: Bool { place.following }

    /// The game's, but for the text under a finger or a line's menu: iOS opens no menu for a line that moves, nor in a
    /// text that changes, as one does many times in a fight before the menu would come
    private var shown: Shown {
        if let held { return held }
        guard isTouchNew, let to = laidOut.drawnTo else {
            return Shown(lines: game.lines, tail: game.tailLine, added: game.linesAdded, rewrites: game.rewrites)
        }
        let lines = Array(game.lines[..<LineBlocks.place(of: to.added, in: game.lines)])
        return Shown(lines: lines, tail: to.tail, added: to.added, rewrites: game.rewrites)
    }

    /// Whether a finger came down since the text was last drawn: the lines that came with it would change the text under
    /// it. One that catches a scroll slowing down scrolls at once.
    private var isTouchNew: Bool { place.touched && !laidOut.touched && laidOut.phase != .interacting }

    private func touched(_ down: Bool) {
        laidOut.lifted?.cancel()
        if isTouchNew { held = shown }
        laidOut.touched = down
        guard !down else { return }
        laidOut.lifted = Task {
            // UIKit tells no one that a menu closes, so it is asked
            repeat { try? await Task.sleep(for: .milliseconds(100)) } while cover.covered && !Task.isCancelled
            if !Task.isCancelled { held = nil }
        }
    }

    /// The lines that came since the player scrolled back
    private var unseen: Int { place.unseen(linesAdded: shown.added) }

    /// What kept the view from going on with new text, at its end, is over
    private func followAtEnd(_ proxy: ScrollViewProxy) {
        guard placed, isAtEnd, sought?.keeping != false, !playerScrolling, !laidOut.hasMatch, !caret || caretAt == nil
        else { return }
        // A line kept in view as the keyboard opened need be no longer
        leaveSought()
        setFollowing(true)
        // A line within the slack may have come meanwhile
        scrollToNewest(proxy)
    }

    /// Whether the view shows the text's end, or did until a keyboard, a turn of the phone or larger text left no room
    /// for it, which is not the player's scroll. One line come since does not count, as within the bottom's slack
    private var isAtEnd: Bool { laidOut.atBottom || laidOut.endedWith.map { shown.added - $0 <= 1 } == true }

    /// The line being read, which new text leaves in view: the caret's, once it has moved from the last,
    /// or without the caret the search's match
    private var lineRead: Int? {
        if caret { return caretAt == nil ? nil : caretLine }
        return laidOut.hasMatch ? searchFound : nil
    }

    private func setFollowing(_ follows: Bool) {
        // Gone on from, though the search is still open
        if follows { laidOut.hasMatch = false }
        (laidOut.read, laidOut.endedWith) = (nil, nil)
        place.follow(follows, linesAdded: shown.added)
    }

    /// The player scrolled this far down: a match no longer in view, to within its block, is not read any more, though
    /// the search is open
    private func leaveMatch(at offset: CGFloat) {
        guard laidOut.hasMatch, let searchFound, let top = laidOut.blockTop(of: searchFound) else { return }
        let below = searchFound < 0 ? nil : laidOut.blocks.top(of: LineBlocks.block(of: searchFound) + 1)
        laidOut.hasMatch = top < offset + consoleSize.height && below.map { $0 > offset } != false
    }

    /// Scrolls a view made for a player scrolled back to the line that was at its top, or the next one kept after it
    private func bringBack(_ proxy: ScrollViewProxy) async {
        guard !following else {
            placed = true
            if let top = laidOut.top { place.shows(top: top, clears: game.clears) }
            return
        }
        guard let top = place.top(clears: game.clears).flatMap({ top in shown.lines.first { $0.id >= top } })?.id else {
            jumpToNewest(proxy)
            return
        }
        // A view kept while another screen showed is still there
        guard !placed else { return }
        seek(top, anchor: .top)
    }

    /// The line still being written, which is in no block, always is
    private func draws(_ line: Int) -> Bool { line == shown.tail?.id || laidOut.draws(line) }

    /// Another size of the text, or a turn of the phone, leaves the line at the top there only to within its block
    private func keepTop() {
        // Its lines are of other heights
        laidOut.read?.below = nil
        if !following, laidOut.atBottom { laidOut.endedWith = shown.added }
        guard !following, !playerScrolling else { return }
        // At the text's end, that of what is read, which a phone on its side has no room for below the top line
        if placed, sought == nil, isAtEnd, let lineRead,
            (laidOut.inViewBefore ?? laidOut.inView).contains(lineRead)
        {
            return seek(lineRead, anchor: nil, keeping: .init(line: lineRead))
        }
        // One already on its way there goes on to it for as long as a window's divider is dragged
        var kept = sought?.anchor == .top ? sought?.line : nil
        if placed, sought == nil { kept = laidOut.topBefore ?? laidOut.top }
        guard let kept, let first = shown.lines.first?.id else { return }
        // The first of those left once the oldest have been dropped
        let top = max(kept, first)
        seek(top, anchor: .top)
        // Where to come back to, should the game be left before the view gets there
        placed = false
        place.shows(top: top, clears: game.clears)
    }

    /// read is what the line is kept in view for, if it is not one to go to
    private func seek(_ line: Int, anchor: UnitPoint?, keeping read: LaidOut.Read? = nil) {
        // Of the first of several searches one right after the other
        let fromEnd = sought?.fromEnd ?? (placed && isAtEnd)
        sought = Sought(line: line, anchor: anchor, fromEnd: fromEnd, keeping: read != nil)
        laidOut.caretAhead = nil
        if let read {
            laidOut.read = read
        } else if anchor != .top {
            (laidOut.read, laidOut.endedWith) = (nil, nil)
        }
        seeks += 1
    }

    /// Scrolls to the line sought: first to where its block is, which then draws it, and then to the line itself
    private func goToSought(_ proxy: ScrollViewProxy) async {
        guard let sought else { return }
        var inView: Set<Int> = []
        // Until the text keeps still, as a line just drawn may be higher than it was taken to be
        for _ in 0..<20 {
            if draws(sought.line) {
                proxy.scrollTo(sought.line, anchor: sought.anchor)
            } else if let top = laidOut.lineTop(sought.line) {
                let above = (sought.anchor?.y ?? 0.5) * consoleSize.height
                Self.still {
                    scroll.scrollTo(
                        y: max(
                            min(top - above, laidOut.blocks.bottom - consoleSize.height),
                            wheelRoom?.ends.lowerBound ?? 0))
                }
            }
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil, self.sought == sought else { return }
            let shows = laidOut.inView.contains(sought.line) || sought.line == shown.tail?.id
            if shows, laidOut.inView == inView { break }
            inView = laidOut.inView
        }
        leaveSought()
        // Not before, as VoiceOver finds no line that is not drawn
        if caret, caretLine == sought.line, !sought.keeping { readLine = sought.line }
        // As a player's scroll to the end. A line found in what already showed is not scrolled away by new text, nor is
        // one that a turn or another size of the text left in view
        let staysAtMatch = laidOut.hasMatch && (sought.fromEnd || sought.staysPut)
        if isAtEnd, !dragging, !staysAtMatch, !caret || caretAt == nil { setFollowing(true) }
        // A line within the slack may have come meanwhile
        if following { scrollToNewest(proxy) }
        settle()
    }

    /// The view is where it is to stay: at the line sought, or where the player went meanwhile
    private func leaveSought() {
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
        guard let last = shown.tail?.id ?? shown.lines.last?.id else { return }
        Self.still { proxy.scrollTo(last, anchor: .bottom) }
    }

    /// Scrolls without an animation. In the update that opens the keyboard it would be animated with it: an animated
    /// scroll reads as the player's, which ends the following, and goes on to where the text ended as it began
    private static func still(_ scroll: () -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still, scroll)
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
    /// What the rows a line takes go by: the columns there are, how high a row is, and whether the lines' times show
    struct Wrap: Equatable {
        let columns: Int
        let rowHeight: CGFloat
        let stamps: Bool
    }

    /// A block of lines to draw, below as much space as those between it and the last one drawn take
    struct Block: Identifiable {
        /// Not a line's id, which the view scrolls to
        struct ID: Hashable {
            let block: Int
        }

        let id: ID
        /// Its own, as a slice would hold on to all the lines kept, which the next one would then copy
        let lines: [ConsoleLine]
        let space: CGFloat
        /// The height it is held to while its own is not known; nil for its own
        let held: CGFloat?
    }

    struct DrawnTo {
        let added: Int
        let tail: ConsoleLine?
    }

    /// As the view's state these would be one layout late, which would show as the oldest lines go
    var blocks = LineBlocks()
    private var wrap: Wrap?
    /// How often the lines' heights have been taken anew
    private(set) var wraps = 0
    /// The blocks drawn, and those of them held to the height they were taken to have
    private var drawnBlocks: Set<Int> = []
    private var held: Set<Int> = []
    /// How far down the text is scrolled
    var offset: CGFloat = 0
    /// The same as the scroll view last said it, which a scroll just asked for has not reached
    var reported: CGFloat = 0
    /// Where the view was as settle last scrolled it, until that, or another scroll, has moved it
    var settledFrom: CGFloat?
    /// The empty space below the text until then, as much as was taken away above it
    var settling: CGFloat = 0
    /// Where the last animated scroll began
    var animatedFrom: CGFloat = 0
    var phase = ScrollPhase.idle
    /// The lines added by the time the text was last drawn, and the line still being written then; not the lines, which
    /// the next one would then copy
    var drawnTo: DrawnTo?
    /// Whether the text is held for the finger on it, or let go again
    var touched = false
    /// Lets the text go on once the finger is up and what it opened has closed
    var lifted: Task<Void, Never>?
    /// The caret's line, by its id, until the view shows it
    var caretAhead: Int?
    /// The line at the view's top, by its id
    private(set) var top: Int?
    /// The same before the layout that has just given it another: the view tells of the new line first, and only then of
    /// the width or the text size that put it there
    private(set) var topBefore: Int?
    /// The lines in view, by their ids, each at least a tenth
    private(set) var inView: Set<Int> = []
    /// The same before that layout
    private(set) var inViewBefore: Set<Int>?
    var atBottom = false
    /// Whether a search goes on whose match the player has not left for the newest text. Not a state, which would build
    /// the text once more
    var hasMatch = false
    /// The line being read as the view first got shorter, and how far below its block's top the view then showed; not
    /// once the text is wrapped anew
    struct Read {
        let line: Int
        var below: CGFloat?
    }
    var read: Read?
    /// The lines added by the time a keyboard, a turn of the phone or larger text may have left no room for the text's
    /// end, if the view showed it. Not where that was, as the lines above it are of other heights once wrapped anew
    var endedWith: Int?
    var drag: MouseSelection?
    /// Where the text was scrolled to as the mouse's button last went down
    var pressedAt: MouseSelection.ScrolledTo?
    /// Where the lines are while the mouse is dragged, by their numbers
    var drawn: [Int64: DrawnLine] = [:]

    /// How far down a line's block begins, or the line still being written, which is in none and below them all; nil once
    /// the line is dropped with the oldest
    func blockTop(of line: Int) -> CGFloat? {
        guard line >= 0 else { return blocks.bottom }
        let block = LineBlocks.block(of: line)
        return block < blocks.ids.lowerBound ? nil : blocks.top(of: block)
    }

    /// The same of the line itself, which is known only to within its block
    func lineTop(_ line: Int) -> CGFloat? {
        line < 0 ? CGFloat(blocks.bottom) : blocks.top(ofLine: line).map { CGFloat($0) }
    }

    /// Whether a line is in view, or was until what is below end was covered
    func shows(_ line: Int, above end: CGFloat) -> Bool {
        if inView.contains(line) { return true }
        // One above the view is not
        guard line < 0 || line >= top ?? .max else { return false }
        return lineTop(line).map { $0 < end } == true
    }

    /// The blocks to draw: those near what shows, those of the newest lines, and those around the lines kept wherever
    /// they are: VoiceOver's, which would lose its place, and the caret's, whose menu hangs from it
    func blocks(
        of lines: [ConsoleLine], near: Range<Int>?, newest: Int, kept: [Int?], wrap: Wrap, following: Bool
    ) -> [Block] {
        var topAt: Double?
        if self.wrap != wrap {
            topAt = following ? nil : top.flatMap { blocks.top(ofLine: $0) }
            self.wrap = wrap
            wraps += 1
            blocks = LineBlocks()
            (drawnBlocks, held) = ([], [])
        }
        if following { (settling, settledFrom) = (0, nil) }
        let stamp = wrap.stamps ? timeStamp(0).count : 0
        blocks.update(lines, keepingPlace: !following) { line in
            CGFloat(LineWrap.rows(line.text, columns: wrap.columns, stamp: line.time > 0 ? stamp : 0)) * wrap.rowHeight
        }
        if let topAt, let top { blocks.put(line: top, at: topAt) }
        guard let last = lines.last else {
            (drawnBlocks, held) = ([], [])
            return []
        }
        // Of the lines, not by their ids, as a script may have deleted many
        let newest = LineBlocks.block(of: lines[max(lines.count - newest, 0)].id)...LineBlocks.block(of: last.id)
        var ids = Set((near ?? newest.lowerBound..<newest.lowerBound).clamped(to: blocks.ids)).union(newest)
        // Not the line still being written, which is in none
        for block in kept.compactMap({ $0 }).filter({ $0 >= 0 }).map(LineBlocks.block) {
            ids.formUnion((block - 1..<block + 2).clamped(to: blocks.ids))
        }
        for id in ids.subtracting(drawnBlocks) where !following && blocks.top(of: id + 1) <= offset { held.insert(id) }
        held.formIntersection(ids)
        drawnBlocks = ids
        var top: CGFloat = 0
        return ids.sorted().map { id in
            let range = LineBlocks.lines(of: id)
            let from = LineBlocks.place(of: range.lowerBound, in: lines)
            let to = LineBlocks.place(of: range.upperBound, in: lines)
            let (space, height) = (blocks.top(of: id) - top, blocks.height(of: id..<id + 1))
            top += space + height
            return Block(
                id: Block.ID(block: id), lines: Array(lines[from..<to]), space: space,
                held: held.contains(id) ? height : nil)
        }
    }

    /// A block is this high as drawn. Whether the text's layout changes for it, so that what shows stays where it is
    func drew(_ id: Block.ID, height: CGFloat, following: Bool) -> Bool {
        let above = !following && (held.contains(id.block) || blocks.top(of: id.block + 1) <= offset)
        let moved = blocks.measured(id.block, height: height, above: above)
        return held.remove(id.block) != nil || moved
    }

    func shows(top: Int, inView: Set<Int>) {
        if topBefore == nil, let before = self.top {
            (topBefore, inViewBefore) = (before, self.inView)
            // Once what the same layout has to say has all been said
            Task { (topBefore, inViewBefore) = (nil, nil) }
        }
        self.top = top
        self.inView = inView
        if let line = caretAhead, inView.contains(line) { caretAhead = nil }
    }

    /// The text is scrolled this much further with nothing in it moved, which a drag of the mouse goes by
    func moved(by distance: Double) {
        pressedAt?.offset += distance
        drag?.pressedAt?.offset += distance
    }

    func draws(_ line: Int) -> Bool { drawnBlocks.contains(LineBlocks.block(of: line)) }
}

/// A block's height as drawn, with how often the heights had been taken anew by then, its last line and how many it has
private struct BlockHeight: Equatable {
    let height: CGFloat
    let wraps: Int
    let last: Int?
    let count: Int
}

/// Whether a console's view shows its text's end, how tall its text is, how far down it shows and how tall the view is
private struct TextEnd: Equatable {
    let atBottom: Bool
    let height: CGFloat
    let shownTo: CGFloat
    let view: CGFloat
    let width: CGFloat
    /// Of what covers its top
    let bar: CGFloat
    /// How tall a row of the text is, which the text's size changes
    let row: CGFloat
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
    private(set) var ends: ClosedRange<Double>

    init(_ geometry: ScrollGeometry) {
        offset = geometry.contentOffset.y
        let top = -geometry.contentInsets.top
        let bottom = geometry.contentSize.height - geometry.containerSize.height + geometry.contentInsets.bottom
        ends = top...max(top, bottom)
    }

    func movedTo(_ offset: Double) -> WheelRoom {
        var room = self
        room.offset = offset
        return room
    }
}
