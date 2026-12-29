import GameController
import MudletCore
import SwiftUI

/// What decides whether the movement pad shows, besides its setting: the on-screen keyboard and a hardware one
@MainActor @Observable
final class PadConditions {
    static let shared = PadConditions()

    private(set) var keyboardUp = false
    /// The Thumb pad folded into its walking figure under the input line, giving its rows back to the text; while the
    /// app runs, not across starts
    var thumbFolded = false
    private(set) var hardwareKeyboard = PadConditions.keyboardAttached
    /// How many times a hardware keyboard's keys went down or up, whatever has the focus. Not observed: each key would
    /// make a view that reads it again
    @ObservationIgnored private(set) var keysPressed = 0

    /// Whether a game opened is typed in at once, and a question over it reached by the arrows. As
    /// `hardwareKeyboard`, but in a UI test only with the keyboard it asked for: the simulator reports the Mac's while it
    /// shows its own, which would then be over half of each game a test opens
    var typedWithKeyboard: Bool {
        #if DEBUG
            let defaults = UserDefaults.standard
            if defaults.bool(forKey: "resetForUITests") || defaults.bool(forKey: "keepUITestEngine") {
                return hardwareKeyboard && Self.keepsKeyboard
            }
        #endif
        return hardwareKeyboard
    }

    /// Whether a hardware keyboard is attached; never with the launch argument `-ignoreHardwareKeyboard YES`, in debug
    /// builds only, as the simulator reports the Mac's keyboard while it shows its own, and a phone's tests of the pad
    /// need neither
    private static var keyboardAttached: Bool {
        #if DEBUG
            if UserDefaults.standard.bool(forKey: "ignoreHardwareKeyboard") { return false }
            if keepsKeyboard { return true }
        #endif
        return GCKeyboard.coalesced != nil
    }

    #if DEBUG
        /// Whether the simulator is to have a hardware keyboard for as long as the app runs, by the launch argument
        /// `-keepHardwareKeyboard YES`: without one iPadOS keeps no keyboard focus, and the simulator attaches one only
        /// while a UI test presses a key
        private static var keepsKeyboard: Bool { UserDefaults.standard.bool(forKey: "keepHardwareKeyboard") }

        /// Keeps a hardware keyboard attached if asked. Any other UI test starts with none, as the simulator keeps an
        /// earlier test's after its app has gone, and an iPhone's puts no on-screen keyboard up while it has one that
        /// has ever typed.
        ///
        /// By UIKit's private call, which is why no release build has it, and again and again, as a key XCTest types
        /// takes the keyboard away
        static func setKeyboardForUITests() {
            KeyProbe.start()
            guard keepsKeyboard || UserDefaults.standard.bool(forKey: "resetForUITests") else { return }
            let path = "/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices"
            guard let library = dlopen(path, RTLD_NOW),
                let symbol = dlsym(library, "GSEventSetHardwareKeyboardAttached")
            else { fatalError("no call to attach a keyboard") }
            typealias Attach = @convention(c) (Bool, UInt32) -> Void
            let attach = unsafeBitCast(symbol, to: Attach.self)
            guard keepsKeyboard else {
                attach(false, 0)
                return
            }
            let mode = UserDefaults.standard.string(forKey: "keyboardMode") ?? "always"
            KeyProbe.log("mode \(mode)")
            Task {
                if mode == "once" { attach(true, 0) }
                while !Task.isCancelled {
                    switch mode {
                    case "always": attach(true, 0)
                    case "until": if !KeyProbe.fieldOn { attach(true, 0) }
                    case "late": if KeyProbe.fieldOn { attach(true, 0) }
                    default: if GCKeyboard.coalesced == nil { KeyProbe.log("no keyboard") }
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
    #endif

    /// Whether one is down, whose repeats `keysPressed` does not count
    var keyHeld: Bool { GCKeyboard.coalesced?.keyboardInput?.isAnyKeyPressed == true }

    private func followKeys() {
        // On the main queue, its default
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { _, _, code, down in
            KeyProbe.log("GC \(code.rawValue) \(down)")
            MainActor.assumeIsolated { PadConditions.shared.keysPressed += 1 }
        }
    }

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PadConditions.shared.keyboardUp = true }
        }
        center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PadConditions.shared.keyboardUp = false }
        }
        center.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                PadConditions.shared.hardwareKeyboard = PadConditions.keyboardAttached
                PadConditions.shared.followKeys()
            }
        }
        followKeys()
        // Another keyboard may still be attached
        center.addObserver(forName: .GCKeyboardDidDisconnect, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PadConditions.shared.hardwareKeyboard = PadConditions.keyboardAttached }
        }
    }
}

