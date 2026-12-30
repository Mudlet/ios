import MudletCore
import SwiftUI

/// What a window keeps of a game's screen while another game's shows in its place, as Android's `GameScreen` keeps it
/// in a `SaveableStateHolder`: the line typed and not sent, the place in the text, and the search. A password being
/// typed is not kept.
@MainActor @Observable
final class GameScreenState {
    let typed = TypedLine()
    let place = ConsolePlace()
    let map: WindowMap
    /// Whether the player switched to the game, whose input line is then to take the keyboard as its screen comes, or as
    /// the switcher goes from over it (`SwitcherKeyboard`). Not `GameSession.switchedTo`, which the next game after a
    /// close is too, though the player is elsewhere then.
    @ObservationIgnored var takesKeyboard = false
    /// The times the player opened the game from elsewhere than another's screen, as from the start screen's list, and
    /// how many of them the input line has had its chance of a hardware keyboard for
    private(set) var opened = 0
    @ObservationIgnored private var openedTaken = 0
    /// The field typed in as the game was opened, which is giving the focus up: the list's search, or the last game's line
    @ObservationIgnored private(set) weak var openedFrom: UIView?
    /// Whether the game's question for a password is to have it too: it came in the line's place while an iPad's list had
    /// the line's keys
    @ObservationIgnored private(set) var openedToPassword = false
    var searching = false
    var search = ConsoleSearch()
    /// The line the search last scrolled to
    var searchFound: Int?
    /// The times the console had been cleared (`GameSession.clears`) when the screen last looked at it: the search's
    /// places and the selection are of lines from before any since
    @ObservationIgnored var clearsSeen: Int?

    init(map: WindowMap = WindowMap()) {
        self.map = map
    }

    /// Whether the input line is still to have a hardware keyboard, the player having opened the game
    var openedOwed: Bool { openedTaken != opened }

    /// field is the one typed in at the time: another typed in later is where the player went
    func openedByPlayer(from field: UIView?, toPassword: Bool = false) {
        opened += 1
        openedFrom = field
        openedToPassword = toPassword
    }

    /// The line had it, or its chance
    func openedDone() { openedTaken = opened }
}

/// Where a window's map is, in front of the console or put away beside it. Not each game's own: a switch leaves it
/// there, as on Android, with the new game's map.
@MainActor @Observable
final class WindowMap {
    let id = UUID()
    var placement = MapPlacement()
    /// Whether it fits beside the text, as the last screen's layers measured it (`MapFitsBeside`)
    var fits = false
}

/// The input line's text, and where its up and down buttons are in the history
@MainActor @Observable
final class TypedLine {
    var text = ""
    /// What the field has selected of the text, or where its cursor is; nil until it says
    var selection: TextSelection?
    var at = HistoryPosition()
    /// The line as it was sent and kept
    var kept: String?
    /// The command brought back from the history and selected whole
    var recalled: String?
    /// Whether something is typed in the field for hidden input, which keeps it to itself
    var hiddenTyped = false
    @ObservationIgnored let field = FieldOfLine()

    /// Whether something typed is still to be sent, which a line kept once sent is not
    var unsent: Bool { hiddenTyped || (!text.isEmpty && text != kept) }

    /// What is selected, empty where the cursor is, in UTF-16 units from the text's start: at its end until the field
    /// says, and while what it said is of a longer text than this
    var selected: Range<Int> {
        let end = text.utf16.count
        guard case .selection(let range)? = selection?.indices, range.upperBound <= text.endIndex else {
            return end..<end
        }
        return range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text)
    }

    /// Whether what is typed next replaces the line
    var selectedWhole: Bool { !text.isEmpty && selected == 0..<text.utf16.count }

    /// Replaces the line, with the cursor at its end or all of it selected
    func put(_ line: String, whole: Bool = false) {
        let end = line.utf16.count
        // First, as the field tells SwiftUI of its cursor, which would take the selection's place
        field.hold(line, selected: (whole ? 0 : end)..<end)
        text = line
        selection = TextSelection(range: (whole ? line.startIndex : line.endIndex)..<line.endIndex)
    }

    /// Puts in what a key typed, at the cursor or in place of what is selected
    func insert(_ characters: String) {
        let selected = selected
        var units = Array(text.utf16)
        units.replaceSubrange(selected, with: characters.utf16)
        let line = String(decoding: units, as: UTF16.self)
        let cursor = selected.lowerBound + characters.utf16.count
        field.hold(line, selected: cursor..<cursor)
        text = line
        selection = TextSelection(insertionPoint: String.Index(utf16Offset: cursor, in: line))
    }
}

/// Where the player is in the main console's text: at its newest line, which is followed, or scrolled back
@MainActor @Observable
final class ConsolePlace {
    /// Whether new text is followed, which only the player's own scrolls end; the view's geometry alone would read a
    /// batch of lines laid out before the scroll to them as a scroll back
    private(set) var following = true
    /// The lines the game had added (`GameSession.linesAdded`) as the following ended: those since are new to the player
    private var seenUpTo = 0
    /// The line at the view's top, by its id, to come back to it while scrolled back, and the times the console had been
    /// cleared (`GameSession.clears`) as it was: it is gone after another
    @ObservationIgnored private var top: (line: Int, clears: Int)?
    /// Whether a search goes on whose match the player has not left, by a scroll or for the newest text. Not observed,
    /// which would build the text once more
    @ObservationIgnored var hasMatch = false
    /// The lines selected with the mouse, numbered by their ids, the line still being written by the one it takes once
    /// ended (`SelectedLines.shown`)
    var selection: LineSelection?
    /// Whether a finger is on the text, or a mouse's button held on it (`ConsoleTouch`)
    var touched = false

    func follow(_ follows: Bool, linesAdded: Int) {
        guard follows != following else { return }
        if !follows { seenUpTo = linesAdded }
        following = follows
    }

    func shows(top line: Int, clears: Int) { top = (line, clears) }

    /// The line to come back to; nil once the console has been cleared since
    func top(clears: Int) -> Int? { top.flatMap { $0.clears == clears ? $0.line : nil } }

    func unseen(linesAdded: Int) -> Int { following ? 0 : max(linesAdded - seenUpTo, 0) }
}

/// A window's `GameScreenState` for each open game. A class of its own rather than state the screen draws from, so that
/// asking for a game's makes it without drawing the screen again.
@MainActor
final class GameScreenStates {
    // The game itself, not its name alone: one closed and opened again starts anew
    private struct Kept {
        weak var game: GameSession?
        let state: GameScreenState
    }

    let map = WindowMap()
    private var kept: [String: Kept] = [:]

    func state(for game: GameSession) -> GameScreenState {
        if let kept = kept[game.name], kept.game === game { return kept.state }
        kept = kept.filter { $0.value.game != nil }
        let state = GameScreenState(map: map)
        kept[game.name] = Kept(game: game, state: state)
        return state
    }
}
