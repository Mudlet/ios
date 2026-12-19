import MudletCore
import SwiftUI

/// The movement pad's designs, as Android's Settings.movementPadDesign. The raw values are stored names.
enum MovementPadDesign: String, CaseIterable {
    /// The three rows of keys
    case classic = "CURRENT"
    /// One strip that walks the way it is swiped, the pad a player has from the start
    case swipe = "SWIPE"
}

/// The movement pad, for walking with one thumb: a key for each way, or a strip to swipe across, which `onWalk` walks
/// (`MovementKey.walk`). West is on the left in every language, as on a map. Its buttons hide it (`onHide`) and pick
/// its design.
struct MovementPad: View {
    let design: MovementPadDesign
    let diagonals: PadDiagonals
    let onWalk: (MovementKey) -> Void
    let onHide: () -> Void
    let onDesign: (MovementPadDesign) -> Void

    @ScaledMetric(relativeTo: .body) private var scaledSide = Double(MovementPadLayout.keySide)

    // The keys grow with the text, but at the largest sizes they would overrun a phone: each smaller side down to the
    // least is tried in turn, and the first that fits the width offered is shown
    private var keySides: [Double] {
        let least = Double(MovementPadLayout.keySide)
        return scaledSide <= least ? [scaledSide] : Array(stride(from: scaledSide, to: least, by: -8)) + [least]
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(keySides, id: \.self) { keySide in
                HStack(alignment: .center, spacing: 8) {
                    buttons
                    switch design {
                    case .classic: ClassicKeys(side: keySide, diagonals: diagonals, onWalk: onWalk)
                    case .swipe: SwipeStrip(side: keySide, diagonals: diagonals, onWalk: onWalk)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("movementPad")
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
            Menu {
                Picker(selection: Binding(get: { design }, set: { onDesign($0) })) {
                    Text(.movementPadDesignSwipe).tag(MovementPadDesign.swipe)
                    Text(.movementPadDesignClassic).tag(MovementPadDesign.classic)
                } label: {
                    Text(.movementPadDesign)
                }
            } label: {
                Label {
                    Text(.movementPadDesign)
                } icon: {
                    Image(systemName: "square.grid.3x3")
                }
            }
        }
        .labelStyle(.iconTarget)
        .frame(minWidth: 44)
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

/// The Classic pad: in and out before the compass, up and down after, three rows of keys
private struct ClassicKeys: View {
    let side: Double
    let diagonals: PadDiagonals
    let onWalk: (MovementKey) -> Void

    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(MovementPadLayout.rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(MovementPadLayout.rows[row].indices, id: \.self) { column in
                        if let key = diagonals.kept(MovementPadLayout.rows[row][column]) {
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
                Text(.movementPadSwipe)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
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
