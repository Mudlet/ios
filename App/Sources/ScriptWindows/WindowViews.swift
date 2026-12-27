import MudletCore
import SwiftUI
import UIKit

/// A mini console, user window or MXP frame: its rows in their colours, following new ones while scrolled to the end,
/// and the command line along its bottom where it has one. A mouse wheel scrolls it as far as desktop's console scrolls
/// (`ConsoleWheel`), as the main console's does. VoiceOver reads each row as a line of text.
///
/// A two-finger pinch, or VoiceOver's actions, set the console's font size, in the points scripts give `setFontSize()`
/// (`ConsoleZooms`), as Android's: the text is drawn at the size reached while the fingers move, and at the engine's
/// once it reports it. A two-finger double tap, or VoiceOver's reset action, gives back the scripts' size.
struct ConsoleWindowView: View {
    let session: ScriptWindowsSession
    let window: ScriptWindowInfo
    @Environment(AppEngine.self) private var appEngine: AppEngine?
    @State private var follow = ConsoleFollow()
    /// The row at the top of the view, by which SwiftUI keeps the rows in view in place as rows come and go
    @State private var topRow: Int?
    @State private var wheel = ConsoleWheel()
    @State private var visibleHeight: CGFloat = 0
    @State private var atEnd = true
    /// Whether a wheel's turn down is scrolling the view, until the view next moves, for the end it reaches to be the
    /// wheel's: else a clear, a trim or the view growing would follow new rows again, as none does on Android
    @State private var wheelMoved = false
    /// The size a pinch has reached, drawn until the engine reports the console's new size, and the size it started at
    /// while the fingers are down
    @State private var pinched: Int?
    @State private var pinchFrom: Int?
    /// Whether the fingers are down, which a cancelled pinch also ends, as it calls no onEnded
    @GestureState private var pinching = false

    /// How long the size a pinch reached is drawn after the fingers lift, should the engine not report a new one (a
    /// style sheet's font holds)
    private static let pinchHeld = Duration.seconds(2)

