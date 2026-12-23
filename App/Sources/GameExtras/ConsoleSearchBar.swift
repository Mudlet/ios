import GameController
import MudletCore
import SwiftUI

/// The bar over the main console that searches its scrollback, as desktop's search box: up for older, down for newer,
/// from the line last found, which `onFound` scrolls to by its `ConsoleLine.id`. What it says is read by VoiceOver once
/// typing pauses and after each step, a find with the line's text. Command-F opens it from the game screen, or with it
/// open goes back to its field (`focusRequests`); Return steps up, as desktop's Enter, and Command-G too,
/// Shift-Command-G down, and Escape closes it, as in Apple's apps.
struct ConsoleSearchBar: View {
    let lines: SearchedLines
    @Binding var search: ConsoleSearch
    let onFound: (Int) -> Void
    let onClose: (_ hadFocus: Bool) -> Void
    /// Each change puts the focus in the field, and so does any before the bar shows. With none, a bar that comes back
    /// with its game leaves the focus, and the keyboard, as they are.
    var focusRequests = 0
    /// Whether Escape closes it, rather than the selection bar over it
    var takesEscape = true

    @FocusState private var focused: Bool
    @State private var probe = ""
    @State private var steps = 0
    static let inMenu = ProcessInfo.processInfo.arguments.contains("-searchKeysInMenu")
    @State private var announced: LocalizedStringResource?
    /// Whether the query was typed in this bar, rather than kept with its game
    @State private var typed = false
    // A step since the query last changed: what it found stands, rather than the count of the lines that match
    private var stepped: Bool { search.found != nil || search.exhausted }

    var body: some View {
        HStack(spacing: 4) {
            TextField(
                text: Binding(
                    get: { search.query },
                    set: {
                        // Also written unchanged as Return ends editing, after Return's step
                        guard $0 != search.query else { return }
                        typed = true
                        search.queryChanged($0)
                    })
            ) {
                Text(.searchField)
            }
            .accessibilityLabel(Text(.searchField))
            .focused($focused)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit {
                step(up: true)
                // Return may end editing, and a second Return is to step again
                focused = true
            }
            Group {
                button("chevron.up", .searchUp) { step(up: true) }
                    .keyboardShortcut(Self.inMenu ? nil : KeyboardShortcut("g", modifiers: .command))
                    .disabled(search.query.isEmpty)
                button("chevron.down", .searchDown) { step(up: false) }
                    .keyboardShortcut(Self.inMenu ? nil : KeyboardShortcut("g", modifiers: [.command, .shift]))
                    .disabled(search.query.isEmpty)
                button("xmark", .searchClose) { onClose(focused) }
                    .keyboardShortcut(takesEscape ? KeyboardShortcut.cancelAction : nil)
            }
            .labelStyle(.iconTarget)
        }
        .padding(.horizontal)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let announced {
                Text(announced)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.horizontal, .bottom])
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Text(verbatim: "probe steps=\(steps) \(probe)").font(.caption2).accessibilityIdentifier("searchProbe")
        }
        .focusedSceneValue(\.searchStep, Self.inMenu && !search.query.isEmpty ? { step(up: $0) } : nil)
        .task {
            let start = Date()
            while !Task.isCancelled {
                // Set again and again, as the keyboard comes and goes
                GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { _, _, code, down in
                    guard code == .keyG || code == .leftGUI || code == .rightGUI || code == .F19 else { return }
                    let name = code == .keyG ? "G" : code == .F19 ? "F19" : "Cmd"
                    let at = String(format: "%.2f", Date().timeIntervalSince(start))
                    MainActor.assumeIsolated { probe = String((probe + " \(name)\(down ? "+" : "-")@\(at)").suffix(300)) }
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        .background(.bar)
        .onChange(of: focusRequests, initial: true) {
            if focusRequests > 0 { focused = true }
        }
        .task(id: search.query) {
            // Once typing pauses
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, !stepped, !search.query.isEmpty else { return }
            let matches = LocalizedStringResource.searchMatches(search.matchingLines(lines.texts))
            // Over the name of a game switched back to, VoiceOver would say what the player has heard
            if typed || focusRequests > 0 { say(matches) } else { announced = matches }
        }
        .accessibilityIdentifier("consoleSearch")
    }

    private func step(up: Bool) {
        steps += 1
        search.step(lines.texts, linesAdded: lines.linesAdded, up: up)
        if let found = search.found, !search.exhausted {
            onFound(found)
            say(.searchFound, spoken: lines.text(ofLine: found).map { LocalizedStringResource.searchFoundLine($0) })
        } else {
            say(up ? .searchNoneAbove : .searchNoneBelow)
        }
    }

    // VoiceOver's focus stays in the field, so the line found is read out rather than shown under the bar
    private func say(_ text: LocalizedStringResource, spoken: LocalizedStringResource? = nil) {
        announced = text
        AccessibilityNotification.Announcement(String(localized: spoken ?? text)).post()
    }

    private func button(_ symbol: String, _ label: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(label)
            } icon: {
                Image(systemName: symbol)
            }
        }
        .buttonStyle(.borderless)
    }
}
