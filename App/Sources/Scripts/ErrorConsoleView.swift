import MudletCore
import SwiftUI
import UIKit

/// The profile's error console (Android's ErrorConsoleScreen): each Lua error, printError() and debugc() its scripts
/// raised since it loaded or was cleared, the newest at the foot, with what raised it. An entry whose item the library
/// has opens that item's page. The list goes to each new one while its end is in view. Scrolled back, it stays as it is
/// until the player is at its end again. VoiceOver says each new error once while it shows, and of several how many came.
@MainActor @Observable final class ErrLook {
    static let shared = ErrLook()
    var lines: [String] = []
    static func say(_ s: String) {
        shared.lines.append(String(format: "%.2f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100)) + s)
        if shared.lines.count > 220 { shared.lines.removeFirst() }
    }
    static let variant = UserDefaults.standard.integer(forKey: "errVariant")
}

struct PhaseDirect: ViewModifier {
    func body(content: Content) -> some View {
        if ErrLook.variant >= 2 {
            content.onScrollPhaseChange { _, phase in ErrLook.say("DIRECT phase \(phase)") }
        } else {
            content
        }
    }
}

struct WheelIf: ViewModifier {
    let turned: () -> Void
    func body(content: Content) -> some View {
        if ErrLook.variant % 2 == 1 { content } else { content.gesture(WheelTurn { turned() }) }
    }
}

struct ErrorConsoleView: View {
    let errors: ErrorConsole
    let library: ScriptLibrary
    @Binding var path: [ScriptRoute]
    /// What there was as the player scrolled back: past what it keeps, the console drops its oldest entry for each new
    /// one, which would move those below it
    @State private var held: [ErrorConsoleEntry]?
    @State private var playerScrolls = false
    @State private var atEnd = true
    /// The mouse wheel's last notch, for as long as the list may still move by it
    @State private var notch: UUID?
    /// The app's own last scroll, for as long as the list may still move for it: rows turn out lower than it guessed, or
    /// the oldest goes as one comes
    @State private var settling: UUID?
    /// The n of the newest entry when the console came up, or that VoiceOver was last told of
    @State private var told: Int64 = 0

    private var shown: [ErrorConsoleEntry] { held ?? errors.entries }

    /// The newest entry and whose it is: another run of the game's numbers its own from 1, and may be at the same n
    private struct Newest: Equatable {
        let console: ObjectIdentifier
        let clears: Int
        let n: Int64?
    }

    private var newest: Newest {
        Newest(console: ObjectIdentifier(errors), clears: errors.clears, n: errors.entries.last?.n)
    }

    /// How the list lies in its view: its height, the view's, how much of the list is above and below that, and the
    /// newest entry it shows
    private struct Extent: Equatable {
        let height, room, above, below: CGFloat
        let newest: Int64?

        init(_ list: ScrollGeometry, newest: Int64?) {
            height = list.contentSize.height
            room = list.containerSize.height - list.contentInsets.top - list.contentInsets.bottom
            above = list.visibleRect.minY
            below = height - list.visibleRect.maxY
            self.newest = newest
        }

        /// Whether the player moved the list back: its height may change with that, as rows are drawn that it guessed
        func isBack(from was: Extent) -> Bool { newest == was.newest && room == was.room && above < was.above }

        /// Within a row: the arrows and VoiceOver go to the last one, not to the list's margin under it, which does
        /// not grow with the text, and the rows' heights are the list's guess until each is drawn
        var atEnd: Bool { below <= 60 }
    }

    var body: some View {
        ScrollViewReader { reader in
            List(shown, id: \.n) { entry in
                if let key = ErrorConsole.item(entry) {
                    NavigationLink(value: ScriptRoute.item(key)) {
                        EntryView(entry: entry)
                    }
                    .opensOnReturn()
                } else {
                    EntryView(entry: entry)
                }
            }
            .modifier(PhaseDirect())
            .overlay {
                if shown.isEmpty {
                    ContentUnavailableView {
                        Text(.errorsEmpty)
                    }
                }
            }
            // A scroll of the player's is a touch's, VoiceOver's or a keyboard's, which animate, as the app's own does not
            .onScrollPhaseChange { _, phase, context in
                ErrLook.say("phase \(phase) below \(Int(Extent(context.geometry, newest: nil).below))")
                playerScrolls = [.interacting, .decelerating, .animating].contains(phase)
                if playerScrolls { hold() }
                if phase == .idle, Extent(context.geometry, newest: nil).atEnd { ErrLook.say("idle at end"); held = nil }
            }
            .onScrollGeometryChange(for: Extent.self) {
                Extent($0, newest: shown.last?.n)
            } action: { was, now in
                if abs(now.below - was.below) > 25 || now.newest != was.newest {
                    ErrLook.say("geo above \(Int(now.above)) below \(Int(now.below)) h \(Int(now.height)) n \(now.newest ?? 0) scrolls \(playerScrolls) held \(held != nil)")
                }
                atEnd = now.atEnd
                if playerScrolls || notch != nil { return }
                if atEnd {
                    held = nil
                } else if held != nil {
                    return
                } else if settling == nil, now.isBack(from: was) {
                    // By what has no phase, such as the scroll indicator
                    hold()
                } else {
                    // An entry came, a row turned out higher than the list had guessed, a notice took room at the foot or
                    // the view was rotated. Not settling for longer with it, or a drag without a phase would never hold
                    scrollToNewest(reader)
                }
            }
            // Whose notches may move the list without a phase, or not at all where it is at its end
            .modifier(
                WheelIf {
                    ErrLook.say("wheel")
                    hold()
                    let this = UUID()
                    notch = this
                    Task {
                        try? await Task.sleep(for: .milliseconds(300))
                        guard notch == this else { return }
                        notch = nil
                        if atEnd, !playerScrolls { held = nil }
                    }
                }
            )
            .onAppear {
                told = errors.entries.last?.n ?? 0
                if held == nil {
                    toNewest(reader)
                    errors.markSeen()
                }
            }
            .onDisappear {
                // The scroll that would say where it ended goes with the view
                playerScrolls = false
                notch = nil
                if atEnd { held = nil }
            }
            .onChange(of: shown.last?.n) { if held == nil { toNewest(reader) } }
            // What came while it was held is not seen until the list has it
            .onChange(of: held == nil ? newest : nil) { _, newest in
                if newest?.n != nil { errors.markSeen() }
            }
            .onChange(of: newest) { old, now in
                // Emptied, or another run of the game's, whose engine numbers from 1 again: none of these is known
                if old.console != now.console || old.clears != now.clears || now.n.map({ $0 < told }) == true {
                    told = 0
                    held = nil
                    toNewest(reader)
                }
                guard let last = now.n else { return }
                let news = Self.announcement(errors.entries.filter { !$0.debug && $0.n > told })
                told = last
                if let news { AccessibilityNotification.Announcement(news).post() }
            }
        }
        .navigationTitle(Text(.errorsTitle))
        .overlay(alignment: .topLeading) { LookText(held: held != nil) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        UIPasteboard.general.string = all.map { Self.copyText($0) }.joined(separator: "\n\n")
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

    private struct LookText: View {
        let held: Bool
        @State private var text = ""
        var body: some View {
            Button("look") { text = "HELD \(held)|" + ErrLook.shared.lines.joined(separator: "|") }
                .accessibilityValue(Text(verbatim: text)).accessibilityIdentifier("look")
        }
    }

    /// Keeps the list as it is; an empty one has nothing to be read
    private func hold() {
        ErrLook.say("hold was \(held != nil)")
        if held == nil, !errors.entries.isEmpty { held = errors.entries }
    }

    private func toNewest(_ reader: ScrollViewProxy) {
        let this = UUID()
        settling = this
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            if settling == this { settling = nil }
        }
        scrollToNewest(reader)
    }

    private func scrollToNewest(_ reader: ScrollViewProxy) {
        guard let last = errors.entries.last else { return }
        ErrLook.say("scrollTo \(last.n)")
        // Animated, as within a rotation's change, it would look like the player's
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { reader.scrollTo(last.n, anchor: .bottom) }
    }

    /// What the list shows, of which the console may have dropped the oldest since, and what came after
    private var all: [ErrorConsoleEntry] {
        shown + errors.entries.filter { entry in shown.last.map { entry.n > $0.n } ?? true }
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