    var body: some View {
        let text = session.texts[window.name] ?? WindowText()
        let scrolledBackTo = window.console?.scrolledBackTo
        let reported = ConsoleZoom.points(window.fontSize)
        let actions = zoomActions(reported: reported)
        let face = ConsoleFace(font, points: points)
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        // Each row by its number in the console, so the rows in view stay put as new ones come
                        ForEach(text.rowIDs, id: \.self) { id in
                            ConsoleRowView(session: session, window: window.name, row: text.row(id))
                                .consoleFace(face)
                                .accessibilityIdentifier(AccessibilityIDs.windowLine)
                                .modifier(actions)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition(id: $topRow, anchor: .top)
                .gesture(
                    ConsoleWheelScroll { notches, shift, control in
                        turned(notches, shift: shift, control: control, text: text, reader: reader)
                    }
                )
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    visibleHeight = $0
                }
                .onScrollGeometryChange(for: ScrollEnd.self) {
                    ScrollEnd(offset: $0.contentOffset.y, atEnd: $0.visibleRect.maxY >= $0.contentSize.height - 1)
                } action: { old, new in
                    atEnd = new.atEnd
                    guard wheelMoved, new.offset != old.offset else { return }
                    wheelMoved = false
                    if new.atEnd { follow.wheelReachedEnd() }
                }
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                // Kept at the end as the view or its rows change size only while following: else the rows in view stay
                .defaultScrollAnchor(follow.following ? .bottom : nil, for: .sizeChanges)
                .onScrollPhaseChange { old, new, context in
                    // Only a scroll the player makes decides whether new rows are followed: a touch's, VoiceOver's or a
                    // keyboard's, which animate, as the app's own scrolls do not. A touch that has not moved the rows,
                    // as a tap on a link, decides nothing
                    let moving: [ScrollPhase] = [.interacting, .decelerating, .animating]
                    let content = context.geometry.contentSize.height
                    if moving.contains(new), !moving.contains(old) {
                        wheelMoved = false
                        follow.playerScrollStarted(text, contentHeight: content)
                    }
                    // Also a fling a touch stops, which tracks before it is idle
                    guard new == .idle, follow.scrolling else { return }
                    let shown = context.geometry.visibleRect
                    follow.playerScrolled(text, top: shown.minY, visibleHeight: shown.height, contentHeight: content)
                }
                .onChange(of: follow.target(in: text)) { _, row in
                    if let row { scroll(reader, to: row, anchor: .bottom) }
                }
                // The row kept at the top would otherwise hold the view as it changes size: rotated, or a command
                // line or keyboard showing
                .onScrollGeometryChange(for: CGSize.self) {
                    $0.containerSize
                } action: { _, _ in
                    if let row = follow.target(in: text) { scroll(reader, to: row, anchor: .bottom) }
                }
                .onChange(of: text.rowIDs) { old, new in
                    wheelMoved = false
                    // A following view is kept at the end instead, and one under the player's scroll is theirs, but
                    // for rows numbered anew, whose ids would otherwise name rows far off
                    guard !follow.following, !follow.scrolling || new.lowerBound < old.lowerBound, let row = topRow
                    else { return }
                    // Not animated, as an animated scroll is taken for the player's
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { topRow = text.rowKept(atTop: row, from: old.lowerBound) }
                }
                // At the bottom, as Mudlet's scroll position is the last row it shows (TTextEdit's mCursorY), where
                // Android puts it at the top
                .onChange(of: scrolledBackTo, initial: true) { old, new in
                    wheelMoved = false
                    guard follow.scriptScrolled(from: old, to: new), follow.showsScriptsRow,
                        let id = text.rowID(scrolledBackTo: new)
                    else { return }
                    // After the rows are laid out, as a view drawn anew would scroll before, and then to its bottom,
                    // unless the player has started a scroll since
                    Task { @MainActor in
                        if follow.showsScriptsRow { scroll(reader, to: id, anchor: .bottom) }
                    }
                }
                // Also once the row arrives, should the script's scroll come before it, unless the player has scrolled
                // since
                .onChange(of: text.rowID(scrolledBackTo: scrolledBackTo)) { _, row in
                    if let row, follow.showsScriptsRow { scroll(reader, to: row, anchor: .bottom) }
                }
                .simultaneousGesture(
                    pinch(reported: reported),
                    including: ConsoleZooms.zoomable(window.name, reported: reported) ? .all : .subviews
                )
                .gesture(
                    TwoFingerDoubleTap {
                        pinchFrom = nil
                        pinched = nil
                        session.zooms.reset(window.name, reported: reported)
                    })
            }
            if let line = session.state.commandLine(of: window) {
                WindowCommandLineView(session: session, name: line.name)
            }
        }
        .background(Color(argb: window.backgroundArgb) ?? .black)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: session.state.tabTitle(of: window) ?? window.dock?.title ?? window.name))
        .modifier(actions)
        .onChange(of: window.fontSize) { pinched = nil }
        .onChange(of: pinching) { _, down in
            if !down { pinchFrom = nil }
        }
        // Not kept for long once the fingers lift
        .task(id: pinching ? nil : pinched) {
            guard !pinching, pinched != nil else { return }
            try? await Task.sleep(for: Self.pinchHeld)
            if !Task.isCancelled { pinched = nil }
        }
    }

    // On each row as well as the window, as VoiceOver offers the actions of the element it is on, a row
    private func zoomActions(reported: Int) -> ZoomActions {
        ZoomActions(
            zooms: session.zooms, name: window.name,
            steps: session.zooms.steps(window.name, current: pinched ?? reported, reported: reported),
            reported: reported)
    }

    private func pinch(reported: Int) -> some Gesture {
        MagnifyGesture()
            .updating($pinching) { _, down, _ in down = true }
            .onChanged { value in
                let from = pinchFrom ?? pinched ?? reported
                pinchFrom = from
                pinched = ConsoleZoom.clamp(
                    ConsoleMetrics.pinched(from: from, magnification: value.magnification), start: from)
            }
            .onEnded { _ in
                if let pinched { session.zooms.choose(window.name, size: pinched, reported: reported) }
            }
    }

    /// The text's font: Mudlet's own where the window is in one (`ConsoleFonts.forWindow`), else the device's monospace
    private var font: ConsoleFont { appEngine?.fonts.forWindow(window.fontFamily) ?? .device }

    private var points: CGFloat { pinched.map { CGFloat($0) } ?? (window.fontSize > 0 ? window.fontSize : 13) }

    /// A mouse wheel's turn scrolls by the rows desktop's console does, as many as fit the view counting as its screen
    /// for Control's half a screen
    private func turned(_ notches: Double, shift: Bool, control: Bool, text: WindowText, reader: ScrollViewProxy) {
        let rowHeight = ConsoleMetrics.cell(font, points: points).height
        guard rowHeight > 0, visibleHeight > 0 else { return }
        let screenRows = max(Int(visibleHeight / rowHeight), 1)
        let rows = wheel.rows(notches: notches, shift: shift, control: control, screenRows: screenRows)
        wheelMoved = false
        switch follow.wheelTurned(text, top: topRow, rows: rows, screenRows: screenRows, atEnd: atEnd) {
        case .top(let row):
            wheelMoved = rows > 0
            // Kept at once, as a quick turn's next notch may come before the scroll view reports where it went
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { topRow = row }
            scroll(reader, to: row, anchor: .top)
        case .end:
            if let last = text.lastRowID { scroll(reader, to: last, anchor: .bottom) }
        case nil:
            break
        }
    }

    /// The app's own scroll, never animated, even within an animated change, as the keyboard's showing: an animated
    /// scroll is taken for the player's
    private func scroll(_ reader: ScrollViewProxy, to row: Int, anchor: UnitPoint) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { reader.scrollTo(row, anchor: anchor) }
    }

    /// The scheme of the URLs a row's links carry, which the row's own OpenURLAction takes, so that none leaves the app
    static let linkScheme = "mudlet-console-link"

    /// A row's text in its runs' colours and attributes; a run's background of -1 is the window's own
    static func attributed(_ row: WindowText.Row, face: ConsoleFace? = nil) -> AttributedString {
        // Blanks where the game conceals it, as a link is drawn in the tint, whatever its run's colour
        let words = ConsoleLinks.concealed(row.text, runs: row.runs)
        var text = AttributedString(words)
        let utf16 = words.utf16
        for run in row.runs {
            guard run.length > 0, run.start >= 0, run.start + run.length <= utf16.count,
                let lower = utf16.index(utf16.startIndex, offsetBy: run.start).samePosition(in: words),
                let upper = utf16.index(utf16.startIndex, offsetBy: run.start + run.length).samePosition(in: words),
                let range = Range(lower..<upper, in: text)
            else { continue }
            if run.fg >= ColorRun.rgbFlag { text[range].foregroundColor = Color(rgb: run.fg) }
            if run.bg >= ColorRun.rgbFlag { text[range].backgroundColor = Color(rgb: run.bg) }
            if run.link != 0 { text[range].link = URL(string: "\(Self.linkScheme):\(run.link)") }
            if run.attributes.contains(.concealed) { continue }
            if run.attributes.contains(.underline) { text[range].underlineStyle = Text.LineStyle.single }
            let bold = run.attributes.contains(.bold)
            let italic = run.attributes.contains(.italic)
            if let font = face?.styled(bold: bold, italic: italic) {
                text[range].font = font
            } else if bold || italic {
                var intent = InlinePresentationIntent()
                if bold { intent.insert(.stronglyEmphasized) }
                if italic { intent.insert(.emphasized) }
                text[range].inlinePresentationIntent = intent
            }
            if run.attributes.contains(.strikeOut) { text[range].strikethroughStyle = Text.LineStyle.single }
        }
        return text
    }
}

