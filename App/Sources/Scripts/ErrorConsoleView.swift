import MudletCore
import SwiftUI
import UIKit

/// The profile's error console (Android's ErrorConsoleScreen): each Lua error, printError() and debugc() its scripts
/// raised since it loaded or was cleared, the newest at the foot, with what raised it. An entry whose item the library
/// has opens that item's page. The list goes to each new one while its end is in view. Scrolled back, it stays where it
/// is, and what comes is next to be read at its end. VoiceOver says each new error once while it shows, and of several
/// how many came.
struct ErrorConsoleView: View {
    let errors: ErrorConsole
    let library: ScriptLibrary
    @Binding var path: [ScriptRoute]
    /// What the list shows: the console's entries and, while the player reads, those it has dropped since. Past what it
    /// keeps, it drops its oldest for each new one, which would move the rows below
    @State private var rows: [ErrorConsoleEntry]
    /// Whether the list goes to each new entry
    @State private var follows = true
    /// The n of the newest entry it had gone to as the player last moved it
    @State private var wentTo: Int64?
    /// How many rows there were then, or as those a full list had left out were put in
    @State private var readFrom = 0
    /// A finger moves the list
    @State private var playerScrolls = false
    /// The list's end is in view, or was until entries came after it
    @State private var atEnd = true
    /// How the list lay as its end last was in view
    @State private var endAt: Extent?
    /// The player's last move, for as long as the list may still be about to leave its end by it
    @State private var lastMove: UUID?
    /// Counts what makes the list go to the newest again, though that is the same one
    @State private var again = 0
    /// The n of the newest entry when the console came up, or that VoiceOver was last told of
    @State private var told: Int64 = 0

    init(errors: ErrorConsole, library: ScriptLibrary, path: Binding<[ScriptRoute]>) {
        self.errors = errors
        self.library = library
        _path = path
        _rows = State(initialValue: errors.entries)
    }

    /// The newest entry and whose it is: another run of the game's numbers its own from 1, and may be at the same n
    private struct Newest: Equatable {
        let console: ObjectIdentifier
        let clears: Int
        let n: Int64?
    }

    private var newest: Newest {
        Newest(console: ObjectIdentifier(errors), clears: errors.clears, n: errors.entries.last?.n)
    }

    /// What the list goes to the newest for, each time it changes. Never at once: where rows go in the same update,
    /// UIKit ends the app for a scroll to a row that is no more
    private struct Goal: Equatable {
        let n: Int64?
        let again: Int
    }

    /// How the list lies in its view: the view's height, how much of the list is above and below it, how much is above
    /// it at its end, and the newest entry it shows. Not how far it is pulled past its end, from where it bounces back
    private struct Extent: Equatable {
        let room, above, below, end: CGFloat
        let newest: Int64?

        init(_ list: ScrollGeometry, newest: Int64?) {
            room = list.containerSize.height - list.contentInsets.top - list.contentInsets.bottom
            end = list.contentSize.height - list.visibleRect.height
            above = min(end, list.visibleRect.minY)
            below = max(0, list.contentSize.height - list.visibleRect.maxY)
            self.newest = newest
        }

        /// Whether the player moved the list back. A row that turned out lower than the list had guessed moves it back
        /// too, but its end stays as near, and so does a list that lost its oldest rows, by more than the view's height
        func isBack(from was: Extent) -> Bool {
            room == was.room && above < was.above && below > was.below && end > was.end - room
        }

        /// Whether the list is where its end was before entries came after it
        func isAtOldEnd(_ old: Extent) -> Bool { newest != old.newest && above > old.above - Self.margin }

        /// Within a row: the arrows and VoiceOver go to the last one, not to the list's margin under it, which does
        /// not grow with the text, and the rows' heights are the list's guess until each is drawn
        var atEnd: Bool { below <= Self.margin }
        static let margin: CGFloat = 60
    }

