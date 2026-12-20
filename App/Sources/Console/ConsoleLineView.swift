import MudletCore
import SwiftUI

/// A line of the main console, after its time where timestamps show, which VoiceOver reads first. A blank line is
/// left out of what VoiceOver reads.
///
/// Its links (`ConsoleLinks.linkSpans`) are asked about once the line shows, and again after the engine says they
/// changed, and drawn as the engine last said they look, a concealed one as blanks. A tap on one that is not disabled
/// follows it (`ConsoleRendering.linkLayer`, through the console's `openURL`); a long press, or a right click, opens
/// the menus of the line's links that have one; a pointer over the line shows their tool tips. VoiceOver reads each
/// as a link, and offers following it and each item of its menu as actions.
struct ConsoleLineView: View {
    let line: ConsoleLine
    let colors: ConsoleColors
    let links: MainConsoleLinks
    let timeStamps: Bool
    let blinkText: Bool
    let actions: ConsoleLineActions

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let spans = ConsoleLinks.linkSpans(line.runs, length: line.text.utf16.count)
        let stamp = timeStamps && line.time > 0 ? timeStamp(Int(line.time)) : nil
        if spans.isEmpty {
            ConsoleLineText(
                text: Self.drawn(line.text), runs: line.runs, colors: colors, blinkText: blinkText, stamp: stamp
            )
            .accessibilityIdentifier(AccessibilityIDs.consoleLine)
            .accessibilityHidden(Self.isBlank(line.text))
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
        let text = Self.drawn(ConsoleLinks.concealLinks(line.text, spans: spans) { answers[$0] })
        // A concealed link is blanks no tap or action reaches
        let reachable = spans.filter { answers[$0.link]?.concealed != true }
        let followable = reachable.filter { answers[$0.link]?.disabled != true }
        let menus = Self.menus(reachable, answers: answers, text: line.text)
        // The row's width, so a right click past the end of a short line is still the line's, as a line without links
        ConsoleLineText(text: text, runs: runs, colors: colors, blinkText: blinkText, stamp: stamp, hidden: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            .overlay(alignment: .topLeading) {
                probeOverlay(
                    text: text, runs: runs, stamp: stamp, followable: followable, reachable: reachable,
                    answers: answers, menus: menus
                )
            }
            .task(id: links.changes) {
                for span in spans {
                    links.request(span.link)
                }
            }
    }

    private func probeOverlay(
        text: String, runs: [ColorRun], stamp: String?, followable: [LinkSpan], reachable: [LinkSpan],
        answers: [Int: ConsoleLink],
        menus: [LinkMenu]
    ) -> AnyView {
        let v = UserDefaults.standard.integer(forKey: "probeLink")
        let blank = Self.isBlank(text)
        var view = AnyView(
            Text(
                ConsoleRendering.linkLayer(
                    text, runs: runs, colors: colors,
                    blinkMs: ConsoleText.pulses(runs, blinkText: blinkText, reduceMotion: reduceMotion) ? 0 : nil,
                    stamp: stamp, links: followable)
            )
            .tint(.clear))
        if v == 3 {
            view = AnyView(view.accessibilityIdentifier(AccessibilityIDs.consoleLine).accessibilityHidden(blank))
        }
        view = AnyView(view.frame(maxWidth: .infinity, alignment: .leading))
        if v != 6 { view = AnyView(view.contentShape(Rectangle())) }
        if v != 3 {
            view = AnyView(view.accessibilityIdentifier(AccessibilityIDs.consoleLine).accessibilityHidden(blank))
        }
        if v != 2 {
            view = AnyView(
                view.accessibilityActions {
                    if ConsoleLineMenu.offered(for: line.text) {
                        Button {
                            ConsoleLineMenu.copy(line.text)
                        } label: {
                            Text(.consoleCopyLine)
                        }
                        Button {
                            actions.makeTrigger(line.text)
                        } label: {
                            Text(.consoleMakeTrigger)
                        }
                    }
                    ForEach(Self.actions(reachable, answers: answers, text: line.text)) { action in
                        Button {
                            links.follow(action.link, item: action.item)
                        } label: {
                            Text(verbatim: action.label)
                        }
                    }
                })
        }
        if v != 5 {
            view = AnyView(view.linkMenus(menus, line: line.text, actions: actions) { links.follow($0, item: $1) })
        }
        if v != 1 { view = AnyView(view.linkHint(Self.hint(reachable, answers: answers))) }
        if v == 4 { view = AnyView(view.accessibilityElement(children: .contain)) }
        return view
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
            var label = ConsoleLinks.linkLabel(info, text: Self.text(of: span, in: text))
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
            let name = ConsoleLinks.linkLabel(info, text: Self.text(of: span, in: text))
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
