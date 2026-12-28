import MudletCore
import SwiftUI

/// The game screen's title (Android's `docs/multi-profile.md`, "The switcher"): the front game's name with its state
/// under it as its banner has it, red while the banner shows, and how many games are open when more than one, with a
/// mark while another has unread lines or asks for the player, and a red stop sign while desktop Mudlet's emergency
/// stop holds the game's scripts. It shows the switcher (`showGames`). VoiceOver reads it as "Aardwolf, Connected, game
/// 2 of 3, scripts stopped, 5 new lines in other games" and offers Reconnect, Disconnect while there is a connection to
/// end, and the next and previous games as actions, as Android's `GameTitle` does; the games are the Game menu's
/// Ctrl+Tab and Ctrl+Shift+Tab too (`GameCommands`), so the sheet is never the only way, and neither wraps around. A
/// sideways drag on it is `GameSwipe`'s, as Android's `GameTitle`: the name slides with the finger, the name of the
/// game beside it comes in, and a release far enough, or a fling, switches to that game with a tick; otherwise it
/// springs back.
struct GameSwitcherTitle: View {
    let games: OpenGames
    /// The games a swipe goes past (`AppEngine.loadingGames`)
    var loading: Set<String>
    /// An open game's connection as its banner shows it (`AppEngine.connectionState(of:)`)
    var stateOf: (OpenGame) -> ConnectionState
    var showGames: () -> Void
    var scriptsStopped = false
    /// The front game's Reconnect and Disconnect, offered to VoiceOver; nil leaves one out
    var reconnect: (() -> Void)?
    var disconnect: (() -> Void)?
    /// Brings the game to the front, coming in from the right or the left; false when it is no longer open
    var switchTo: (_ name: String, _ fromRight: Bool?) -> Bool
    var onArrived: () -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swipe = GameSwipe()
    /// How far the name has slid, as a share of the title's width, negative to the left; animated, where `swipe` is not
    @State private var slide: Double
    /// The drag's translation so far, nil between drags
    @State private var dragged: Double?
    /// Whether a finger drags, which the system may take away with no end to the drag, as for its own gestures
    @GestureState private var dragging = false
    /// The title's width, at least `leastSlideWidth`, which a drag's points and the names' slide are a share of
    @State private var width = 1.0
    /// The width of the name's column, which the name of the game sliding in is drawn in
    @State private var nameRoom = 0.0

    /// A drag this fast as the finger lifts is a fling, however short, as on Android
    private static let flingSpeed = 500.0
    /// The least width a drag is a share of, so a short name's title does not switch at a nudge: about what a phone's
    /// bar leaves the title
    private static let leastSlideWidth = 160.0

    /// `arrivingFromRight` slides the name in from that side as the title first shows, after a switch by a key
    init(
        games: OpenGames, loading: Set<String> = [], stateOf: @escaping (OpenGame) -> ConnectionState,
        arrivingFromRight: Bool? = nil,
        showGames: @escaping () -> Void, scriptsStopped: Bool = false,
        reconnect: (() -> Void)? = nil, disconnect: (() -> Void)? = nil,
        switchTo: @escaping (_ name: String, _ fromRight: Bool?) -> Bool, onArrived: @escaping () -> Void = {}
    ) {
        self.games = games
        self.loading = loading
        self.stateOf = stateOf
        self.showGames = showGames
        self.scriptsStopped = scriptsStopped
        self.reconnect = reconnect
        self.disconnect = disconnect
        self.switchTo = switchTo
        self.onArrived = onArrived
        _slide = State(initialValue: arrivingFromRight.map { $0 ? 1 : -1 } ?? 0)
    }

    private var rightToLeft: Bool { layoutDirection == .rightToLeft }