/// A row of a script's console: its text, whose links a tap follows and a long press opens the menu of, and which
/// VoiceOver offers as actions, as the link is too small a target to touch by itself. The engine is asked about each
/// link as the row shows, as a followed link turns visited and comes as new text
struct ConsoleRowView: View {
    let session: ScriptWindowsSession
    let window: String
    let row: WindowText.Row

    @Environment(\.unsentLinks) private var unsentLinks
    @Environment(\.consoleFace) private var face

    var body: some View {
        let ids = Array(Set(row.runs.map(\.link).filter { $0 != 0 })).sorted()
        let asked = ids.compactMap { id in session.link(window: window, id: id).map { (id, $0) } }
        // A concealed link is blanks no tap or action reaches, as the main console's
        let links = asked.filter { !$0.1.concealed }
        let row = Self.concealing(Set(asked.filter { $0.1.concealed }.map(\.0)), in: row)
        Text(ConsoleWindowView.attributed(row, face: face))
            .environment(
                \.openURL,
                OpenURLAction { url in
                    guard url.scheme == ConsoleWindowView.linkScheme,
                        let id = Int(url.absoluteString.split(separator: ":").last ?? "")
                    else { return .discarded }
                    if links.first(where: { $0.0 == id })?.1.disabled != true {
                        follow(id)
                    }
                    return .handled
                }
            )
            .contextMenu {
                ForEach(links.filter { $0.1.menu }, id: \.0) { id, link in
                    Section {
                        ForEach(Array(link.items.enumerated()), id: \.offset) { index, item in
                            if !item.separator {
                                Button {
                                    follow(id, item: index)
                                } label: {
                                    Text(verbatim: item.label)
                                }
                                .disabled(!item.enabled)
                            }
                        }
                    } header: {
                        Text(verbatim: link.menuTitle)
                    }
                }
            }
            .accessibilityActions {
                ForEach(links.filter { !$0.1.disabled }, id: \.0) { id, link in
                    let words = ConsoleLinks.linkLabel(link, text: Self.text(of: id, in: row))
                    let blank = words.trimmingCharacters(in: .whitespaces).isEmpty
                    Button {
                        follow(id)
                    } label: {
                        Text(.windowsFollowLink(blank ? String(localized: .consoleLinkHidden) : words))
                    }
                }
            }
    }

