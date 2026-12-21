import MudletCore
import SwiftUI

/// The first run with VoiceOver on asks, once, whether games are to be told a screen reader is in use, as Android's
/// `OfferScreenReaderSetting` does: the answer is the setting, which Settings changes later.
@MainActor
enum ScreenReaderOffer {
    static func shows(voiceOver: Bool, settings: AppSettings) -> Bool {
        voiceOver && !settings[AppSetting.screenReaderOffered]
    }

    /// The answer, for the games to come and for each game open now. A game that does not take it keeps what it had,
    /// as on Android: the question is not worth an error, and Settings shows each game's value.
    static func answer(_ tell: Bool, settings: AppSettings, open games: [ProfileSettings]) {
        _ = settings.setForEveryGame(AppSetting.advertiseScreenReader, tell, open: games)
        settings.set(AppSetting.screenReaderOffered, true)
    }
}

extension View {
    /// Asks `ScreenReaderOffer`'s question over this view while it is still to be asked
    func screenReaderOffer(engine: AppEngine) -> some View {
        modifier(ScreenReaderOfferAlert(engine: engine))
    }
}

private struct ScreenReaderOfferAlert: ViewModifier {
    let engine: AppEngine
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.launchNotices) private var launchNotices

    // Asked at once with the notice of how the last run ended, SwiftUI would show one of the two
    private var noticeUp: Bool {
        launchNotices.map { $0.notices.busy(in: $0.window) } ?? false
    }

    func body(content: Content) -> some View {
        content.alert(
            Text(.screenReaderOfferTitle),
            isPresented: Binding(
                get: { !noticeUp && ScreenReaderOffer.shows(voiceOver: voiceOver, settings: engine.settings) },
                // Put away unanswered, it is not asked again, as on Android
                set: { if !$0 { engine.settings.set(AppSetting.screenReaderOffered, true) } })
        ) {
            Button {
                answer(true)
            } label: {
                Text(.screenReaderOfferYes)
            }
            Button(role: .cancel) {
                answer(false)
            } label: {
                Text(.screenReaderOfferNo)
            }
        } message: {
            Text(.screenReaderOfferText)
        }
    }

    private func answer(_ tell: Bool) {
        ScreenReaderOffer.answer(tell, settings: engine.settings, open: engine.games.map(\.settings))
    }
}
