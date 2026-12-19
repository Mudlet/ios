import MudletCore
import SwiftUI

/// A mini console, user window or MXP frame: its rows in their colours, following new ones while scrolled to the end,
/// and the command line along its bottom where it has one. VoiceOver reads each row as a line of text.
struct ConsoleWindowView: View {
    let session: ScriptWindowsSession
    let window: ScriptWindowInfo

    var body: some View {
        let rows = session.texts[window.name]?.rows ?? []
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            ConsoleRowView(session: session, window: window.name, row: row)
                                .font(.system(size: window.fontSize > 0 ? window.fontSize : 13, design: .monospaced))
                                .accessibilityIdentifier(AccessibilityIDs.windowLine)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: rows.count) { _, count in
                    if count > 0 { reader.scrollTo(count - 1, anchor: .bottom) }
                }
            }
            if let line = session.state.commandLine(of: window) {
                WindowCommandLineView(session: session, name: line.name)
            }
        }
        .background(Color(argb: window.backgroundArgb) ?? .black)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: session.state.tabTitle(of: window) ?? window.dock?.title ?? window.name))
    }

    /// The scheme of the URLs a row's links carry, which the row's own OpenURLAction takes, so that none leaves the app
    static let linkScheme = "mudlet-console-link"

    /// A row's text in its runs' colours and attributes; a run's background of -1 is the window's own
    static func attributed(_ row: WindowText.Row) -> AttributedString {
        var text = AttributedString(row.text)
        let utf16 = row.text.utf16
        for run in row.runs {
            guard run.length > 0, run.start >= 0, run.start + run.length <= utf16.count,
                let lower = utf16.index(utf16.startIndex, offsetBy: run.start).samePosition(in: row.text),
                let upper = utf16.index(utf16.startIndex, offsetBy: run.start + run.length).samePosition(in: row.text),
                let range = Range(lower..<upper, in: text)
            else { continue }
            if run.fg >= ColorRun.rgbFlag { text[range].foregroundColor = Color(rgb: run.fg) }
            if run.bg >= ColorRun.rgbFlag { text[range].backgroundColor = Color(rgb: run.bg) }
            if run.attributes.contains(.underline) { text[range].underlineStyle = Text.LineStyle.single }
            if run.attributes.contains(.italic) { text[range].inlinePresentationIntent = .emphasized }
            if run.attributes.contains(.bold) {
                text[range].inlinePresentationIntent = (text[range].inlinePresentationIntent ?? []).union(
                    .stronglyEmphasized)
            }
            if run.attributes.contains(.strikeOut) { text[range].strikethroughStyle = Text.LineStyle.single }
            if run.link != 0 { text[range].link = URL(string: "\(Self.linkScheme):\(run.link)") }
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

    var body: some View {
        let ids = Array(Set(row.runs.map(\.link).filter { $0 != 0 })).sorted()
        let links = ids.compactMap { id in session.link(window: window, id: id).map { (id, $0) } }
        Text(ConsoleWindowView.attributed(row))
            .environment(
                \.openURL,
                OpenURLAction { url in
                    guard url.scheme == ConsoleWindowView.linkScheme,
                        let id = Int(url.absoluteString.split(separator: ":").last ?? "")
                    else { return .discarded }
                    if links.first(where: { $0.0 == id })?.1.disabled != true {
                        session.followLink(window: window, id: id)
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
                                    session.followLink(window: window, id: id, item: index)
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
                    Button {
                        session.followLink(window: window, id: id)
                    } label: {
                        Text(.windowsFollowLink(link.tooltip.isEmpty ? Self.text(of: id, in: row) : link.tooltip))
                    }
                }
            }
    }

    /// What of the row the link's runs hold
    static func text(of id: Int, in row: WindowText.Row) -> String {
        let utf16 = Array(row.text.utf16)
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
            // A script's text replaces what shows only while the player is not typing in it
            if let script, !focused { text = script }
        }
        .onChange(of: text) { _, typed in
            if focused { session.typing(window.name, typed) }
        }
        .onChange(of: focused) { _, now in
            if !now { session.flushTyping(window.name) }
        }
    }
}

/// VoiceOver reads a gauge once, on its back label, as a progress bar: the accessible value Mudlet has, else the
/// front's share of the back. The value is said as Mudlet rounds it, not as the progress bar would
struct GaugeAccessibility: ViewModifier {
    let gauge: MudletCore.Gauge?
    let window: ScriptWindowInfo
    let label: LabelInfo?

    func body(content: Content) -> some View {
        if let gauge, gauge.back.key == window.key {
            let percent = label?.accessibleValue?.percent ?? gauge.percent
            content
                .accessibilityRepresentation {
                    // The value on the progress bar itself: outside, the bar's own percentage may be the one read
                    ProgressView(value: Double(min(max(percent, 0), 100)), total: 100) {
                        Text(
                            verbatim: label.flatMap { $0.accessibleName.isEmpty ? nil : $0.accessibleName }
                                ?? gauge.name)
                    }
                    .accessibilityValue(Text(.windowsGaugePercent(percent)))
                }
        } else if gauge != nil {
            content.accessibilityHidden(true)
        } else {
            content
        }
    }
}
