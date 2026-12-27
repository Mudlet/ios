import MudletCore
import SwiftUI

/// A line of the main console, after its time where timestamps show, which VoiceOver reads first. A blank line is
/// left out of what VoiceOver reads.
///
/// Its links (`ConsoleLinks.linkSpans`) are asked about as the line is made, as VoiceOver may reach a line out of view
/// and must not read a concealed one, and again after the engine says they changed, once the line is in view or while
/// VoiceOver runs: a game's newest lines are all made, and each question waits for the engine. They are drawn as the
/// engine last said they look, a concealed one as blanks. A tap on one that is not disabled follows it
/// (`ConsoleRendering.linkLayer`, through the console's `openURL`); a long press, or a right click, opens the menus of
/// the line's links that have one; a pointer over the line shows their tool tips. VoiceOver reads each as a link, and
/// offers following it and each item of its menu as actions.
struct ConsoleLineView: View {
    let line: ConsoleLine
    let colors: ConsoleColors
    let links: MainConsoleLinks
    /// The time zone the line's time is shown in, or nil while timestamps are hidden
    let timeStamps: TimeZone?
    let blinkText: Bool
    /// What the search looks for, whose matches are marked; empty for no search
    var searchQuery = ""
    let actions: ConsoleLineActions

    /// What a change of has the line's links asked about
    private struct Asking: Hashable {
        let inView: Bool
        let voiceOver: Bool
        let changes: Int
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.unsentLinks) private var unsentLinks
    @Environment(\.consoleFace) private var face
    @State private var inView = false

    #if DEBUG
        /// How often lines have been drawn, any console's: the tests check that a line from the game draws itself alone
        static var drawings = 0
    #endif

    var body: some View {
        #if DEBUG
            let _ = Self.drawings += 1
        #endif
        let spans = ConsoleLinks.linkSpans(line.runs, length: line.text.utf16.count)
        let stamp = timeStamps.flatMap { line.time > 0 ? timeStamp(Int(line.time), zone: $0) : nil }
        if spans.isEmpty {
            ConsoleLineText(
                text: Self.drawn(line.text), runs: line.runs, colors: colors, blinkText: blinkText, stamp: stamp,
                matched: ScrollbackSearch.matchedRanges(line.text, runs: line.runs, query: searchQuery)
            )
            .readsConcealedAsBlanks(line.text, runs: line.runs, stamp: stamp)
            .accessibilityIdentifier(AccessibilityIDs.consoleLine)
            .accessibilityHidden(Self.isBlank(ConsoleLinks.concealed(line.text, runs: line.runs)))
            .consoleLineMenu(line.text, actions: actions)
        } else {
            linked(spans, stamp: stamp)
        }
    }

    @ViewBuilder
    private func linked(_ spans: [LinkSpan], stamp: String?) -> some View {
        // A value the link functions take without reaching the main actor's links again
        let answers = Dictionary(
            uniqueKeysWithValues: Set(spans.map(\.link)).compactMap { id in
                links.info(id).map { (id, $0) }
            })
        let runs = ConsoleLinks.linkRuns(line.runs) { answers[$0] }
        let text = Self.drawn(ConsoleLinks.concealed(line.text, runs: runs))
        let matched = ScrollbackSearch.matchedRanges(
            line.text, runs: runs, hidden: spans.filter { answers[$0.link]?.concealed == true }, query: searchQuery)
        // A concealed link is blanks no tap or action reaches
        let reachable = spans.filter { answers[$0.link]?.concealed != true }
        let followable = reachable.filter { answers[$0.link]?.disabled != true }
        let menus = Self.menus(reachable, answers: answers, text: text)
        // The row's width, so a right click past the end of a short line is still the line's, as a line without links
        ConsoleLineText(text: text, runs: runs, colors: colors, blinkText: blinkText, stamp: stamp, matched: matched)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            .overlay(alignment: .topLeading) {
                Text(
                    ConsoleRendering.linkLayer(
                        text, runs: runs, colors: colors,
                        blinkMs: ConsoleText.pulses(runs, blinkText: blinkText, reduceMotion: reduceMotion) ? 0 : nil,
                        stamp: stamp, links: followable, face: face)
                )
                .tint(.clear)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityIdentifier(AccessibilityIDs.consoleLine)
                .accessibilityHidden(Self.isBlank(text) && reachable.isEmpty)
                .accessibilityActions {
                    if ConsoleLineMenu.offered(for: line.text) {
                        Button {
                            ConsoleLineMenu.copy(line.text)
                        } label: {
                            Text(.consoleCopyLine)
                        }
                        if let makeTrigger = actions.makeTrigger {
                            Button {
                                makeTrigger(line.text)
                            } label: {
                                Text(.consoleMakeTrigger)
                            }
                        }
                    }
                    ForEach(Self.actions(reachable, answers: answers, text: text)) { action in
                        Button {
                            follow(action.link, item: action.item)
                        } label: {
                            Text(verbatim: action.label)
                        }
                    }
                }
                .linkMenus(menus, line: line.text, actions: actions) { follow($0, item: $1) }
                .linkHint(Self.hint(reachable, answers: answers))
            }
            .onScrollVisibilityChange(threshold: 0.01) { inView = $0 }
            .task(id: Asking(inView: inView, voiceOver: voiceOver, changes: links.changes)) {
                for span in spans where Self.asks(inView: inView, voiceOver: voiceOver, last: links.info(span.link)) {
                    links.request(span.link)
                }
            }
    }

    private func follow(_ link: Int, item: Int?) {
        if links.follow(link, item: item) { unsentLinks?.add() }
    }

