import SwiftUI

/// What on the game screen the tour points at, marked with `tourTarget(_:)` wherever the control is
enum TourTarget: Hashable {
    case console, inputLine, scripts, settings
}

/// The steps of desktop Mudlet's UI tour (TUiTour.cpp), in its order, each at the game screen's control for it
enum TourStep: Int, CaseIterable {
    case welcome, console, inputLine, scripts, settings, done

    var title: LocalizedStringResource {
        switch self {
        case .welcome: .tourWelcomeTitle
        case .console: .tourConsoleTitle
        case .inputLine: .tourInputTitle
        case .scripts: .tourScriptsTitle
        case .settings: .tourSettingsTitle
        case .done: .tourDoneTitle
        }
    }

    var body: LocalizedStringResource {
        switch self {
        case .welcome: .tourWelcome
        case .console: .tourConsole
        case .inputLine: .tourInput
        case .scripts: .tourScripts
        case .settings: .tourSettings
        case .done: .tourDone
        }
    }

    var target: TourTarget? {
        switch self {
        case .welcome, .done: nil
        case .console: .console
        case .inputLine: .inputLine
        case .scripts: .scripts
        case .settings: .settings
        }
    }
}

/// Whether the game screen's tour is still to show: until it starts (`started`), and again after `takeAgain`, which
/// Help's "Take a UI tour" is to call, as Android's does. Kept in `UserDefaults` under Android's key, `gameTourShown`:
/// the player's data. A UI test's run (`-resetForUITests YES`) starts with it due, as `MudletApp` clears the defaults.
@MainActor
struct GameTourShown {
    static let key = "gameTourShown"

    let defaults: UserDefaults

    var due: Bool { !defaults.bool(forKey: Self.key) }

    func started() { defaults.set(true, forKey: Self.key) }

    func takeAgain() { defaults.set(false, forKey: Self.key) }
}

/// Where each marked control is, in global coordinates. Not an anchor preference: the navigation bar's toolbar items are
/// hosted apart from the screen, and no preference of theirs reaches a view above them, though the environment reaches
/// them.
@MainActor @Observable
final class TourTargets {
    var frames: [TourTarget: CGRect] = [:]
}

extension EnvironmentValues {
    @Entry var tourTargets: TourTargets?
    /// The spotlight's ring as an element the UI tests can find, `tourSpotlight`, where it is hidden from VoiceOver
    @Entry var tourSpotlightForTests = false
}

private struct TourTargetMark: ViewModifier {
    let target: TourTarget
    @Environment(\.tourTargets) private var targets

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                targets?.frames[target] = $0
            }
            .onDisappear { targets?.frames[target] = nil }
    }
}

extension View {
    /// Marks the control the tour's step for target points at, by what it is rather than where it is
    func tourTarget(_ target: TourTarget) -> some View {
        modifier(TourTargetMark(target: target))
    }

    /// The game screen with its tour over it while the tour is due (`GameTourShown`): a card per step, as desktop's
    /// tour has, at the other end of the screen from the control the step is about, which is lit through the dimmed
    /// screen. It waits while held, or while `calloutsHeld` is set above it, as a launch notice does, for something
    /// more urgent over the screen to be answered. It is marked shown as it starts, as desktop's is, so leaving it
    /// partway does not bring it back. While it shows, VoiceOver reads the card
    /// alone, and each step once as it comes. Feature callouts wait while it shows or is held.
    func gameTour(held: Bool, shown: GameTourShown = GameTourShown(defaults: .standard)) -> some View {
        modifier(GameTourHost(held: held, shown: shown))
    }
}

private struct GameTourHost: ViewModifier {
    let held: Bool
    let shown: GameTourShown

    // Held for whatever holds the callouts over the whole app, such as a launch notice
    @Environment(\.calloutsHeld) private var heldAbove

    // Not kept with the scene: a tour left partway ends, as desktop's does, and is marked shown as it starts
    @State private var step = -1
    @State private var targets = TourTargets()

    private var showing: TourStep? { TourStep(rawValue: step) }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(showing != nil)
            // Nor do keys reach it, such as the input line's, while the tour shows
            .disabled(showing != nil)
            .environment(\.calloutsHeld, held || heldAbove || showing != nil)
            .environment(\.tourTargets, targets)
            .overlay {
                if let showing {
                    GeometryReader { proxy in
                        let origin = proxy.frame(in: .global).origin
                        TourCard(
                            step: showing,
                            spotlight: showing.target.flatMap { targets.frames[$0] }
                                .map { $0.offsetBy(dx: -origin.x, dy: -origin.y) },
                            height: proxy.size.height,
                            onStep: { step = $0.rawValue },
                            onClose: { step = -1 })
                    }
                }
            }
            .task(id: held || heldAbove) {
                if !held && !heldAbove && showing == nil && shown.due {
                    shown.started()
                    step = TourStep.welcome.rawValue
                }
            }
    }
}

