import MudletCore
import SwiftUI
import UIKit

/// The game's lines, whole lines picked as Android's selection of the main console's lines picks them
/// (`ui/game/ConsoleSelection.kt`), then copied, shared or put on the command line. A sheet of its own over
/// `GameSession.lines` and its prompt not ended yet, so it holds whatever draws the console.
///
/// A tap on a line selects it, and once some are selected, takes the selection from the line it began on to that one,
/// as Android's handles and TalkBack's "Select to here" do. A line's context menu and VoiceOver's actions on it have
/// Select from here, Select to here and Stop selecting. Copy (⌘C) and Put on command line close the sheet, as each ends
/// Android's selection; too much text for Android to copy at once says so and keeps the selection, to be made shorter.
/// Make a trigger, of one line that reads text, closes it too, for the page that makes it. Select all (⌘A) is off once
/// every line is selected. VoiceOver says how many lines are selected as it changes. Lines numbered by their
/// `ConsoleLine.id`, so the selection stays on its lines as new ones come.
struct SelectLinesSheet: View {
    let game: GameSession
    /// Each of the input line's ⌘C and ⌘A, which has the focus under the sheet where a keyboard came since it opened
    var copyRequests = 0
    var selectAllRequests = 0
    /// Opens the page that makes a trigger from the line's text once the sheet has gone
    let makeTrigger: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppEngine.self) private var appEngine: AppEngine?
    /// The body text's size, which Dynamic Type scales
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 17
    @State private var selection: LineSelection?
    @State private var tooLong = false
    @State private var cover = CoverProbe()
    /// The player has scrolled the list or selected in it, which keeps it where it is from then on
    @State private var placeKept = false
    @State private var listHeight: CGFloat = 0
    /// The line the list was taken to as it opened, the newest then, which a later height keeps at the bottom
    @State private var openedAt: ConsoleLine.ID?

    var body: some View {
        let rows = shown
        let picked = SelectedLines(rows, selection)
        NavigationStack {
            ScrollViewReader { proxy in
                List(rows) { line in
                    row(line, selected: selection?.contains(Int64(line.id)) == true)
                }
                .listStyle(.plain)
                .onScrollPhaseChange { _, phase in
                    // VoiceOver's and a keyboard's scrolls are `.animating`; `scrollTo` below is in no phase, and a
                    // finger only resting on the list, `.tracking`, has not scrolled it
                    if phase != .idle, phase != .tracking { placeKept = true }
                }
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    listHeight = $0
                }
                // Asked for until the sheet has kept its size for half a second: an iPad's drops a scroll asked for as
                // it opens, and where the list is cannot be asked, as its scroll geometry goes on giving a height the
                // sheet had while it opened
                .task(id: listHeight) {
                    for _ in 0..<10 {
                        // The line may have gone since, for good or as a prompt drawn again does
                        let rows = shown
                        let last = openedAt.flatMap { at in rows.last { $0.id <= at } } ?? rows.last
                        guard !placeKept, let last else { return }
                        if openedAt == nil { openedAt = last.id }
                        proxy.scrollTo(last.id, anchor: .bottom)
                        guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                    }
                }
            }
            .navigationTitle(title(picked))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Shrunk to the room Stop selecting and Done leave it at the largest text sizes, where the bar's own
                // title is cut
                ToolbarItem(placement: .principal) {
                    title(picked)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .cancellationAction) {
                    if selection != nil {
                        Button {
                            selection = nil
                        } label: {
                            Text(.selectLinesStop)
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.selectLinesDone)
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    actions(picked)
                }
            }
        }
        // With a hardware keyboard iPadOS closes a sheet by Esc itself, ahead of that button. While lines are selected it
        // is Done that closes this one
        .interactiveDismissDisabled(selection != nil && PadConditions.shared.hardwareKeyboard)
        .onChange(of: selection) { _, now in
            guard now != nil else { return }
            placeKept = true
            announce(.selectLinesCount(SelectedLines(shown, now).lines.count))
        }
        // Not under the share sheet or the alert, whose key it then is
        .onChange(of: copyRequests) {
            if !cover.covered { copy() }
        }
        .onChange(of: selectAllRequests) {
            if !cover.covered { selection = picked.all ?? selection }
        }
        .coverProbe(cover)
        // Lines a script deleted or a clear took leave nothing to select, which ends it, as on Android
        .onChange(of: picked.lines.isEmpty) { _, empty in
            if empty { selection = nil }
        }
        .alert(Text(.selectLinesTooLong), isPresented: $tooLong) {
            Button(role: .cancel) {
                tooLong = false
            } label: {
                Text(.gameOk)
            }
        }
        .accessibilityIdentifier("selectLines")
        .background {
            // Esc, for one button and then for the other: not theirs, as a bar's button given a shortcut while it shows
            // does not take it. Nor by their names, as a UI test finds it too, though VoiceOver does not
            Button {
                if selection == nil { dismiss() } else { selection = nil }
            } label: {
                Text(.selectLinesTitle)
            }
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func title(_ picked: SelectedLines) -> Text {
        selection == nil ? Text(.selectLinesTitle) : Text(.selectLinesCount(picked.lines.count))
    }

    private var shown: [ConsoleLine] {
        SelectedLines.shown(game.lines, tail: game.tailLine, linesAdded: game.linesAdded)
    }

    private func row(_ line: ConsoleLine, selected: Bool) -> some View {
        let number = Int64(line.id)
        return Button {
            selection = selection?.extendTo(number) ?? LineSelection(number, number)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                Text(verbatim: line.text.isEmpty ? " " : line.text)
                    .font((appEngine?.fonts.current ?? .device).font(size: textSize))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ReachedByKeys())
        .buttonStyle(.plain)
        .listRowBackground(selected ? Color.accentColor.opacity(0.15) : Color.clear)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(selection == nil ? Text(.selectLinesFromHint) : Text(.selectLinesToHint))
        .accessibilityActions { lineActions(number) }
        .contextMenu { lineActions(number) }
        // As in the console: an empty line says nothing
        .accessibilityHidden(line.text.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    @ViewBuilder private func lineActions(_ number: Int64) -> some View {
        Button {
            selection = LineSelection(number, number)
        } label: {
            Text(.selectLinesFrom)
        }
        if let current = selection {
            Button {
                selection = current.extendTo(number)
            } label: {
                Text(.selectLinesTo)
            }
            Button {
                selection = nil
            } label: {
                Text(.selectLinesStop)
            }
        }
    }

    @ViewBuilder private func actions(_ picked: SelectedLines) -> some View {
        let items = picked.items(selection)
        Button {
            copy()
        } label: {
            Label {
                Text(.selectLinesCopy)
            } icon: {
                Image(systemName: "doc.on.doc")
            }
        }
        .keyboardShortcut("c", modifiers: .command)
        .disabled(!items.contains(.copy))
        Spacer()
        // The share sheet takes its text when it opens, so too long a text is a button that says so instead
        if items.contains(.share), let text = picked.text {
            ShareLink(item: text) { shareLabel }
        } else {
            Button {
                tooLong = true
            } label: {
                shareLabel
            }
            .disabled(!items.contains(.share))
        }
        Spacer()
        Button {
            selection = picked.all
        } label: {
            Label {
                Text(.selectLinesSelectAll)
            } icon: {
                Image(systemName: "checklist.checked")
            }
        }
        .keyboardShortcut("a", modifiers: .command)
        .disabled(!items.contains(.selectAll))
        Spacer()
        // While the game hides input the command line is a password field, which the lines must not go into
        Button {
            handOver { text in
                game.commandLineRequest = LineSelection.commandLineText(text)
                dismiss()
            }
        } label: {
            Label {
                Text(.selectLinesToCommandLine)
            } icon: {
                Image(systemName: "text.insert")
            }
        }
        .disabled(!items.contains(.toCommandLine) || game.hidesInput)
        Spacer()
        Button {
            guard let line = picked.triggerLine else { return }
            makeTrigger(line)
            dismiss()
        } label: {
            Label {
                Text(.selectLinesMakeTrigger)
            } icon: {
                Image(systemName: "bolt")
            }
        }
        .disabled(!items.contains(.makeTrigger))
    }

    private var shareLabel: some View {
        Label {
            Text(.selectLinesShare)
        } icon: {
            Image(systemName: "square.and.arrow.up")
        }
    }

    private func copy() {
        handOver { text in
            UIPasteboard.general.string = text
            announce(.selectLinesCopied)
            dismiss()
        }
    }

    private func handOver(_ to: (String) -> Void) {
        guard selection != nil else { return }
        guard let text = SelectedLines(shown, selection).text else {
            tooLong = true
            return
        }
        to(text)
    }

    private func announce(_ text: LocalizedStringResource) {
        AccessibilityNotification.Announcement(String(localized: text)).post()
    }
}

/// The lines of a selection among the game's lines, numbered by their ids, which a deleted line leaves a gap in
struct SelectedLines {
    /// The selected lines that are still there, oldest first
    let lines: ArraySlice<ConsoleLine>
    private let firstLine: Int64
    private let count: Int

    /// The game's lines, then its prompt not ended yet, numbered as the line it becomes once ended, as Android's
    /// tail is, so a selection of it stays on that line
    static func shown(_ lines: [ConsoleLine], tail: ConsoleLine?, linesAdded: Int) -> [ConsoleLine] {
        guard let tail else { return lines }
        return lines + [
            ConsoleLine(
                id: linesAdded, text: tail.text, runs: tail.runs, isPrompt: tail.isPrompt, lineId: 0, time: tail.time)
        ]
    }

    init(_ all: [ConsoleLine], _ selection: LineSelection?) {
        let first = all.first?.id ?? 0
        firstLine = Int64(first)
        count = all.last.map { $0.id - first + 1 } ?? 0
        lines =
            selection.map { all[Self.place(of: $0.first, in: all)..<Self.place(of: $0.last + 1, in: all)] } ?? []
    }

    /// Where the first line numbered number or above is. Halved to, as the ids only go up: this is asked for each new
    /// line while some are selected.
    private static func place(of number: Int64, in all: [ConsoleLine]) -> Int {
        var (low, high) = (0, all.count)
        while low < high {
            let middle = (low + high) / 2
            if Int64(all[middle].id) < number { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// The lines joined as desktop's copy joins them; nil when longer than Android copies at once
    var text: String? {
        LineSelection.copiedLines(LineSelection(0, Int64(lines.count) - 1), firstLine: 0, count: lines.count) {
            lines[lines.startIndex + $0].text
        }
    }

    /// Every line
    var all: LineSelection? { LineSelection.allLines(firstLine: firstLine, count: count) }

    /// The text a trigger can be made from: of the one line selected, unless it is blank, which matches nothing
    var triggerLine: String? {
        guard lines.count == 1, let text = lines.first?.text, ConsoleLineMenu.offered(for: text) else { return nil }
        return text
    }

    /// What the sheet's bar offers for selection: with none, Select all alone
    func items(_ selection: LineSelection?) -> [SelectionItem] {
        guard let selection else { return count > 0 ? [.selectAll] : [] }
        return LineSelection.selectionItems(
            selection, firstLine: firstLine, count: count, oneTriggerLine: triggerLine != nil)
    }
}

/// The sheet over the game screen, and a hardware keyboard's keys while it shows: iPadOS leaves them with the field typed
/// in under it, as under the switcher's popover
struct SelectLinesPresenter: ViewModifier {
    @Binding var shown: Bool
    /// Not `shown`, which stays set where SwiftUI drops the sheet for another presentation
    @Binding var up: Bool
    let game: GameSession
    /// The game screen's
    let cover: CoverProbe
    let copyRequests: Int
    let selectAllRequests: Int
    let makeTrigger: (String) -> Void
    /// The scripts, with the trigger's page, are over the game screen
    let scriptsUp: Bool
    /// Gives the keys to the line, or to the map in front of it: the field they were taken from is no more, as a password
    /// is asked for in its place, or there was none, as with the console's caret, which ends as a line of the sheet takes
    /// the focus
    let toGame: () -> Void

    @State private var keyboard = SwitcherKeyboard()
    /// The line picked for a trigger, whose page can come up only once the sheet has gone
    @State private var triggerLine: String?
    /// The game has its keys back once the trigger's page has gone: before, it and what gives them would race
    @State private var keysWait = false
    /// `scriptsUp`, as it is once a task here has waited
    @State private var pageUp = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $shown) {
                if let line = triggerLine {
                    triggerLine = nil
                    keysWait = true
                    makeTrigger(line)
                    Task {
                        // Dropped, as where a question that waited for the sheet to go comes up in its place
                        try? await Task.sleep(for: .seconds(2))
                        if !pageUp { giveWaitingKeysBack() }
                    }
                } else {
                    giveKeysBack()
                }
            } content: {
                SelectLinesSheet(
                    game: game, copyRequests: copyRequests, selectAllRequests: selectAllRequests,
                    makeTrigger: { triggerLine = $0 }
                )
                .onAppear {
                    up = true
                    // Not as it is asked for: one dropped is not dismissed either, and would keep the keys
                    // And not with VoiceOver, which goes over the lines by its own keys: the field's focus coming
                    // back would cut off what it says of the lines copied
                    if !voiceOver { keyboard.lend(from: cover, listShown: true) }
                }
                .onDisappear { up = false }
            }
            .onChange(of: scriptsUp) {
                pageUp = scriptsUp
                if !scriptsUp { giveWaitingKeysBack() }
            }
    }

    private func giveWaitingKeysBack() {
        guard keysWait else { return }
        keysWait = false
        giveKeysBack()
    }

    private func giveKeysBack() {
        if keyboard.owed {
            keyboard.giveBack(over: cover, listShown: true, closing: { false }, gone: toGame)
        } else if cover.typingInWindow == nil {
            toGame()
        }
    }
}