    var body: some View {
        if let front = games.frontUncounted {
            let connection = stateOf(front)
            let state = connection.words
            let sides = GameSides.around(front.name, in: games.names, skipping: loading)
            Button(action: showGames) {
                HStack(spacing: 8) {
                    if scriptsStopped {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(.red)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        // Before the state, which the label and the banner say too, when the bar's height runs short
                        names(front.name, sides: sides)
                            .layoutPriority(1)
                        // Shrunk to the room the bar's buttons leave the principal item, as a longer language's state
                        // otherwise wraps to a second line the bar's height cuts
                        Text(verbatim: connection.short)
                            .font(.caption)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundStyle(connection.trouble ? Color.red : Color.secondary)
                    }
                    .onGeometryChange(for: Double.self) {
                        Double($0.size.width)
                    } action: {
                        nameRoom = $0
                    }
                    if games.names.count > 1 {
                        GameCountChip(count: games.names.count, othersWaiting: games.othersWaiting)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
                // The names slide by the title's width, as GameSwipe measures the drag, and show only inside it
                .onGeometryChange(for: Double.self) {
                    Double($0.size.width)
                } action: {
                    width = max($0, Self.leastSlideWidth)
                }
                .clipped()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
            .hoverEffect(.highlight)
            // A bar's height is fixed: past this size the two lines would be cut off, so the title stays at it, as
            // UIKit's bar titles do, and a long press shows the name whole
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityShowsLargeContentViewer {
                Text(verbatim: front.name)
            }
            .highPriorityGesture(drag(sides))
            .onChange(of: dragging) {
                if !dragging, dragged != nil {
                    dragged = nil
                    settle()
                }
            }
            .onAppear {
                if slide != 0 {
                    onArrived()
                    if reduceMotion {
                        slide = 0
                    } else {
                        withAnimation(.spring(duration: 0.3)) { slide = 0 }
                    }
                }
            }
            .modifier(TitleLabel(games: games, name: front.name, state: state, scriptsStopped: scriptsStopped))
            .accessibilityHint(Text(.gameTitleShow))
            .accessibilityAddTraits(.isHeader)
            .accessibilityActions {
                if let reconnect {
                    Button(action: reconnect) {
                        Text(.gameReconnectTo(front.name))
                    }
                }
                if let disconnect {
                    Button(action: disconnect) {
                        Text(.gameDisconnectFrom(front.name))
                    }
                }
                if let next = sides.next {
                    Button {
                        _ = switchTo(next, nil)
                    } label: {
                        Text(.gameNext(next))
                    }
                }
                if let previous = sides.previous {
                    Button {
                        _ = switchTo(previous, nil)
                    } label: {
                        Text(.gamePrevious(previous))
                    }
                }
            }
        }
    }

    /// The name, and the name of the game the slide brings beside it, laid out left to right whatever the language,
    /// as the slide and the finger go by the screen's left and right
    private func names(_ name: String, sides: GameSides) -> some View {
        let beside = slide == 0 ? nil : sides.game(sliding: slide < 0 ? -1 : 1, rightToLeft: rightToLeft)
        // A phone's bar beside three buttons leaves the name about 130 points, which "Abandoned Realms" outruns even at
        // the default size: shrunk, as the state is, rather than cut; the label and a long press have it whole
        return Text(verbatim: name)
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .offset(x: CGFloat(slide * width))
            // At the name's start, where the title draws it once it is the front game's: the title's clip cuts what is
            // past its edge
            .overlay(alignment: rightToLeft ? .trailing : .leading) {
                if let beside {
                    // In the front name's room, so a long name, which fills it, does not change size as the slide
                    // ends. The title cannot see the bar's room: after a short name, at least about a phone's
                    Text(verbatim: beside)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(
                            width: CGFloat(max(nameRoom, Self.leastSlideWidth)),
                            alignment: rightToLeft ? .trailing : .leading
                        )
                        .offset(x: CGFloat((slide < 0 ? slide + 1 : slide - 1) * width))
                }
            }
            .environment(\.layoutDirection, .leftToRight)
    }

    // In the screen's points, which a right-to-left layout does not mirror, as the slide's offsets are
    private func drag(_ sides: GameSides) -> some Gesture {
        let canLeft = sides.leftward(rightToLeft: rightToLeft) != nil
        let canRight = sides.rightward(rightToLeft: rightToLeft) != nil
        return DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($dragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                if dragged == nil {
                    swipe.slid(to: slide)
                    swipe.startDrag()
                }
                let translation = Double(value.translation.width)
                let moved = translation - (dragged ?? 0)
                dragged = translation
                swipe.drag(moved / width, canLeft: canLeft, canRight: canRight)
                slide = swipe.offset
            }
            .onEnded { value in
                dragged = nil
                let speed = Double(value.velocity.width)
                let fling = abs(speed) >= Self.flingSpeed ? (speed < 0 ? -1 : 1) : 0
                let way = swipe.direction(fling: fling, canLeft: canLeft, canRight: canRight)
                guard let target = sides.game(sliding: way, rightToLeft: rightToLeft) else {
                    settle()
                    return
                }
                if reduceMotion {
                    switched(to: target)
                } else {
                    withAnimation(.easeIn(duration: 0.15)) {
                        slide = Double(way)
                    } completion: {
                        switched(to: target)
                    }
                }
            }
    }

    private func switched(to target: String) {
        swipe.slid(to: slide)
        // The slide has brought the name in already: no arrival to slide it in again
        if switchTo(target, nil) {
            UISelectionFeedbackGenerator().selectionChanged()
        } else {
            settle()
        }
    }

    private func settle() {
        withAnimation(.spring(duration: 0.35)) { slide = 0 }
    }
}

/// What VoiceOver reads of the title. By itself, as it counts the other games' lines: the title would be made again for
/// each, and the bar's menus with it, which loses a tap in one open (`OpenGames.gamesUncounted`)
private struct TitleLabel: ViewModifier {
    let games: OpenGames
    let name: String
    let state: String
    let scriptsStopped: Bool

    func body(content: Content) -> some View {
        content.accessibilityLabel(
            Text(
                verbatim: GameSwitcherText.titleDescription(
                    name: name,
                    state: state,
                    position: games.frontPosition,
                    scriptsStopped: scriptsStopped,
                    othersUnread: games.othersUnread,
                    othersAttention: games.games.contains { $0.name != games.front && $0.attention }
                )
            )
        )
    }
}

/// How many games are open, with a mark at its corner while another has unread lines or asks for the player; the
/// title's label says both, so VoiceOver reads neither
private struct GameCountChip: View {
    let count: Int
    let othersWaiting: Bool

    var body: some View {
        Text(verbatim: count.formatted())
            .frame(minWidth: 8)
            .accentBadge(vertical: 1)
            // Room at the top trailing corner for the mark to stand out past the chip, mirrored right to left; kept
            // without the mark too, so the chip does not move as it comes and goes
            .padding(.top, 5)
            .padding(.trailing, 5)
            .overlay(alignment: .topTrailing) {
                if othersWaiting {
                    // A glyph as well as a colour: a white asterisk on red, so it is not told by its colour alone
                    Image(systemName: "asterisk.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
                        .font(.caption2.bold())
                }
            }
            .accessibilityHidden(true)
    }
}