/// Whether the pad of `design` is the Thumb pad folded into its walking figure, so not drawn
@MainActor
func thumbPadFolded(design: String) -> Bool {
    PadConditions.shared.thumbFolded && design == MovementPadDesign.thumb.rawValue
}

/// The movement pad's settings, kept in `UserDefaults` under Android's names for them, which are stored names
enum PadSettings {
    static let shown = "movementPad"
    static let design = "movementPadDesign"
    static let side = "movementPadSide"
    static let overText = "movementPadOverText"
    static let overTextX = "movementPadOverTextX"
    static let overTextY = "movementPadOverTextY"

    /// A game's "Diagonal directions", kept only while off, so a game from before the switch has them
    static func diagonalsKey(_ game: String) -> String { "movementPadDiagonals:" + game.lowercased() }

    static func diagonals(_ game: String) -> Bool {
        UserDefaults.standard.object(forKey: diagonalsKey(game)) as? Bool ?? true
    }

    static func setDiagonals(_ on: Bool, game: String) {
        if on {
            UserDefaults.standard.removeObject(forKey: diagonalsKey(game))
        } else {
            UserDefaults.standard.set(false, forKey: diagonalsKey(game))
        }
    }
}

/// The game's movement pad with its settings, walking in `game`: under the input line, or over the text with its
/// move button (`move`).
struct GameMovementPad<Move: View>: View {
    let game: GameSession
    @ViewBuilder var move: Move

    @AppStorage(PadSettings.shown) private var padOn = true
    @AppStorage(PadSettings.design) private var design = MovementPadDesign.swipe.rawValue
    @AppStorage(PadSettings.side) private var side = "RIGHT"
    @State private var diagonals = true
    // The pad under the input line and the one over the text swap in an order SwiftUI does not promise
    @State private var watcher = UUID()

    var body: some View {
        if !thumbPadFolded(design: design) { pad }
    }

    private var pad: some View {
        MovementPad(
            design: MovementPadDesign(rawValue: design) ?? .swipe,
            diagonals: PadDiagonals(game: game.name, on: diagonals),
            side: side == "LEFT" ? .left : .right,
            onWalk: walk,
            onHide: { padOn = false },
            onDesign: { design = $0.rawValue },
            onDiagonals: {
                diagonals = $0
                PadSettings.setDiagonals($0, game: game.name)
            },
            onSide: { side = $0 == .left ? "LEFT" : "RIGHT" },
            onFold: { PadConditions.shared.thumbFolded = true },
            exits: game.roomExits
        ) { move }
        // On each appearing, as a pad can disappear and come back without being made again
        .onAppear {
            diagonals = PadSettings.diagonals(game.name)
            watchExits()
        }
        // The game's editor changes it too, beside the game on an iPad. Not @AppStorage, which is told of no change to a
        // key with a dot in it, as a game's name may have
        .onReceive(
            NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)
        ) { _ in
            diagonals = PadSettings.diagonals(game.name)
        }
        .onChange(of: design) { watchExits() }
        .onDisappear { game.watchRoomExits(false, by: watcher) }
    }

    // So that a player with another design costs the engine no roomInfo
    private func watchExits() { game.watchRoomExits(design == MovementPadDesign.exits.rawValue, by: watcher) }

    // The profile's own walking where it binds the number pad's key for the way, else the mapper's word, sent as if
    // typed, so that aliases see it and the history and the suggestions learn it
    private func walk(_ key: MovementKey) {
        try? key.walk(game.engine, bindings: game.keyBindings) { word in
            game.engine.send(word)
            CommandSuggestions.state(for: game.name).sent(word)
        }
    }
}

extension GameMovementPad where Move == EmptyView {
    init(game: GameSession) { self.init(game: game) { EmptyView() } }
}