    private func follow(_ id: Int, item: Int? = nil) {
        if session.followLink(window: window, id: id, item: item) { unsentLinks?.add() }
    }

    /// The row with the links of ids concealed, and no longer links
    static func concealing(_ ids: Set<Int>, in row: WindowText.Row) -> WindowText.Row {
        guard !ids.isEmpty else { return row }
        var row = row
        for i in row.runs.indices where ids.contains(row.runs[i].link) {
            row.runs[i].attributes.insert(.concealed)
            row.runs[i].link = 0
        }
        return row
    }

    /// What of the row the link's runs hold
    static func text(of id: Int, in row: WindowText.Row) -> String {
        let utf16 = Array(ConsoleLinks.concealed(row.text, runs: row.runs).utf16)
        return row.runs.filter { $0.link == id && $0.start >= 0 && $0.start + $0.length <= utf16.count }
            .map { String(decoding: utf16[$0.start..<($0.start + $0.length)], as: UTF16.self) }
            .joined()
    }
}

extension Color {
    /// From a ColorRun's 0xRRGGBB, its flag ignored
    init(rgb: Int) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255)
    }

    /// From 0xAARRGGBB, or nil for none
    init?(argb: Int?) {
        guard let argb else { return nil }
        self.init(
            red: Double((argb >> 16) & 0xFF) / 255, green: Double((argb >> 8) & 0xFF) / 255,
            blue: Double(argb & 0xFF) / 255, opacity: Double((argb >> 24) & 0xFF) / 255)
    }
}

/// A script's command line: Enter sends what it holds to its window's scripts; what a script sets it to shows once
struct WindowCommandLineView: View {
    let session: ScriptWindowsSession
    let name: String
    @State private var text = ""

