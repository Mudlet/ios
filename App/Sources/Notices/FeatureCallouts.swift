import MudletCore
import SwiftUI

/// A part of the UI a callout points out. The raw value names what is stored of it, so it is never renamed.
enum Feature: String, CaseIterable {
    /// Tapping the game's name, or Ctrl+Tab, to switch games, once two are open
    case gameSwitching

    var title: LocalizedStringResource {
        switch self {
        case .gameSwitching: .calloutSwitchGamesTitle
        }
    }

    var body: LocalizedStringResource {
        switch self {
        case .gameSwitching: .calloutSwitchGames
        }
    }
}

/// The app's feature callouts under desktop Mudlet's rules (`CalloutRules`), kept in `UserDefaults` (`StoredCallouts`).
/// One session is the app's run; one callout shows at a time.
@MainActor @Observable
final class FeatureCallouts {
    static let shared = FeatureCallouts(defaults: .standard)

    /// The callout on the screen, or nil
    private(set) var showing: Feature?
    /// Dismissed in this run, so a callout showing closes wherever the player reaches its feature
    private(set) var dismissedNow: Set<Feature> = []

    private let stored: StoredCallouts
    private let rules: CalloutRules

    /// A UI test's run (`-resetForUITests YES`) starts with every callout never shown, and not dismissed
    init(defaults: UserDefaults) {
        stored = StoredCallouts(store: defaults)
        if defaults.bool(forKey: "resetForUITests") {
            stored.reset(Feature.allCases.map(\.rawValue), dismissed: false)
        }
        rules = CalloutRules(store: stored)
    }

    /// The player dealt with feature, with Got it or by reaching it another way: it never shows again, and closes if it
    /// shows.
    func dismiss(_ feature: Feature) {
        rules.dismiss(feature.rawValue)
        dismissedNow.insert(feature)
    }

    func dismissed(_ feature: Feature) -> Bool { dismissedNow.contains(feature) || rules.dismissed(feature.rawValue) }

    /// Whether nothing else shows, so that feature's callout may
    func free(for feature: Feature) -> Bool { showing == nil || showing == feature }

    /// feature's callout appears, if the rules let it: an appearance is spent once its control has settled, not while
    /// it waits
    func appear(_ feature: Feature) -> Bool {
        guard rules.appear(feature.rawValue) else { return false }
        showing = feature
        return true
    }

    func gone(_ feature: Feature) {
        rules.gone(feature.rawValue)
        if showing == feature { showing = nil }
    }
}

extension EnvironmentValues {
    /// Whether callouts wait: while something more urgent shows over the screen, as a launch notice or the tour
    @Entry var calloutsHeld = false
}

/// A callout, its title, text and Got it, at the control it points out, as desktop Mudlet's TFeatureCallout: a popover
/// that stays until it is dealt with. It shows while wanted, once the control has settled, unless `calloutsHeld`, and
/// as `FeatureCallouts`' rules allow; VoiceOver moves to it as it appears. Got it dismisses it for good, as
/// `FeatureCallouts.dismiss` does wherever the player reaches the feature; a tap elsewhere only hides it, until a later
/// run.
struct FeatureCallout: ViewModifier {
    let feature: Feature
    let wanted: Bool
    let callouts: FeatureCallouts

    @Environment(\.calloutsHeld) private var held
    @State private var presented = false
    // VoiceOver moves to the callout's title as it appears, and reads on from there: an announcement would be cut
    // off by the popover taking the focus
    @AccessibilityFocusState private var titleFocused: Bool

    private var due: Bool {
        wanted && !held && callouts.free(for: feature) && !callouts.dismissed(feature)
    }

    func body(content: Content) -> some View {
        content
            .task(id: due) {
                guard due, !presented else { return }
                // As desktop's, for the control to settle where it stays
                try? await Task.sleep(for: .milliseconds(800))
                guard !Task.isCancelled, callouts.appear(feature) else { return }
                presented = true
            }
            .onChange(of: due) { _, isDue in
                if !isDue && presented { presented = false }
            }
            .popover(isPresented: $presented) {
                // At the largest text sizes the callout is taller than the room a popover has, so it scrolls there
                ViewThatFits(in: .vertical) {
                    callout
                    ScrollView { callout }
                }
                .frame(idealWidth: 360, maxWidth: 420)
                // Opaque under the text, as the popover's own background lets what is behind it show through
                .background(Color(.systemBackground))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("featureCallout")
                .presentationCompactAdaptation(.popover)
            }
            .onChange(of: presented) { _, isPresented in
                if !isPresented { callouts.gone(feature) }
            }
            // A control that goes while its callout shows takes the popover with it, without SwiftUI changing
            // presented
            .onDisappear {
                // Closed too, so that a control that comes back with its state, as a pushed screen's, shows it again
                // only as the rules allow
                if presented {
                    callouts.gone(feature)
                    presented = false
                }
            }
    }

    private var callout: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(feature.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
                .onAppear { titleFocused = true }
            Text(feature.body)
            HStack {
                Spacer()
                Button {
                    callouts.dismiss(feature)
                    presented = false
                } label: {
                    Text(.calloutGotIt)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding()
    }
}

extension View {
    /// Points out feature at this control while wanted (`FeatureCallout`).
    func featureCallout(_ feature: Feature, wanted: Bool, callouts: FeatureCallouts = .shared) -> some View {
        modifier(FeatureCallout(feature: feature, wanted: wanted, callouts: callouts))
    }
}
