import MudletCore
import SwiftUI

/// The movement pad's designs, as Android's Settings.movementPadDesign. The raw values are stored names.
enum MovementPadDesign: String, CaseIterable {
    /// The three rows of keys
    case classic = "CURRENT"
    /// The Classic keys with one in the middle that walks the last way again, on the side the player picks
    case thumb = "THUMB"
    /// One strip that walks the way it is swiped, the pad a player has from the start
    case swipe = "SWIPE"
    /// The Classic keys for the ways out of the player's room alone, each where it always is; every key while the map
    /// does not know the room or knows only ways the pad lacks (`PlayerExits.roomKeys`)
    case exits = "EXITS"
}

/// The movement pad, for walking with one thumb: a key for each way, or a strip to swipe across, which `onWalk` walks
/// (`MovementKey.walk`). West is on the left in every language, as on a map. Its buttons, on the side away from the
/// edge it keeps to, hide it (`onHide`), list its designs with the game's "Diagonal directions" (`onDiagonals`, with
/// no game none), move it to the other side (the Thumb pad) and, over the text, carry it (`move`).
struct MovementPad<Move: View>: View {
    let design: MovementPadDesign
    let diagonals: PadDiagonals
    let side: MovementPadSide
    let onWalk: (MovementKey) -> Void
    let onHide: () -> Void
    let onDesign: (MovementPadDesign) -> Void
    let onDiagonals: (Bool) -> Void
    let onSide: (MovementPadSide) -> Void
    var onFold: () -> Void = {}
    /// The ways out of the player's room, for the Room exits pad; nil while the map does not know it or no pad watches
    var exits: Set<MovementKey>? = nil
    @ViewBuilder var move: Move

    private var roomKeys: Set<MovementKey>? { PlayerExits.roomKeys(exits, diagonals: diagonals) }

    private var allWaysLabel: LocalizedStringResource {
        if allWays { return .movementExitsRoom }
        return diagonals.on ? .movementExitsAll : .movementExitsAllEight
    }

    @State private var lastWay: MovementKey?
    @State private var allWays = false
    @AppStorage(PadSettings.overText) private var overText = true

    @ScaledMetric(relativeTo: .body) private var scaledSide = Double(MovementPadLayout.keySide)
    @Environment(\.layoutDirection) private var direction

    // The keys grow with the text, but at the largest sizes they would overrun a phone: each smaller side down to the
    // least is tried in turn, and the first that fits the width offered is shown
    private var keySides: [Double] {
        let least = Double(MovementPadLayout.keySide)
        return scaledSide <= least ? [scaledSide] : Array(stride(from: scaledSide, to: least, by: -8)) + [least]
    }