    var body: some View {
        ScrollViewReader { reader in
            List(rows, id: \.n) { entry in
                if let key = ErrorConsole.item(entry) {
                    NavigationLink(value: ScriptRoute.item(key)) {
                        EntryView(entry: entry)
                    }
                    .opensOnReturn()
                } else {
                    EntryView(entry: entry)
                }
            }
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView {
                        Text(.errorsEmpty)
                    }
                }
            }
            .onScrollGeometryChange(for: Extent.self) {
                Extent($0, newest: rows.last?.n)
            } action: { was, now in
                // Told of an entry before the list has laid out its row, and again after
                guard now.newest == was.newest else { return }
                if now.atEnd { endAt = now }
                atEnd = now.atEnd || atEnd && endAt.map(now.isAtOldEnd) == true
                if playerScrolls || lastMove != nil { return }
                if !follows {
                    if atEnd { follow() }
                } else if now.isBack(from: was) {
                    // By what ListPan has not: VoiceOver, a keyboard, the scroll indicator, a tap on the status bar
                    playerMoved()
                } else if !now.atEnd {
                    // An entry came, a row turned out higher than the list had guessed, a notice took room at the foot
                    // or the view was rotated
                    again += 1
                }
            }
            // Not onScrollPhaseChange, which tells of no swipe in this list. By geometry alone, a swipe begun as an
            // entry comes looks like the list's own move for it
            .gesture(
                ListPan { finger in
                    playerScrolls = finger
                    playerMoved()
                }
            )
            .onAppear {
                told = errors.entries.last?.n ?? 0
                addNew()
                if follows {
                    again += 1
                    errors.markSeen()
                }
            }
            .onDisappear {
                // The scroll that would say where it ended goes with the view
                playerScrolls = false
                lastMove = nil
                if atEnd { follow() }
            }
            .onChange(of: Goal(n: rows.last?.n, again: again)) { if follows { toNewest(reader) } }
            // What comes while the player reads is not seen until they are at the list's end
            .onChange(of: follows ? newest : nil) { _, newest in
                if newest?.n != nil { errors.markSeen() }
            }
            .onChange(of: newest) { old, now in
                // Emptied, or another run of the game's, whose engine numbers from 1 again: none of these is known
                if old.console != now.console || old.clears != now.clears || now.n.map({ $0 < told }) == true {
                    told = 0
                    rows = errors.entries
                    follows = true
                    again += 1
                } else {
                    addNew()
                }
                guard let last = now.n else { return }
                let news = Self.announcement(errors.entries.filter { !$0.debug && $0.n > told })
                told = last
                if let news { AccessibilityNotification.Announcement(news).post() }
            }
        }
        .navigationTitle(Text(.errorsTitle))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        UIPasteboard.general.string = (rows + news).map { Self.copyText($0) }.joined(separator: "\n\n")
                    } label: {
                        Label {
                            Text(.errorsCopyAll)
                        } icon: {
                            Image(systemName: "doc.on.doc")
                        }
                    }
                    Button(role: .destructive) {
                        errors.clear()
                    } label: {
                        Label {
                            Text(.errorsClear)
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }
                } label: {
                    Label {
                        Text(.errorsMore)
                    } icon: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .disabled(errors.entries.isEmpty)
            }
        }
    }

    /// What the list does not show yet
    private var news: [ErrorConsoleEntry] {
        errors.entries.filter { entry in rows.last.map { entry.n > $0.n } ?? true }
    }

    /// Left scrolled back, the list takes no more once twice what the console keeps came, or errors that pour in would
    /// fill the memory
    private var isFull: Bool {
        let came = rows.dropFirst(readFrom)
        return came.count >= 2 * EngineLimits.maxErrorConsoleEntries
            || came.reduce(0) { $0 + $1.message.utf8.count } >= 2 * EngineLimits.maxErrorConsoleChars
    }

    /// Puts what came at the end of the list. Those the console has dropped go once they are the more, and only while
    /// the player is not reading them
    private func addNew() {
        guard follows || !isFull else { return }
        rows += news
        if follows, rows.count > 2 * errors.entries.count { rows = errors.entries }
    }

    /// At the list's end: goes to each new entry again, or where a full list left some out, has them next to be read
    private func follow() {
        if isFull, !news.isEmpty {
            rows += news
            readFrom = rows.count
            atEnd = false
        } else if !follows {
            follows = true
            if rows.last?.n != wentTo { again += 1 }
        }
    }

    /// Leaves the list where the player puts it, unless that is its end
    private func playerMoved() {
        if follows {
            wentTo = rows.last?.n
            readFrom = rows.count
        }
        follows = false
        let this = UUID()
        lastMove = this
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard lastMove == this else { return }
            lastMove = nil
            if atEnd, !playerScrolls { follow() }
        }
    }

    private func toNewest(_ reader: ScrollViewProxy) {
        guard let last = rows.last else { return }
        // Animated, as within a rotation's change, it would look like the player's
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { reader.scrollTo(last.n, anchor: .bottom) }
    }

    /// The errors that came, in words, nil for none
    static func announcement(_ fresh: [ErrorConsoleEntry]) -> String? {
        guard let newest = fresh.last else { return nil }
        if fresh.count == 1 { return String(localized: .errorsAnnounce(newest.message)) }
        return String(
            localized: .errorsAnnounceLast(String(localized: .errorsAnnounceCount(fresh.count)), newest.message))
    }

    static func copyText(_ entry: ErrorConsoleEntry) -> String {
        [heading(entry), source(entry), entry.message].compactMap { $0 }.joined(separator: "\n")
    }

    static func heading(_ entry: ErrorConsoleEntry) -> String {
        let time = Date(timeIntervalSince1970: Double(entry.at) / 1000).formatted(date: .omitted, time: .standard)
        return String(localized: entry.debug ? LocalizedStringResource.errorsDebugAt(time) : .errorsErrorAt(time))
    }

    /// What raised it: the item and its Lua function, the event whose handler it was, and the line of its Lua
    static func source(_ entry: ErrorConsoleEntry) -> String? {
        var parts: [String] = []
        if !entry.object.isEmpty { parts.append(entry.object) }
        if !entry.function.isEmpty { parts.append(String(localized: .errorsFunction(entry.function))) }
        if !entry.event.isEmpty { parts.append(String(localized: .errorsEvent(entry.event))) }
        if entry.line > 0 { parts.append(String(localized: .errorsLine(entry.line))) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private struct EntryView: View {
        let entry: ErrorConsoleEntry

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(verbatim: ErrorConsoleView.heading(entry))
                } icon: {
                    Image(systemName: entry.debug ? "ant" : "exclamationmark.triangle")
                }
                .font(.footnote)
                .foregroundStyle(entry.debug ? Color.secondary : Color.errorText)
                if let source = ErrorConsoleView.source(entry) {
                    Text(verbatim: source).font(.footnote).foregroundStyle(.secondary)
                }
                Text(verbatim: entry.message)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The library's row for the error console, with how many errors came since it last showed, which VoiceOver reads too
struct ErrorConsoleRowLabel: View {
    let errors: ErrorConsole

    var body: some View {
        LabeledContent {
            if errors.unseen > 0 {
                Text(verbatim: min(errors.unseen, 99).formatted())
                    .font(.footnote.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .background(Color.badge, in: .capsule)
                    .accessibilityHidden(true)
            }
        } label: {
            Label {
                Text(.errorsTitle)
            } icon: {
                Image(systemName: "exclamationmark.bubble")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(errors.unseen > 0 ? Text(.errorsUnseen(errors.unseen)) : Text(verbatim: ""))
    }
}
