import MudletCore
import SwiftUI
import UIKit

/// The profile's error console (Android's ErrorConsoleScreen): each Lua error, printError() and debugc() its scripts
/// raised since it loaded or was cleared, the newest at the foot, with what raised it. An entry whose item the library
/// has opens that item's page, at the line of its Lua where the entry names one. The list goes to each new one while its end is in view. Scrolled back, it stays where it
/// is, and what comes is next to be read at its end. VoiceOver says each new error once while it shows, and of several
/// how many came.
struct ErrorConsoleView: View {
    let errors: ErrorConsole
    let library: ScriptLibrary
    @Binding var path: [ScriptRoute]
    /// What the list shows: the console's entries and, while the player reads, those it has dropped since. Past what it
    /// keeps, it drops its oldest for each new one, which would move the rows below
    @State private var rows: [ErrorConsoleEntry]
    @State private var follower = ListFollower()
    /// How many rows there were as the player left the list's end, or as a full list was given what it had left out
    @State private var readFrom = 0
    /// The n of the newest entry when the console came up, or that VoiceOver was last told of
    @State private var told: Int64 = 0
    @State private var appeared = false

    init(errors: ErrorConsole, library: ScriptLibrary, path: Binding<[ScriptRoute]>) {
        self.errors = errors
        self.library = library
        _path = path
        _rows = State(initialValue: errors.entries)
    }

    /// The newest entry and whose it is: another run of the game's numbers its own from 1, and may be at the same n. And
    /// how many there are: those from before it was read come in front of what came since
    private struct Newest: Equatable {
        let console: ObjectIdentifier
        let clears: Int
        let count: Int
        let n: Int64?
    }

    private var newest: Newest {
        Newest(
            console: ObjectIdentifier(errors), clears: errors.clears, count: errors.entries.count,
            n: errors.entries.last?.n)
    }

    var body: some View {
        ScrollViewReader { reader in
            List(rows, id: \.n) { entry in
                Group {
                    if let key = ErrorConsole.item(entry) {
                        NavigationLink(value: entry.line > 0 ? ScriptRoute.lua(key, line: entry.line) : .item(key)) {
                            EntryView(entry: entry)
                        }
                        .opensOnReturn()
                    } else {
                        EntryView(entry: entry)
                    }
                }
                .followed(by: follower)
            }
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView {
                        Text(.errorsEmpty)
                    }
                }
            }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: { _ in
                follower.roomChanged()
            }
            .onAppear {
                told = errors.entries.last?.n ?? 0
                addNew()
                if follower.follows { errors.markSeen() }
                // At once: the follower finds the list by its first rows, which would be seen before
                if !appeared, let last = rows.last { reader.scrollTo(last.n, anchor: .bottom) }
                appeared = true
            }
            .onChange(of: follower.follows) { _, follows in
                if !follows {
                    readFrom = rows.count
                } else if isFull, !news.isEmpty {
                    // What a full list left out is next to be read
                    follower.stay()
                    rows += news
                    readFrom = rows.count
                }
            }
            // What comes while the player reads is not seen until they are at the list's end
            .onChange(of: follower.follows ? newest : nil) { _, newest in
                if follower.follows, newest?.n != nil { errors.markSeen() }
            }
            .onChange(of: newest) { old, now in
                // Emptied, or another run of the game's, whose engine numbers from 1 again: none of these is known
                if old.console != now.console || old.clears != now.clears || now.n.map({ $0 < told }) == true {
                    told = 0
                    startAgain()
                    follower.follow()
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
    /// the player is not reading them and has no finger on them
    private func addNew() {
        if let first = errors.entries.first?.n, let shown = rows.first?.n, first < shown {
            startAgain()
            return
        }
        guard follower.follows || !isFull else { return }
        rows += news
        if follower.follows, !follower.isTouched, rows.count > 2 * errors.entries.count { startAgain() }
    }

    /// Shows what the console has
    private func startAgain() {
        follower.rowsGo()
        rows = errors.entries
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
            .labelStyle(WholeWordsLabelStyle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(errors.unseen > 0 ? Text(.errorsUnseen(errors.unseen)) : Text(verbatim: ""))
    }
}