    /// Whether the line asks about a link of its that may have changed, last what the engine last said of it
    static func asks(inView: Bool, voiceOver: Bool, last: ConsoleLink?) -> Bool {
        inView || voiceOver || last == nil
    }

    private static func drawn(_ text: String) -> String {
        text.isEmpty ? " " : text
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// The characters of a span, which counts UTF-16 units
    static func text(of span: LinkSpan, in text: String) -> String {
        let units = Array(text.utf16)
        let start = min(span.start, units.count)
        return String(decoding: units[start..<min(max(span.end, start), units.count)], as: UTF16.self)
    }

    /// The link's tool tip or words, or that it is hidden where the game conceals its words
    private static func name(of span: LinkSpan, info: ConsoleLink?, text: String) -> String {
        let label = ConsoleLinks.linkLabel(info, text: Self.text(of: span, in: text))
        return isBlank(label) ? String(localized: .consoleLinkHidden) : label
    }

    /// One of VoiceOver's actions on a line: following a link, or picking item from its menu
    struct LinkAction: Identifiable, Hashable {
        let id: Int
        let label: String
        let link: Int
        let item: Int?
    }

    /// Following each link the engine has not disabled, then each enabled item of its menu, named by the link's tool
    /// tip or text and whether it was visited or is the one chosen of its group. A disabled link runs nothing, its
    /// menu's items included, so it offers none.
    static func actions(_ spans: [LinkSpan], answers: [Int: ConsoleLink], text: String) -> [LinkAction] {
        var actions: [LinkAction] = []
        for span in spans {
            let info = answers[span.link]
            guard info?.disabled != true else { continue }
            var label = Self.name(of: span, info: info, text: text)
            if info?.visited == true {
                label = String(localized: .consoleLinkVisited(label))
            }
            if info?.selected == true {
                label = String(localized: .consoleLinkSelected(label))
            }
            actions.append(
                LinkAction(
                    id: actions.count, label: String(localized: .consoleLinkFollow(label)), link: span.link, item: nil))
            guard let info, info.menu else { continue }
            for (index, item) in info.items.enumerated() where !item.separator && item.enabled {
                let itemLabel = item.label.isEmpty ? label : item.label
                actions.append(
                    LinkAction(
                        id: actions.count, label: String(localized: .consoleLinkMenuItem(label, itemLabel)),
                        link: span.link, item: index))
            }
        }
        return actions
    }

    /// The menu of a link: its title, else the link's name, and its items
    struct LinkMenu: Identifiable, Hashable {
        let link: Int
        let title: String
        let items: [ConsoleLink.Item]
        var id: Int { link }
    }

    /// The menus of the links that have one and are not disabled, each once
    static func menus(_ spans: [LinkSpan], answers: [Int: ConsoleLink], text: String) -> [LinkMenu] {
        var seen: Set<Int> = []
        return spans.compactMap { span in
            guard let info = answers[span.link], info.menu, !info.disabled, seen.insert(span.link).inserted else {
                return nil
            }
            let name = Self.name(of: span, info: info, text: text)
            let title = info.menuTitle.isEmpty ? name : info.menuTitle
            return LinkMenu(link: span.link, title: title, items: info.items)
        }
    }

    /// The tool tips of the line's links, one a line, as a pointer over the line shows them
    static func hint(_ spans: [LinkSpan], answers: [Int: ConsoleLink]) -> String {
        var seen: Set<Int> = []
        return spans.compactMap { span -> String? in
            guard seen.insert(span.link).inserted, let tooltip = answers[span.link]?.tooltip else { return nil }
            let trimmed = tooltip.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        .joined(separator: "\n")
    }
}

extension View {
    /// The menus as the view's context menu, a long press's or a right click's, each a section under its title, with
    /// the line's own items (`ConsoleLineMenu`) after them: a view has one context menu, and a `Text` does not say which
    /// character a point is on, so the links' and the line's share it. A separator is a divider, an item that is not
    /// enabled is greyed out, and one with no label takes its menu's title
    @ViewBuilder
    fileprivate func linkMenus(
        _ menus: [ConsoleLineView.LinkMenu], line: String, actions: ConsoleLineActions,
        follow: @escaping @MainActor (_ link: Int, _ item: Int) -> Void
    ) -> some View {
        // The line's Copy line and Make a trigger actions are the caller's, among the links' actions
        if menus.isEmpty {
            if ConsoleLineMenu.offered(for: line) {
                contextMenu {
                    ConsoleLineMenu.Items(text: line, actions: actions)
                }
            } else {
                self
            }
        } else {
            contextMenu {
                ForEach(menus) { menu in
                    Section {
                        ForEach(Array(menu.items.enumerated()), id: \.offset) { index, item in
                            if item.separator {
                                Divider()
                            } else {
                                Button {
                                    follow(menu.link, index)
                                } label: {
                                    Text(verbatim: item.label.isEmpty ? menu.title : item.label)
                                }
                                .disabled(!item.enabled)
                            }
                        }
                    } header: {
                        Text(verbatim: menu.title)
                    }
                }
                if ConsoleLineMenu.offered(for: line) {
                    Section {
                        ConsoleLineMenu.Items(text: line, actions: actions)
                    }
                }
            }
        }
    }

    /// The tool tip a pointer over the view shows, where there is one
    @ViewBuilder
    fileprivate func linkHint(_ hint: String) -> some View {
        if hint.isEmpty {
            self
        } else {
            help(Text(verbatim: hint))
        }
    }
}
