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

    #if DEBUG
        /// How often rows have been drawn, any console's: the tests check that a line from the game draws its own alone
        static var drawings = 0
    #endif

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
        #if DEBUG
            let _ = Self.drawings += 1
        #endif
        ConsoleLineView(
            line: line, colors: colors, links: links, timeStamps: timeStamps, blinkText: blinkText,
            searchQuery: searchQuery, actions: selected ? actions : ownActions
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { selectionMark }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .overlay {
            if let caret {
                Rectangle().stroke(Color(colors.foreground), lineWidth: 2)
                    .popover(isPresented: caret.menu) {
                        VStack(alignment: .leading, spacing: 12) {
                            ConsoleLineMenu.Items(text: line.text, actions: ownActions, done: caret.chosen)
                        }
                        .padding()
                        .presentationCompactAdaptation(.popover)
                    }
            }
        }
        .accessibilityFocused(readLine, equals: line.id)
    }

    /// The line's alone. The caret's line has these though it may be selected: that too much is selected to copy is said
    /// by an alert, which SwiftUI drops under the caret's popover.
    private var ownActions: ConsoleLineActions {
        var actions = actions
        actions.copySelection = nil
        return actions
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

/// Makes the rows of a console's lines
struct ConsoleRows {
    /// What the rows show beside their lines, by which a block of lines knows whether any changed
    struct Look: Equatable {
        let colors: ConsoleColors
        let links: ObjectIdentifier
        let timeStamps: TimeZone?
        let blinkText: Bool
        let searchQuery: String
        let selection: LineSelection?
        let tellsPlaces: Bool
        /// The caret's line, by its id, and whether its menu shows
        let caret: Int?
        let caretMenu: Bool
        /// The line the caret sends VoiceOver to: not where a player takes it, which would go through every line
        let read: Int?
        let searches: Bool
        let makesTriggers: Bool
    }

    let look: Look
    let row: (ConsoleLine) -> ConsoleRow
}

/// Some lines of the main console, one below the other. It is left alone while nothing in it changed, whatever comes
/// after it.
struct ConsoleBlock: View, @MainActor Equatable {
    #if DEBUG
        /// How often blocks have gone through their lines, any console's, for the tests
        static var drawings = 0
    #endif

    let lines: [ConsoleLine]
    /// How often the game's lines have been changed (`GameSession.rewrites`)
    let rewrites: Int
    let rows: ConsoleRows

    // By their ends: a line keeps its id, comes last and is changed only as rewrites counts. Line by line only then, as
    // a script may colour each line of a fight, which is in one block
    static func == (one: Self, other: Self) -> Bool {
        one.lines.count == other.lines.count && one.lines.first?.id == other.lines.first?.id
            && one.lines.last?.id == other.lines.last?.id && one.rows.look == other.rows.look
            && (one.rewrites == other.rewrites || one.lines == other.lines)
    }

    var body: some View {
        #if DEBUG
            let _ = Self.drawings += 1
        #endif
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { line in
                rows.row(line)
                    .equatable()
                    .id(line.id)
            }
        }
        .scrollTargetLayout()
        // Its own height even where it is held to another, which would cut its lines short
        .fixedSize(horizontal: false, vertical: true)
    }
}
