import MudletCore
import SwiftUI

/// A part of the UI a callout points out. The raw value names what is stored of it, so it is never renamed.
enum Feature: String, CaseIterable {
    /// Swiping or tapping the game's name, or Ctrl+Tab, to switch games, once two are open
    case gameSwitching

    var title: LocalizedStringResource {
        switch self {
        case .gameSwitching: .calloutSwitchGamesTitle
        }
    }

    /// VoiceOver takes the swipe for itself: its players switch with the title's actions
    func body(voiceOver: Bool) -> LocalizedStringResource {
        switch self {
        case .gameSwitching: voiceOver ? .calloutSwitchGamesVoiceOver : .calloutSwitchGames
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

    /// A UI test's run (`-resetForUITests YES`) starts with every callout never shown, and not dismissed unless
    /// `-calloutsDismissed YES`, which the tests about something else pass: a launch argument of the stored key itself
    /// would be a string, which `StoredCallouts` does not read as dismissed
    init(defaults: UserDefaults) {
        stored = StoredCallouts(store: defaults)
        if defaults.bool(forKey: "resetForUITests") {
            stored.reset(Feature.allCases.map(\.rawValue), dismissed: defaults.bool(forKey: "calloutsDismissed"))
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

/// Where a callout shows. `popover` at the control, modal as SwiftUI's popovers are: it takes the keyboard's focus,
/// and Return is its Got it, which suits a control the player is not typing at. `underTop` a card at the top of the
/// view it is on, under the navigation bar's middle, where the title is, as Android's is under the game's name: it
/// takes neither the keyboard's focus nor Return, so the game screen's input line keeps both.
enum CalloutPlace {
    case popover, underTop
}

/// A callout, its title, text and Got it, at the control it points out, as desktop Mudlet's TFeatureCallout: it stays
/// until it is dealt with. It shows while wanted, once the control has settled, unless `calloutsHeld`, and as
/// `FeatureCallouts`' rules allow. Got it dismisses it for good, as `FeatureCallouts.dismiss` does wherever the player
/// reaches the feature; a tap elsewhere hides a popover only, until a later run.
struct FeatureCallout: ViewModifier {
    let feature: Feature
    let wanted: Bool
    let place: CalloutPlace
    let callouts: FeatureCallouts

    @Environment(\.calloutsHeld) private var held
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var presented = false
    // In a popover VoiceOver moves to the callout's title as it appears, and reads on from there: an announcement
    // would be cut off by the popover taking the focus
    @AccessibilityFocusState private var titleFocused: Bool

    private var due: Bool {
        wanted && !held && callouts.free(for: feature) && !callouts.dismissed(feature)
    }

    func body(content: Content) -> some View {
        shown(content)
            .task(id: due) {
                guard due, !presented else { return }
                // As desktop's, for the control to settle where it stays
                try? await Task.sleep(for: .milliseconds(800))
                guard !Task.isCancelled, callouts.appear(feature) else { return }
                presented = true
                if place == .underTop {
                    // Said rather than moved to, so that VoiceOver stays at the input line, as TalkBack does on Android
                    GameSession.post(
                        String(
                            localized: .calloutAnnouncement(
                                String(localized: feature.title),
                                String(localized: feature.body(voiceOver: voiceOver)))),
                        assertive: false)
                }
            }
            .onChange(of: due) { _, isDue in
                if !isDue && presented { presented = false }
            }
            .onChange(of: presented) { _, isPresented in
                if !isPresented { callouts.gone(feature) }
            }
            // A control that goes while its callout shows takes the callout with it, without SwiftUI changing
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

    @ViewBuilder
    private func shown(_ content: Content) -> some View {
        switch place {
        case .popover:
            content
                .popover(isPresented: $presented) {
                    fitted
                        .frame(idealWidth: 360, maxWidth: 420)
                        // Opaque under the text, as the popover's own background lets what is behind it show through
                        .background(Color(.systemBackground))
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("featureCallout")
                        .presentationCompactAdaptation(.popover)
                }
        case .underTop:
            content
                .overlay(alignment: .top) {
                    if presented {
                        fitted
                            .frame(maxWidth: 420)
                            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: 2))
                            .shadow(radius: 8)
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("featureCallout")
                            .transition(.opacity)
                    }
                }
        }
    }

    /// The callout, or where it is taller than its room, as at the largest text sizes, its words scrolling over Got it
    private var fitted: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 0) {
                words
                gotIt
            }
            VStack(spacing: 0) {
                ScrollView { words }
                    .scrollIndicatorsFlash(onAppear: true)
                    // The least that is worth reading; its ideal height is all its words', which would never fit
                    .frame(minHeight: 90, idealHeight: 90)
                Divider()
                // Small enough to leave the words the room
                gotIt
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            // The keyboard leaves a phone on its side less than that
            ScrollView {
                VStack(spacing: 0) {
                    words
                    gotIt
                }
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(feature.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
                .onAppear { if place == .popover { titleFocused = true } }
            Text(feature.body(voiceOver: voiceOver))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding([.top, .horizontal])
        .padding(.bottom, 8)
    }

    private var gotIt: some View {
        Button {
            callouts.dismiss(feature)
            presented = false
        } label: {
            Text(.calloutGotIt)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(place == .popover ? KeyboardShortcut.defaultAction : nil)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding([.bottom, .horizontal])
        .padding(.top, 4)
    }
}

extension View {
    /// Points out feature at this control while wanted (`FeatureCallout`), in a popover unless place says otherwise
    func featureCallout(
        _ feature: Feature, wanted: Bool, place: CalloutPlace = .popover, callouts: FeatureCallouts = .shared
    ) -> some View {
        modifier(FeatureCallout(feature: feature, wanted: wanted, place: place, callouts: callouts))
    }
}
