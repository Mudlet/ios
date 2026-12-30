import MudletCore
import SwiftUI

extension EnvironmentValues {
    /// The game whose scripts the library shows, for its last lines
    @Entry var scriptsGame: GameSession?
}

/// The last of the game's lines at the foot of the script library, as its console shows them (Android's ConsoleStrip):
/// what a script just changed does, kept in sight, and a tap goes back to the game. Not while the keyboard is up, whose
/// room it would take, as there.
struct GameStrip: View {
    enum Place {
        /// Over the search field iOS floats at a phone's foot
        case overSearch
        /// Over a bar of the page's own
        case overBar
        /// The lowest of the page, its colour down to the screen's edge
        case foot
    }

    let game: GameSession?
    let place: Place
    let toGame: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var height

    private static let most = 2
    /// Fewer at the accessibility text sizes, and none there on a phone on its side, nor over its search field at any, as
    /// they would leave no room for the library's rows
    private var count: Int {
        if height == .compact, place == .overSearch { return 0 }
        if !textSize.isAccessibilitySize { return Self.most }
        return height == .compact ? 0 : 1
    }

    var body: some View {
        if let game, !PadConditions.shared.keyboardUp {
            let lines = Self.last(count, of: game).map { Self.shown($0, links: game.links) }
            if !lines.isEmpty {
                let colors = ConsoleColors.of(game.statuses["consoleColors"])
                Button(action: toGame) {
                    VStack(alignment: .leading) {
                        ForEach(lines) { line in
                            ConsoleLineText(
                                text: line.text, runs: line.runs, colors: colors, blinkText: game.blinkText
                            )
                            .lineLimit(1)
                        }
                    }
                    .font(.caption.monospaced())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .background(
                        Color(colors.background),
                        ignoresSafeAreaEdges: place == .foot ? [.horizontal, .bottom] : .horizontal
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(AccessibilityIDs.gameStrip)
                .accessibilityLabel(Text(.scriptsBackToGame))
                .accessibilityValue(Text(verbatim: lines.map(\.text).joined(separator: "\n")))
                // As a line of the console does, which is not on the screen meanwhile
                .task(id: Asking(links: lines.flatMap(\.links), changes: game.links.changes)) {
                    for link in lines.flatMap(\.links) { game.links.request(link) }
                }
                // At the largest text the field stands higher than the room iOS says it takes
                .padding(.bottom, place == .overSearch ? 8 : 0)
            }
        }
    }

    private struct Asking: Equatable {
        let links: [Int]
        let changes: Int
    }

    struct Line: Identifiable {
        let id: Int
        let text: String
        let runs: [ColorRun]
        let links: [Int]
    }

    /// The line as the console draws it, what the game conceals as blanks
    static func shown(_ line: ConsoleLine, links: MainConsoleLinks) -> Line {
        let spans = ConsoleLinks.linkSpans(line.runs, length: line.text.utf16.count)
        // A value the link functions take without reaching the main actor's links again
        let answers = Dictionary(
            uniqueKeysWithValues: Set(spans.map(\.link)).compactMap { id in links.info(id).map { (id, $0) } })
        let runs = ConsoleLinks.linkRuns(line.runs) { answers[$0] }
        let text = ConsoleLinks.concealed(line.text, runs: runs)
        return Line(
            // An empty line is as high as the rest
            id: line.id, text: text.isEmpty ? " " : text, runs: runs,
            links: spans.map(\.link))
    }

    /// The newest lines, the one still being written among them
    static func last(_ count: Int, of game: GameSession) -> [ConsoleLine] {
        Array((game.lines.suffix(count) + (game.tailLine.map { [$0] } ?? [])).suffix(count))
    }
}