private struct TourCard: View {
    let step: TourStep
    let spotlight: CGRect?
    let height: CGFloat
    let onStep: (TourStep) -> Void
    let onClose: () -> Void

    // VoiceOver moves to each step's title as it comes, and reads on from there
    @AccessibilityFocusState private var titleFocused: Bool
    @Environment(\.tourSpotlightForTests) private var spotlightForTests

    // Desktop's spotlightMargin
    private static let margin: CGFloat = 6
    private static let corner: CGFloat = 12

    var body: some View {
        let around = spotlight?.insetBy(dx: -Self.margin, dy: -Self.margin)
        ZStack(alignment: place(around)) {
            Path { path in
                path.addRect(CGRect(x: -10_000, y: -10_000, width: 20_000, height: 20_000))
                if let around {
                    path.addRoundedRect(in: around, cornerSize: CGSize(width: Self.corner, height: Self.corner))
                }
            }
            .fill(Color.black.opacity(0.6), style: FillStyle(eoFill: true))
            // Nothing under the tour takes a touch while it shows
            .contentShape(Rectangle())
            .onTapGesture {}
            .accessibilityHidden(true)
            if let around {
                RoundedRectangle(cornerRadius: Self.corner)
                    // White, over the dimmed screen, in light and dark alike
                    .stroke(Color.white, lineWidth: 3)
                    .frame(width: around.width, height: around.height)
                    // Before position, which spreads the view over its parent
                    .accessibilityElement()
                    .accessibilityIdentifier("tourSpotlight")
                    .accessibilityHidden(!spotlightForTests)
                    .position(x: around.midX, y: around.midY)
            }
            card(spotlit: around != nil)
                .frame(maxWidth: 560, maxHeight: room(around))
                .padding()
        }
        .task(id: step) {
            titleFocused = true
        }
    }

    private func card(spotlit: Bool) -> some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        // Opaque, so its text keeps its contrast over the dimmed screen; the shadow is the card's, not its text's
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
                .shadow(radius: 6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(.tourName))
        // Whether a spotlight shows, for the UI tests: VoiceOver reads no identifier, and the spotlight is hidden from it
        .accessibilityIdentifier(spotlit ? "tourCard.spotlit" : "tourCard")
        .accessibilityAddTraits(.isModal)
    }

    private var content: some View {
        let last = step == TourStep.allCases.last
        return VStack(alignment: .leading, spacing: 8) {
            Text(step.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            Text(step.body)
            Text(.tourProgress(step.rawValue + 1, TourStep.allCases.count))
                .font(.footnote)
            ViewThatFits(in: .horizontal) {
                HStack { buttons(last: last) }
                VStack(alignment: .trailing) { buttons(last: last) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(20)
    }

    @ViewBuilder private func buttons(last: Bool) -> some View {
        if !last {
            Button(action: onClose) { Text(.tourSkip) }
                .keyboardShortcut(.cancelAction)
        }
        if let previous = TourStep(rawValue: step.rawValue - 1) {
            Button {
                onStep(previous)
            } label: {
                Text(.tourBack)
            }
            // The shortcut's automatic localization mirrors it to the right arrow in a right-to-left layout
            .keyboardShortcut(.leftArrow, modifiers: [])
        }
        Button {
            if let next = TourStep(rawValue: step.rawValue + 1) { onStep(next) } else { onClose() }
        } label: {
            Text(last ? LocalizedStringResource.tourFinish : .tourNext)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        if last {
            // Escape finishes too where Skip tour, which has it on the other steps, is not; a key alone, for the keyboard
            Button(action: onClose) { EmptyView() }
                .keyboardShortcut(.cancelAction)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    /// How tall the card may be: the room on its side of the spotlight, or, where the spotlight leaves little, as a
    /// console does, at least two fifths of the screen, over the spotlight's edge; the card scrolls past that
    private func room(_ around: CGRect?) -> CGFloat {
        guard let around else { return height * 0.8 }
        let side = around.midY > height / 2 ? around.minY : height - around.maxY
        return max(side - 32, height * 0.4)
    }

    /// Where the card goes: the other half of the screen from the spotlight, or the middle without one
    private func place(_ around: CGRect?) -> Alignment {
        guard let around else { return .center }
        return around.midY > height / 2 ? .top : .bottom
    }
}
