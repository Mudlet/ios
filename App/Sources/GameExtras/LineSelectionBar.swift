import MudletCore
import SwiftUI
import UIKit

/// The bar over the main console while lines of it are selected with the mouse (`place.selection`), for the toolbar
/// Android floats over them: how many, and Copy (⌘C, or each of copyRequests, the input line's ⌘C), Share, Select all,
/// Put on command line, Make a trigger of one line, with makeTrigger, and Stop selecting (Esc). As in
/// `SelectLinesSheet`, copying, putting them on the command line and making a trigger end the selection, and too much
/// text for one copy says so and keeps it, to be made shorter. Without takesEscape, while the console's caret has the
/// keys, Esc comes to the console, which ends the selection.
struct LineSelectionBar: View {
    let game: GameSession
    let place: ConsolePlace
    var copyRequests = 0
    var takesEscape = true
    /// Opens the page that makes a trigger from the line's text; nil where there is none
    var makeTrigger: ((String) -> Void)?

    // What Share gives: joining thousands of lines for each line that comes would hold up the game's text
    @State private var shared: String?
    @State private var tooLong = false

    var body: some View {
        let picked = SelectedLines(shown, place.selection)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                count(picked)
                Spacer()
                buttons(picked)
            }
            VStack(alignment: .leading, spacing: 0) {
                count(picked)
                HStack(spacing: 4) { buttons(picked) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal)
        .background(.bar)
        .onChange(of: sharedFrom(picked), initial: true) { shared = picked.text }
        .onChange(of: place.selection, initial: true) { _, now in
            guard now != nil else { return }
            announce(.selectLinesCount(SelectedLines(shown, now).lines.count))
        }
        // Lines a script deleted or a clear took leave nothing to select
        .onChange(of: picked.lines.isEmpty, initial: true) { _, empty in
            if empty { place.selection = nil }
        }
        .onChange(of: copyRequests) { copy() }
        .alert(Text(.selectLinesTooLong), isPresented: $tooLong) {
            Button(role: .cancel) {
                tooLong = false
            } label: {
                Text(.gameOk)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lineSelection")
    }

    private var shown: [ConsoleLine] {
        SelectedLines.shown(game.lines, tail: game.tailLine, linesAdded: game.linesAdded)
    }

    /// What the selected lines' text changes with
    private struct SharedFrom: Equatable {
        let selection: LineSelection?
        let first: Int?
        let count: Int
        let rewrites: Int
        let tail: String?
    }

    private func sharedFrom(_ picked: SelectedLines) -> SharedFrom {
        SharedFrom(
            selection: place.selection, first: picked.lines.first?.id, count: picked.lines.count,
            rewrites: game.rewrites, tail: picked.lines.last?.id == game.linesAdded ? game.tailLine?.text : nil)
    }

    private func count(_ picked: SelectedLines) -> some View {
        Text(.selectLinesCount(picked.lines.count))
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func buttons(_ picked: SelectedLines) -> some View {
        let items = picked.items(place.selection)
        Group {
            button("doc.on.doc", .selectLinesCopy, action: copy)
                .keyboardShortcut("c", modifiers: .command)
            // The share sheet takes its text when it opens, so too long a text is a button that says so instead
            if let text = shared {
                ShareLink(item: text) { label("square.and.arrow.up", .selectLinesShare) }
            } else {
                button("square.and.arrow.up", .selectLinesShare) { tooLong = true }
            }
            button("checklist.checked", .selectLinesSelectAll) { place.selection = picked.all }
                .keyboardShortcut("a", modifiers: .command)
                .disabled(!items.contains(.selectAll))
            // While the game hides input the command line is a password field, which the lines must not go into
            button("text.insert", .selectLinesToCommandLine) {
                handOver { game.commandLineRequest = LineSelection.commandLineText($0) }
            }
            .disabled(game.hidesInput)
            if let makeTrigger {
                button("bolt", .selectLinesMakeTrigger) {
                    guard let line = picked.triggerLine else { return }
                    place.selection = nil
                    makeTrigger(line)
                }
                .disabled(!items.contains(.makeTrigger))
            }
            button("xmark", .selectLinesStop) { place.selection = nil }
                .keyboardShortcut(takesEscape ? KeyboardShortcut.cancelAction : nil)
        }
        .labelStyle(.iconTarget)
        .buttonStyle(.borderless)
    }

    private func button(_ symbol: String, _ title: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button(action: action) { label(symbol, title) }
    }

    private func label(_ symbol: String, _ title: LocalizedStringResource) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
        }
    }

    private func copy() {
        handOver { text in
            UIPasteboard.general.string = text
            announce(.selectLinesCopied)
        }
    }

    private func handOver(_ to: (String) -> Void) {
        guard place.selection != nil else { return }
        guard let text = SelectedLines(shown, place.selection).text else {
            tooLong = true
            return
        }
        place.selection = nil
        to(text)
    }

    private func announce(_ text: LocalizedStringResource) {
        AccessibilityNotification.Announcement(String(localized: text)).post()
    }
}
