import SwiftUI

/// What on the game screen the tour points at, marked with `tourTarget(_:)` wherever the control is
enum TourTarget: Hashable {
    case console, inputLine, scripts, settings

    /// Which button of the title bar it is, by its accessibility identifier; nil for a control on the screen itself
    fileprivate var barItem: String? {
        switch self {
        case .console, .inputLine: nil
        case .scripts: AccessibilityIDs.titleBarScripts
        case .settings: AccessibilityIDs.titleBarMenu
        }
    }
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
/// Help and about's "Take a UI tour" calls, as Android's does. Kept in `UserDefaults` under Android's key,
/// `gameTourShown`: the player's data. A UI test's run (`-resetForUITests YES`) starts with it due, as `MudletApp`
/// clears the defaults.
@MainActor
struct GameTourShown {
    static let key = "gameTourShown"

    let defaults: UserDefaults

    var due: Bool { !defaults.bool(forKey: Self.key) }

    func started() { defaults.set(true, forKey: Self.key) }

    func takeAgain() { defaults.set(false, forKey: Self.key) }
}

/// The controls marked for the tour, and which game screens are up with nothing over them (`tourScreen(ready:)`)
@MainActor @Observable
final class TourTargets {
    private struct Mark {
        weak var view: UIView?
    }

    /// Each one's views, the newest last: a switch of games has two screens up for a moment, and either may go first
    @ObservationIgnored private var marks: [TourTarget: [Mark]] = [:]
    /// What the tour is drawn in, while it shows
    @ObservationIgnored fileprivate weak var space: UIView?
    var readyScreens: Set<UUID> = []

    func mark(_ target: TourTarget, by view: UIView) {
        marks[target] = (marks[target] ?? []).filter { $0.view != nil } + [Mark(view: view)]
    }

    /// Where the control is now in what the tour is drawn in, from the left in every layout; nil while it is not on the
    /// screen. Asked of UIKit each time, as it does not say when it moves one
    func frame(of target: TourTarget) -> CGRect? {
        guard let space, let window = space.window else { return nil }
        if let view = marks[target]?.last(where: { $0.view?.window != nil })?.view {
            return view.convert(view.bounds, to: space)
        }
        return target.barItem.flatMap { Self.frame(ofBarItem: $0, in: space, of: window) }
    }

    /// Asked of the title bar: from iOS 26 it draws a toolbar's buttons itself, and what SwiftUI lays out for one, a view
    /// marking its place included, is in no window
    private static func frame(ofBarItem identifier: String, in space: UIView, of window: UIWindow) -> CGRect? {
        var controllers = [window.rootViewController].compactMap(\.self)
        while let controller = controllers.popLast() {
            controllers += controller.children
            guard let bar = (controller as? UINavigationController)?.navigationBar, bar.window != nil,
                let item = bar.topItem
            else { continue }
            let buttons = (item.leadingItemGroups + item.trailingItemGroups).flatMap(\.barButtonItems)
            let button = buttons.first { $0.accessibilityIdentifier == identifier }
            if let frame = button?.frame(in: space) { return frame }
        }
        return nil
    }
}

extension EnvironmentValues {
    @Entry var tourTargets: TourTargets?
    /// Whether the spotlight's ring is an element the UI tests can find, `tourSpotlight`; otherwise VoiceOver skips it
    @Entry var tourSpotlightForTests = false
}

private struct TourTargetMark: ViewModifier {
    let target: TourTarget
    @Environment(\.tourTargets) private var targets