/// The folded Thumb pad's walking figure, at the start of the row under the input line, which unfolds it
struct UnfoldPadButton: View {
    @AppStorage(PadSettings.design) private var design = MovementPadDesign.swipe.rawValue

    var body: some View {
        if thumbPadFolded(design: design) {
            Button {
                PadConditions.shared.thumbFolded = false
            } label: {
                Label {
                    Text(.movementPadUnfold)
                } icon: {
                    Image(systemName: "figure.walk")
                }
            }
            .labelStyle(.iconTarget)
        }
    }
}

/// Whether the game's pad shows at all, in a window `width` points wide: not while input is hidden, a keyboard is
/// up or attached, or the window is too small (`MovementPadLayout.shown`)
@MainActor
func movementPadShown(game: GameSession, enabled: Bool, width: CGFloat, compactHeight: Bool) -> Bool {
    let conditions = PadConditions.shared
    return MovementPadLayout.shown(
        enabled: enabled, hiddenInput: game.hidesInput, hardwareKeyboard: conditions.hardwareKeyboard,
        keyboardUp: conditions.keyboardUp, width: Int(width),
        // A compact height is a phone on its side, too low for the pad
        height: compactHeight ? 0 : MovementPadLayout.minHeight)
}

/// The movement pad over the game's text, where the player put it (`PadPlace`), kept inside the console's area less a
/// margin. At rest it lets the text show through; a finger or a pointer on it, VoiceOver, Increase Contrast or Reduce
/// Transparency makes it opaque. Its move button is dragged to move it, or lists the moves, which VoiceOver has as
/// actions and after which it says where the pad is.
/// Where the console, with the `spare` height the pad under the input line takes from it, is too small to hold it
/// whole, it is not drawn, and `fits` says so, for the pad under the input line to take its place; `placed` is where
/// it is drawn, in the console's space from its left, for the jump to the newest line to keep clear of: nil while it is
/// not, the folded Thumb pad among them.
struct MovementPadOverText: View {
    let game: GameSession
    let spare: CGFloat
    @Binding var fits: Bool
    @Binding var placed: PxRect?

