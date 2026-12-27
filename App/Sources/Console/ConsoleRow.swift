import MudletCore
import SwiftUI

/// A line of the main console with what the console adds to it: a selection's background, the caret's frame and the
/// line's menu, which hangs from it. It is given what it shows rather than the game, and is equal while that is, so that
/// a line from the game is laid out alone: rows that read the game themselves were each made again for it, and a fight
/// at 10,000 lines kept stopped the app.
struct ConsoleRow: View, @MainActor Equatable {
    /// The caret on this line
    struct Caret {
        let menu: Binding<Bool>
        /// As the row was made, for the next to be compared with: the binding always reads the newest
        let menuShown: Bool
        /// An item of the menu was chosen; leaving, where it takes the player elsewhere
        let chosen: (_ leaving: Bool) -> Void

        init(menu: Binding<Bool>, chosen: @escaping (_ leaving: Bool) -> Void) {
            self.menu = menu
            menuShown = menu.wrappedValue
            self.chosen = chosen
        }
    }

    let line: ConsoleLine
    /// The line's number in a selection
    let number: Int64
    let colors: ConsoleColors
    let links: MainConsoleLinks
    let timeStamps: TimeZone?
    let blinkText: Bool
    let searchQuery: String
    let selected: Bool
    /// Whether the row says where it is, as a drag of the mouse needs: the lines' places as they scroll would cost every
    /// scroll
    let tellsPlace: Bool
    let caret: Caret?
    let actions: ConsoleLineActions
    let readLine: AccessibilityFocusState<Int?>.Binding
    /// Whether VoiceOver is, or is to be, on this line, as the row was made
    let isRead: Bool
    let placed: (DrawnLine?) -> Void

    // The closures are not compared, as none can be: they reach what does not change while the console shows
    static func == (one: Self, other: Self) -> Bool {
        one.line == other.line && one.number == other.number && one.colors == other.colors && one.links === other.links
            && one.timeStamps == other.timeStamps && one.blinkText == other.blinkText
            && one.searchQuery == other.searchQuery && one.selected == other.selected
            && one.tellsPlace == other.tellsPlace && one.isRead == other.isRead
            && one.caret?.menuShown == other.caret?.menuShown
            && (one.actions.search == nil) == (other.actions.search == nil)
            && (one.actions.makeTrigger == nil) == (other.actions.makeTrigger == nil)
    }

    var body: some View {
        ConsoleLineView(
            line: line, colors: colors, links: links, timeStamps: timeStamps, blinkText: blinkText,
            searchQuery: searchQuery, actions: actions
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { selectionMark }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .overlay {
            if let caret {
                Rectangle().stroke(Color(colors.foreground), lineWidth: 2)
                    .popover(isPresented: caret.menu) {
                        VStack(alignment: .leading, spacing: 12) {
                            ConsoleLineMenu.Items(text: line.text, actions: actions, done: caret.chosen)
                        }
                        .padding()
                        .presentationCompactAdaptation(.popover)
                    }
            }
        }
        .accessibilityFocused(readLine, equals: line.id)
    }

    @ViewBuilder private var selectionMark: some View {
        if selected || tellsPlace {
            Color(colors.foreground).opacity(selected ? 0.3 : 0)
                .onGeometryChange(for: DrawnLine?.self) { [tellsPlace, number] geometry in
                    guard tellsPlace else { return nil }
                    let frame = geometry.frame(in: .named(ConsoleView.space))
                    return DrawnLine(Int(number), top: Int(frame.minY.rounded()), bottom: Int(frame.maxY.rounded()))
                } action: {
                    placed($0)
                }
        }
    }
}

/// A page of the main console's lines (`LinePage`). Equal while its rows are, so that a line from the game has only its
/// own page made again.
struct ConsolePage: View, @MainActor Equatable {
    let rows: [ConsoleRow]

    static func == (one: Self, other: Self) -> Bool { one.rows == other.rows }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.line.id) { row in
                row
                    .equatable()
                    .id(row.line.id)
            }
        }
        .scrollTargetLayout()
    }
}