    var body: some View {
        TextField(text: $text) {
            Text(.windowsCommandLine(name))
        }
        .accessibilityLabel(Text(.windowsCommandLine(name)))
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .submitLabel(.send)
        .onSubmit {
            session.sendWindowCommandLine(name, text: text)
            text = ""
        }
        .onChange(of: session.commandLines[name], initial: true) { _, set in
            guard let set else { return }
            text = set
            session.commandLineShown(name)
        }
    }
}

/// A script's text box: what the player types is the engine's once it is sent, before anything that may run a
/// script; a read-only one only shows its text
struct TextBoxView: View {
    let session: ScriptWindowsSession
    let window: ScriptWindowInfo
    @State private var text = ""
    @FocusState private var focused: Bool
    /// Whether the session was told the player entered the box and not yet that they left it
    @State private var inBox = false

    var body: some View {
        let box = session.state.textBoxes[window.name]
        let name = Text(verbatim: box.flatMap { $0.placeholder.isEmpty ? nil : $0.placeholder } ?? window.name)
        let readOnly = box?.readOnly ?? true
        // What a read-only box shows is the script's alone: text may still hold what the player typed before
        let shown = readOnly ? box?.text ?? "" : text
        Group {
            if readOnly {
                // Text, not a disabled editor, which VoiceOver reads as dimmed and which cannot be selected from. The
                // text keeps its own content as its label, so VoiceOver's rotor moves through the text, not the name,
                // which the scroll view gives as the container's
                ScrollView {
                    Text(verbatim: shown)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(8)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(name)
            } else {
                TextEditor(text: $text)
                    .focused($focused)
                    .accessibilityLabel(name)
            }
        }
        .font(.body)
        .overlay(alignment: .topLeading) {
            if shown.isEmpty, let placeholder = box?.placeholder, !placeholder.isEmpty {
                Text(verbatim: placeholder).foregroundStyle(.secondary).padding(8).allowsHitTesting(false)
            }
        }
        .onChange(of: box?.text, initial: true) { _, script in
            // A script's text replaces what shows only while the player is not typing in it, nor has typing the
            // engine refused that is still to be sent
            if let script, !focused { text = session.pendingTyping(window.name) ?? script }
        }
        .onChange(of: text) { _, typed in
            // Not what leaving the box shows, though the focus may not have moved yet
            if focused, inBox { session.typing(window.name, typed) }
        }
        // A box that goes while the player is in it, as its pane closes, is left all the same, once, whether its
        // focus changes first or not
        .onDisappear { leave() }
        .onChange(of: focused) { _, now in
            if now {
                inBox = true
                session.textBoxEntered(window.name)
            } else {
                leave()
            }
        }
    }

    private func leave() {
        guard inBox else { return }
        inBox = false
        // What a script set while the player was in the box shows once the player leaves it
        if let kept = session.textBoxLeft(window.name) { text = kept }
    }
}

/// Where a script's console is scrolled to, and whether that is the end of its rows, in points, as a row wider than the
/// view wraps and the rows' count does not tell where the end is
private struct ScrollEnd: Equatable {
    let offset: Double
    let atEnd: Bool
}

/// A two-finger double tap, which SwiftUI's gestures cannot count fingers for
private struct TwoFingerDoubleTap: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer()
        recognizer.numberOfTouchesRequired = 2
        recognizer.numberOfTapsRequired = 2
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { action() }
    }
}

/// VoiceOver's actions on a console the player may zoom, as Android's TalkBack ones: a point larger or smaller, and a
/// reset to its scripts' size once the player chose one
private struct ZoomActions: ViewModifier {
    let zooms: ConsoleZooms
    let name: String
    let steps: ConsoleZooms.Steps?
    let reported: Int

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if let larger = steps?.larger {
                Button(.windowsTextLarger) { zooms.choose(name, size: larger, reported: reported) }
            }
            if let smaller = steps?.smaller {
                Button(.windowsTextSmaller) { zooms.choose(name, size: smaller, reported: reported) }
            }
            if steps?.resets == true {
                Button(.windowsTextReset) { zooms.reset(name, reported: reported) }
            }
        }
    }
}