    @AppStorage(PadSettings.shown) private var padOn = true
    @AppStorage(PadSettings.overText) private var overText = true
    @AppStorage(PadSettings.side) private var side = "RIGHT"
    @AppStorage(PadSettings.overTextX) private var storedX = -1.0
    @AppStorage(PadSettings.overTextY) private var storedY = -1.0
    @AppStorage(PadSettings.design) private var design = MovementPadDesign.swipe.rawValue
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.layoutDirection) private var direction
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // The size it had when last drawn, kept while it is not, to tell when it fits again: until its design, the text
    // size or the console's width changes it
    @State private var padSize = CGSize.zero
    @GestureState private var dragged: PadPlace? = nil
    @GestureState private var touched = false
    @State private var hovered = false

    // The text keeps an edge of this many points free around the pad
    private let margin = 8.0
    // At rest the fill lets the text show through, as the jump-to-newest button's does (`SeeThrough`); Increase
    // Contrast too asks for no text showing through the keys. The swipe pad's hint alone stays opaque, on its own
    // small backing (`MovementPad`), as its text must be read over any game's background
    private var fillOpacity: Double {
        contrast == .increased
            ? 1
            : SeeThrough.alpha(
                engaged: touched || hovered, voiceOver: voiceOver, reduceTransparency: reduceTransparency,
                resting: SeeThrough.padResting)
    }

    private var padSide: MovementPadSide { side == "LEFT" ? .left : .right }

    private var place: PadPlace {
        storedX < 0 || storedY < 0 ? .corner(padSide) : PadPlace(storedX, storedY).on(padSide)
    }

    var body: some View {
        GeometryReader { geometry in
            let area = Size(
                width: Int(geometry.size.width - 2 * margin), height: Int(geometry.size.height - 2 * margin))
            let pad = Size(width: Int(padSize.width), height: Int(padSize.height))
            // As if the pad under the line were not there, or the console it shrinks would keep it there for good
            let fitting = PadPlace.fits(area: Size(width: area.width, height: area.height + Int(spare)), pad: pad)
            let wanted =
                overText && !thumbPadFolded(design: design)
                && movementPadShown(
                    game: game, enabled: padOn, width: geometry.size.width, compactHeight: verticalSizeClass == .compact
                )
            let shown = wanted && fitting
            let at = (dragged ?? place).offset(area: area, pad: pad)
            ZStack(alignment: .topLeading) {
                Color.clear.allowsHitTesting(false)
                if shown {
                    GameMovementPad(game: game) { moveButton(area: area, pad: pad) }
                        .environment(\.layoutDirection, direction)
                        // The text's colour, not the accent, as on Android: it is as far in tone from the fill as can
                        // be, where the accent all but vanishes in the grey a light fill makes over a dark game
                        .tint(Color.primary)
                        .padding(4)
                        // The fill alone eases, not the pad, which a drag moves at once
                        .background {
                            RoundedRectangle(cornerRadius: 12).fill(.regularMaterial).opacity(fillOpacity)
                                .animation(reduceMotion ? nil : .spring(duration: 0.25), value: fillOpacity)
                        }
                        .onHover { hovered = $0 }
                        .onGeometryChange(for: CGSize.self) {
                            $0.size
                        } action: {
                            padSize = $0
                        }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 0).updating($touched) { _, held, _ in held = true }
                        )
                        // Its keys' size is picked for the room inside the margin, where it is to fit
                        .frame(maxWidth: max(geometry.size.width - 2 * margin, 0), alignment: .topLeading)
                        .offset(x: margin + at.x, y: margin + at.y)
                }
            }
            .onChange(of: !wanted || fitting, initial: true) { fits = !wanted || fitting }
            // A pad hidden under the pointer hears of no leaving, and would come back opaque
            .onChange(of: shown) { _, now in if !now { hovered = false } }
            // Drawn again to be measured: not on a change of the console's height, which its move under the line makes
            .onChange(of: design) { if !fitting { padSize = .zero } }
            .onChange(of: typeSize) { if !fitting { padSize = .zero } }
            .onChange(of: geometry.size.width) { if !fitting { padSize = .zero } }
            .onChange(
                of: shown ? PxRect(margin + at.x, margin + at.y, padSize.width, padSize.height) : nil, initial: true
            ) { _, rect in placed = rect }
        }
        // The place is measured from the screen's left, as its side is, in a language written from the right too: an
        // offset in that language's layout would mirror it
        .environment(\.layoutDirection, .leftToRight)
    }

    private func moveButton(area: Size, pad: Size) -> some View {
        Menu {
            ForEach(PadMove.allCases, id: \.self) { move in
                Button {
                    moveTo(place.moved(move))
                } label: {
                    Text(moveName(move))
                }
            }
        } label: {
            Label {
                Text(.movementPadMove)
            } icon: {
                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
            }
        }
        .highPriorityGesture(
            // In the window's space, which a language written from the right does not mirror as it does the button's.
            // Stored once, as it ends: read back through the side before then, a place past the middle would mirror
            DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .updating($dragged) { drag, held, _ in
                    held = place.dragged(dx: drag.translation.width, dy: drag.translation.height, area: area, pad: pad)
                }
                .onEnded { drag in
                    put(place.dragged(dx: drag.translation.width, dy: drag.translation.height, area: area, pad: pad))
                }
        )
        .accessibilityActions {
            ForEach(PadMove.allCases, id: \.self) { move in
                Button {
                    moveTo(place.moved(move))
                } label: {
                    Text(moveName(move))
                }
            }
        }
    }

    private func moveTo(_ moved: PadPlace) {
        put(moved)
        let percent = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))
        AccessibilityNotification.Announcement(
            String(localized: .movementPadPlace(moved.x.formatted(percent), moved.y.formatted(percent)))
        ).post()
    }

    private func put(_ place: PadPlace) {
        storedX = place.x
        storedY = place.y
        side = place.side(or: padSide) == .left ? "LEFT" : "RIGHT"
    }

    private func moveName(_ move: PadMove) -> LocalizedStringResource {
        switch move {
        case .left: .movementPadMoveLeft
        case .right: .movementPadMoveRight
        case .up: .movementPadMoveUp
        case .down: .movementPadMoveDown
        case .topLeft: .movementPadMoveTopLeft
        case .topRight: .movementPadMoveTopRight
        case .bottomLeft: .movementPadMoveBottomLeft
        case .bottomRight: .movementPadMoveBottomRight
        }
    }
}