    func body(content: Content) -> some View {
        let marked = content.background {
            if let targets { TourTargetView(target: target, targets: targets) }
        }
        if let barItem = target.barItem {
            marked.accessibilityIdentifier(barItem)
        } else {
            marked
        }
    }
}

/// An empty view the size of the control, for UIKit to say where it is
private struct TourTargetView: UIViewRepresentable {
    let target: TourTarget
    let targets: TourTargets

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        targets.mark(target, by: view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

/// An empty view the size of the tour, for the controls' places in it
private struct TourSpace: UIViewRepresentable {
    let targets: TourTargets

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        targets.space = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

private struct TourScreenMark: ViewModifier {
    let ready: Bool
    @Environment(\.tourTargets) private var targets
    // Its own, not the game's name: a switch of games puts the next screen in before or after the last one goes
    @State private var id = UUID()
    @State private var onScreen = false

    func body(content: Content) -> some View {
        content
            .onAppear { onScreen = true }
            // Here too, not by the change alone: a screen taken away, as a switch of games or the last one's close
            // does, is not there to see its change
            .onDisappear {
                onScreen = false
                targets?.readyScreens.remove(id)
            }
            .onChange(of: ready && onScreen, initial: true) { _, now in
                if now {
                    targets?.readyScreens.insert(id)
                } else {
                    targets?.readyScreens.remove(id)
                }
            }
    }
}

extension View {
    /// Marks the control the tour's step for target points at, by what it is rather than where it is
    func tourTarget(_ target: TourTarget) -> some View {
        modifier(TourTargetMark(target: target))
    }

    /// Marks the game screen the tour is about, ready while it shows with nothing over it: the tour waits for one
    func tourScreen(ready: Bool) -> some View {
        modifier(TourScreenMark(ready: ready))
    }

    /// The game screen with its tour over it while the tour is due (`GameTourShown`): a card per step, as desktop's
    /// tour has, at the other end of the screen from the control the step is about, which is lit through the dimmed
    /// screen. It waits for a game screen to be ready (`tourScreen(ready:)`), and while held, or while `calloutsHeld`
    /// is set above it, as a launch notice does, for something more urgent over the screen to be answered. It is marked
    /// shown as it starts, as desktop's is, so leaving it partway does not bring it back, and starts again once
    /// `GameTourShown.takeAgain()` makes it due. While it shows, VoiceOver reads the card alone, and each step once as
    /// it comes. Feature callouts wait while it shows or is held, but not while it `waits` for another game's screen.
    func gameTour(
        held: Bool, waits: Bool = false, shown: GameTourShown = GameTourShown(defaults: .standard)
    ) -> some View {
        modifier(GameTourHost(held: held, waits: waits, shown: shown))
    }
}

private struct GameTourHost: ViewModifier {
    let held: Bool
    let waits: Bool
    let shown: GameTourShown
    // Read again as Help and about's "Take a UI tour" clears it, wherever that is
    @AppStorage private var seen: Bool

    init(held: Bool, waits: Bool, shown: GameTourShown) {
        self.held = held
        self.waits = waits
        self.shown = shown
        _seen = AppStorage(wrappedValue: false, GameTourShown.key, store: shown.defaults)
    }

    // Held for whatever holds the callouts over the whole app, such as a launch notice
    @Environment(\.calloutsHeld) private var heldAbove

    // Not kept with the scene: a tour left partway ends, as desktop's does, and is marked shown as it starts
    @State private var step = -1
    @State private var targets = TourTargets()
    @State private var scroll = TourScroll()

    private var showing: TourStep? { TourStep(rawValue: step) }
    private var waiting: Bool { held || waits || heldAbove || targets.readyScreens.isEmpty }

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
                        // UIKit does not say when it moves a control, as it does a bar's items when the screen turns
                        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                            TourCard(
                                step: showing,
                                spotlight: showing.target.flatMap { targets.frame(of: $0) },
                                height: proxy.size.height,
                                scroll: scroll,
                                onStep: { step = $0.rawValue },
                                onClose: { step = -1 }
                            )
                        }
                        .background { TourSpace(targets: targets) }
                        .background { keys }
                    }
                }
            }
            .task(id: [waiting, seen]) {
                if !waiting && showing == nil && shown.due {
                    shown.started()
                    step = TourStep.welcome.rawValue
                }
            }
    }

    /// Return for the next step, the left arrow for the one before, Escape, which leaves the tour or finishes it, and
    /// the up and down arrows for words that scroll, which hold nothing a keyboard could otherwise move to.
    /// Here rather than on the card's buttons, which come and go with the steps: SwiftUI kept a shortcut's action from
    /// an earlier step, so that Return, or the arrow, did nothing. These read the step as the key is pressed
    private var keys: some View {
        Group {
            Button {
                // Not a tour just closed, whose keys may be there a moment longer: it would start again
                guard let showing else { return }
                step = TourStep(rawValue: showing.rawValue + 1)?.rawValue ?? -1
            } label: {
                EmptyView()
            }
            .keyboardShortcut(.defaultAction)
            Button {
                if step > 0 { step -= 1 }
            } label: {
                EmptyView()
            }
            // The shortcut's automatic localization mirrors it to the right arrow in a right-to-left layout
            .keyboardShortcut(.leftArrow, modifiers: [])
            Button {
                step = -1
            } label: {
                EmptyView()
            }
            .keyboardShortcut(.cancelAction)
            Button {
                scroll.by(pages: -1)
            } label: {
                EmptyView()
            }
            .keyboardShortcut(.upArrow, modifiers: [])
            Button {
                scroll.by(pages: 1)
            } label: {
                EmptyView()
            }
            .keyboardShortcut(.downArrow, modifiers: [])
        }
        // Clear rather than .hidden(), which takes a button's keyboard shortcut away with it
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Where a step's words that scroll are, for the keys above, which stay while the steps come and go
@MainActor
private final class TourScroll {
    struct Place: Equatable {
        var top: CGFloat = 0
        var foot: CGFloat = 0
        var page: CGFloat = 0
    }

    var place = Place()
    var move: ((CGFloat) -> Void)?

    /// Most of a page, so that the line last read stays in sight
    func by(pages: CGFloat) {
        move?(min(max(place.top + pages * place.page * 0.75, 0), max(place.foot, 0)))
    }
}

/// A step's words, taller than their room
private struct TourWords<Content: View>: View {
    let scroll: TourScroll
    @ViewBuilder let content: Content
    @State private var position = ScrollPosition()

    var body: some View {
        ScrollView { content }
            .scrollPosition($position)
            .scrollIndicatorsFlash(onAppear: true)
            .onScrollGeometryChange(for: TourScroll.Place.self) {
                TourScroll.Place(
                    top: $0.contentOffset.y, foot: $0.contentSize.height - $0.containerSize.height,
                    page: $0.containerSize.height)
            } action: { _, now in
                scroll.place = now
            }
            .onAppear { scroll.move = { position.scrollTo(y: $0) } }
    }
}

private struct TourCard: View {
    let step: TourStep
    let spotlight: CGRect?
    let height: CGFloat
    let scroll: TourScroll
    let onStep: (TourStep) -> Void
    let onClose: () -> Void

    // VoiceOver moves to each step's title as it comes, and reads on from there
    @AccessibilityFocusState private var titleFocused: Bool
    @Environment(\.tourSpotlightForTests) private var spotlightForTests
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var textSize

    // Desktop's spotlightMargin
    private static let margin: CGFloat = 6
    private static let corner: CGFloat = 12
    /// Higher than what the title leaves of any iPhone on its side, and lower than of any upright
    private static let lowHeight: CGFloat = 450

    var body: some View {
        let around = spotlight?.insetBy(dx: -Self.margin, dy: -Self.margin)
        ZStack(alignment: place(around)) {
            Group {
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
                        // Its frame for accessibility, and the UI tests: a stroked shape's own takes in the line's width
                        .contentShape(.accessibility, Rectangle())
                        // Before position, which spreads the view over its parent
                        .accessibilityElement()
                        .accessibilityIdentifier("tourSpotlight")
                        .accessibilityHidden(!spotlightForTests)
                        .position(x: around.midX, y: around.midY)
                }
            }
            // The spotlight is measured from the left, which a right-to-left layout would take for the right
            .environment(\.layoutDirection, .leftToRight)
            card
                .frame(maxWidth: 560, maxHeight: room(around))
                .padding()
        }
        .task(id: step) {
            // Off first: the title of a step that scrolls is a new one, and VoiceOver on the last one's would have left
            // this set, so that setting it moved nothing
            titleFocused = false
            try? await Task.sleep(for: .milliseconds(100))
            // A step gone already leaves this to the next one's task
            guard !Task.isCancelled else { return }
            titleFocused = true
        }
    }

    private var card: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 0) {
                words
                buttons
            }
            // Too tall, the words scroll, over buttons that stay in sight, small enough for one row to leave them the room
            VStack(spacing: 0) {
                scrolling { words }
                Divider()
                buttons
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
        // Opaque, so its text keeps its contrast over the dimmed screen; the shadow is the card's, not its text's
        .background {
            RoundedRectangle(cornerRadius: 16)
                // Dark's own background is black, as the dimmed screen around the card is
                .fill(Color(colorScheme == .dark ? .secondarySystemBackground : .systemBackground))
                .shadow(radius: 6)
        }
        .overlay {
            // The shadow is the light appearance's edge, and none on black
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color(.systemGray), lineWidth: 1)
                .opacity(colorScheme == .dark ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(.tourName))
        .accessibilityIdentifier("tourCard")
        .accessibilityAddTraits(.isModal)
    }

    private func scrolling(@ViewBuilder _ content: () -> some View) -> some View {
        TourWords(scroll: scroll, content: content)
            // Each step from its top, not from where the last one was scrolled to
            .id(step)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Each as tall as its lines: the card's room, which a long step fills, would else take a little off the
            // last line, which the audit finds clipped
            Text(step.title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            Text(step.body)
                .fixedSize(horizontal: false, vertical: true)
            Text(.tourProgress(step.rawValue + 1, TourStep.allCases.count))
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding([.top, .horizontal], 20)
        .padding(.bottom, 8)
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack { eachButton }
            VStack(alignment: .trailing) { eachButton }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding([.bottom, .horizontal], 20)
        .padding(.top, 8)
    }

    @ViewBuilder private var eachButton: some View {
        let last = step == TourStep.allCases.last
        if !last {
            Button(action: onClose) { Text(.tourSkip) }
        }
        if let previous = TourStep(rawValue: step.rawValue - 1) {
            Button {
                onStep(previous)
            } label: {
                Text(.tourBack)
            }
        }
        Button {
            if let next = TourStep(rawValue: step.rawValue + 1) { onStep(next) } else { onClose() }
        } label: {
            Text(last ? LocalizedStringResource.tourFinish : .tourNext)
        }
        .buttonStyle(FilledButtonStyle())
    }

    /// How tall the card may be: the room on its side of the spotlight, or, where the spotlight leaves little, as a
    /// console does, at least two fifths of the screen, over the spotlight's edge, or three quarters where large text
    /// needs it, or four fifths on a phone on its side, which has no less for a step's words; the words scroll past that
    private func room(_ around: CGRect?) -> CGFloat {
        guard let around else { return height * 0.8 }
        let side = around.midY > height / 2 ? around.minY : height - around.maxY
        let least = height < Self.lowHeight ? 0.8 : textSize.isAccessibilitySize ? 0.75 : 0.4
        return max(side - 32, height * least)
    }

    /// Where the card goes: the other half of the screen from the spotlight, or the middle without one
    private func place(_ around: CGRect?) -> Alignment {
        guard let around else { return .center }
        return around.midY > height / 2 ? .top : .bottom
    }
}