    var body: some View {
        // The side is the screen's, in a language written from the right too
        let _ = Task { @MainActor in ProbeTrace.add("pad body") }
        let keysFirst = (side == .left) == (direction == .leftToRight)
        ViewThatFits(in: .horizontal) {
            ForEach(keySides, id: \.self) { keySide in
                HStack(alignment: .center, spacing: 8) {
                    if keysFirst { keys(keySide) }
                    buttons
                    if !keysFirst { keys(keySide) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("movementPad")
        // The Room exits pad's keys change with the room, under VoiceOver's cursor
        .onChange(of: design == .exits ? PlayerExits.roomKeys(exits, diagonals: diagonals) : nil) {
            AccessibilityNotification.LayoutChanged().post()
        }
    }

    @ViewBuilder private func keys(_ keySide: Double) -> some View {
        let walk: (MovementKey) -> Void = { key in
            lastWay = key
            onWalk(key)
        }
        switch design {
        case .classic: ClassicKeys(side: keySide, diagonals: diagonals, again: nil, onWalk: walk)
        case .thumb: ClassicKeys(side: keySide, diagonals: diagonals, again: diagonals.kept(lastWay), onWalk: walk)
        case .swipe: SwipeStrip(side: keySide, diagonals: diagonals, onWalk: walk)
        case .exits:
            let room = allWays ? nil : roomKeys
            if room?.isEmpty == true {
                Text(.movementExitsNone)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    // The keys' width, which grows with Dynamic Type as the text does
                    .frame(maxWidth: keySide * 3)
            } else {
                ClassicKeys(side: keySide, diagonals: diagonals, again: nil, only: room, onWalk: walk)
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 4) {
            Button(action: onHide) {
                Label {
                    Text(.movementPadHide)
                } icon: {
                    Image(systemName: "chevron.down")
                }
            }
            if ProbeTrace.has("-probeStable") {
                PadDesignMenu(design: design, diagonals: diagonals, onDesign: onDesign, onDiagonals: onDiagonals)
                    .equatable()
            } else {
                PadDesignMenu(design: design, diagonals: diagonals, onDesign: onDesign, onDiagonals: onDiagonals)
            }
            if design == .exits, roomKeys != nil {
                Button {
                    allWays.toggle()
                } label: {
                    Label {
                        Text(allWaysLabel)
                    } icon: {
                        Image(systemName: allWays ? "chevron.up" : "chevron.down.circle")
                    }
                }
            }
            if design == .thumb {
                Button(action: onFold) {
                    Label {
                        Text(.movementPadFold)
                    } icon: {
                        Image(systemName: "figure.walk")
                    }
                }
                Button {
                    onSide(side == .left ? .right : .left)
                } label: {
                    Label {
                        Text(side == .left ? LocalizedStringResource.movementPadToRight : .movementPadToLeft)
                    } icon: {
                        Image(systemName: side == .left ? "arrow.right.to.line" : "arrow.left.to.line")
                    }
                }
            }
            move
        }
        .labelStyle(.iconTarget)
        .frame(minWidth: 44)
    }
}

extension MovementPad where Move == EmptyView {
    init(
        design: MovementPadDesign, diagonals: PadDiagonals, side: MovementPadSide,
        onWalk: @escaping (MovementKey) -> Void,
        onHide: @escaping () -> Void, onDesign: @escaping (MovementPadDesign) -> Void,
        onDiagonals: @escaping (Bool) -> Void, onSide: @escaping (MovementPadSide) -> Void,
        onFold: @escaping () -> Void = {}, exits: Set<MovementKey>? = nil
    ) {
        self.init(
            design: design, diagonals: diagonals, side: side, onWalk: onWalk, onHide: onHide, onDesign: onDesign,
            onDiagonals: onDiagonals, onSide: onSide, onFold: onFold, exits: exits
        ) { EmptyView() }
    }
}

/// The name VoiceOver reads for a way's key, as "Go north-east"
func goName(_ key: MovementKey) -> LocalizedStringResource {
    switch key {
    case .north: .movementGoNorth
    case .northeast: .movementGoNortheast
    case .east: .movementGoEast
    case .southeast: .movementGoSoutheast
    case .south: .movementGoSouth
    case .southwest: .movementGoSouthwest
    case .west: .movementGoWest
    case .northwest: .movementGoNorthwest
    case .up: .movementGoUp
    case .down: .movementGoDown
    case .in: .movementGoIn
    case .out: .movementGoOut
    }
}

/// The Thumb pad's middle key, as "Go east again"
func goAgainName(_ key: MovementKey) -> LocalizedStringResource {
    switch key {
    case .north: .movementGoNorthAgain
    case .northeast: .movementGoNortheastAgain
    case .east: .movementGoEastAgain
    case .southeast: .movementGoSoutheastAgain
    case .south: .movementGoSouthAgain
    case .southwest: .movementGoSouthwestAgain
    case .west: .movementGoWestAgain
    case .northwest: .movementGoNorthwestAgain
    case .up: .movementGoUpAgain
    case .down: .movementGoDownAgain
    case .in: .movementGoInAgain
    case .out: .movementGoOutAgain
    }
}

private func symbol(_ key: MovementKey) -> String {
    switch key {
    case .north: "arrow.up"
    case .northeast: "arrow.up.right"
    case .east: "arrow.right"
    case .southeast: "arrow.down.right"
    case .south: "arrow.down"
    case .southwest: "arrow.down.left"
    case .west: "arrow.left"
    case .northwest: "arrow.up.left"
    case .up: "arrow.up.to.line"
    case .down: "arrow.down.to.line"
    case .in: "arrow.down.right.and.arrow.up.left"
    case .out: "arrow.up.left.and.arrow.down.right"
    }
}

/// The Classic pad: in and out before the compass, up and down after, three rows of keys; with `again`, the Thumb
/// pad's key in the middle gap that walks that way again; with `only`, the Room exits pad's, those keys alone
private struct ClassicKeys: View {
    let side: Double
    let diagonals: PadDiagonals
    let again: MovementKey?
    var only: Set<MovementKey>? = nil
    let onWalk: (MovementKey) -> Void

    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(MovementPadLayout.rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(MovementPadLayout.rows[row].indices, id: \.self) { column in
                        if let key = diagonals.kept(MovementPadLayout.rows[row][column]), only?.contains(key) ?? true {
                            Button {
                                onWalk(key)
                            } label: {
                                Label {
                                    Text(goName(key))
                                } icon: {
                                    Image(systemName: symbol(key))
                                }
                                .labelStyle(.iconTarget)
                                .frame(width: side, height: side)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            // A key held back from growing with the text shows its way large while pressed
                            .accessibilityShowsLargeContentViewer()
                        } else if let again, row == MovementPadLayout.middleRow,
                            column == MovementPadLayout.middleColumn
                        {
                            Button {
                                onWalk(again)
                            } label: {
                                Label {
                                    Text(goAgainName(again))
                                } icon: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .labelStyle(.iconTarget)
                                .frame(width: side, height: side)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityShowsLargeContentViewer()
                        } else {
                            Color.clear.frame(width: side, height: side)
                        }
                    }
                }
            }
        }
        // West stays on the left, as on a map, in a language written from the right too
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// The Swipe pad: a swipe across the strip walks the compass way nearest its angle, and a tap lists every way.
/// VoiceOver takes swipes for itself, so the strip's actions have the ways too.
private struct SwipeStrip: View {
    let side: Double
    let diagonals: PadDiagonals
    let onWalk: (MovementKey) -> Void
    @State private var listing = false

    // A swipe this long or longer walks; a shorter one is a tap
    private let least = 24.0

    var body: some View {
        let ways = MovementPadLayout.listed(diagonals: diagonals.on)
        RoundedRectangle(cornerRadius: 12)
            .fill(.fill.tertiary)
            .frame(width: side * 5, height: side * 2)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { drag in
                        let way = MovementPadLayout.swipe(
                            dx: drag.translation.width, dy: drag.translation.height, least: least,
                            diagonals: diagonals.on)
                        if let way { onWalk(way) } else { listing = true }
                    }
            )
            // A swipe to the left walks west in a language written from the right too; the footnote over it is
            // laid out in the language's own direction
            .environment(\.layoutDirection, .leftToRight)
            .overlay {
                // On a backing of its own: the pad at rest lets the game's background through, whatever its colour,
                // and no colour of text keeps its contrast over all of them
                Text(.movementPadSwipe)
                    .font(.footnote)
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4)
                    .background(.background, in: RoundedRectangle(cornerRadius: 4))
                    .padding(4)
                    .allowsHitTesting(false)
            }
            .confirmationDialog(Text(.movementPadWays), isPresented: $listing) {
                ForEach(ways, id: \.self) { key in
                    Button {
                        onWalk(key)
                    } label: {
                        Text(goName(key))
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text(.movementPadSwipe))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { listing = true }
            .accessibilityActions {
                ForEach(ways, id: \.self) { key in
                    Button {
                        onWalk(key)
                    } label: {
                        Text(goName(key))
                    }
                }
            }
    }
}

struct PadDesignMenu: View, Equatable {
    let design: MovementPadDesign
    let diagonals: PadDiagonals
    let onDesign: (MovementPadDesign) -> Void
    let onDiagonals: (Bool) -> Void
    @AppStorage(PadSettings.overText) private var overText = true

    nonisolated static func == (a: PadDesignMenu, b: PadDesignMenu) -> Bool {
        a.design == b.design && a.diagonals.game == b.diagonals.game && a.diagonals.on == b.diagonals.on
    }

    var body: some View {
        let _ = Task { @MainActor in ProbeTrace.add("menu body") }
        Menu {
            Picker(selection: Binding(get: { design }, set: { onDesign($0) })) {
                Text(.movementPadDesignSwipe).tag(MovementPadDesign.swipe)
                Text(.movementPadDesignThumb).tag(MovementPadDesign.thumb)
                Text(.movementPadDesignClassic).tag(MovementPadDesign.classic)
                Text(.movementPadDesignExits).tag(MovementPadDesign.exits)
            } label: {
                Text(.movementPadDesign)
            }
            Toggle(isOn: $overText) {
                Text(.movementPadOverText)
            }
            if diagonals.game != nil {
                Toggle(isOn: Binding(get: { diagonals.on }, set: { onDiagonals($0) })) {
                    Text(.movementPadDiagonals)
                }
            }
        } label: {
            Label {
                Text(.movementPadDesign)
            } icon: {
                Image(systemName: "square.grid.3x3")
            }
        }
        .onAppear { ProbeTrace.add("menu appears") }
        .onDisappear { ProbeTrace.add("menu goes") }
    }
}
