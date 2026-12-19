import MudletCore
import SwiftUI

/// A message that shows for a while at the bottom of the screen and goes, as Android's snackbar: with a Close button,
/// and read by VoiceOver as it comes. message is set to show one, and set back to nil as it goes.
struct ToastNotice: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: message)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            self.message = nil
                        } label: {
                            Text(.noticeClose)
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    .shadow(radius: 4)
                    .padding()
                    .frame(maxWidth: 560)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("toast")
                    .task(id: message) {
                        AccessibilityNotification.Announcement(message).post()
                        // Long enough to read twice over, as a snackbar's long duration
                        try? await Task.sleep(for: .seconds(8))
                        if !Task.isCancelled { self.message = nil }
                    }
                }
            }
    }
}

extension View {
    func toastNotice(_ message: Binding<String?>) -> some View {
        modifier(ToastNotice(message: message))
    }
}

/// The game's offer of its secure port, as desktop Mudlet asks it and Android's game screen does: Connect securely,
/// No (which stops the offer for good) or Not now. An answer the engine does not take is said in a toast.
struct SecureOfferAlert: ViewModifier {
    let offer: SecureOffer
    let answer: (Bool) throws(EngineRefusal) -> Void

    @State private var refused: String?

    func body(content: Content) -> some View {
        content
            .alert(Text(.secureOfferTitle), isPresented: asking) {
                Button {
                    offer.answer(true, engine: answer)
                } label: {
                    Text(.secureOfferAccept)
                }
                Button {
                    offer.answer(false, engine: answer)
                } label: {
                    Text(.secureOfferDecline)
                }
                Button(role: .cancel) {
                    offer.putOffNow()
                } label: {
                    Text(.secureOfferNotNow)
                }
            } message: {
                Text(.secureOfferText)
            }
            .onChange(of: offer.refusal) { _, reason in
                guard let reason else { return }
                refused = String(localized: .secureOfferRefused(reason))
                offer.refusalShown()
            }
            .toastNotice($refused)
    }

    private var asking: Binding<Bool> {
        Binding(
            get: { offer.asking && offer.refusal == nil },
            // Each button answers for itself; this only follows the alert as it goes
            set: { _ in })
    }
}

/// What waits for a game's next connection: `ProfileSettings`, whose change of a setting Mudlet reads only as the
/// game connects is said in `nextConnectionNotice`
@MainActor
protocol AwaitsConnection: AnyObject {
    var settingAwaitsConnection: Bool { get }
    func settingAwaitsConnectionShown()
}

extension ProfileSettings: AwaitsConnection {}

/// Says that a setting changed in one of games while it is connected takes effect at its next connection, as
/// Android's `SettingsNotices`: once for the settings changed while it shows.
struct NextConnectionNotice: ViewModifier {
    let games: [any AwaitsConnection]

    @State private var message: String?

    private var waiting: Bool { games.contains { $0.settingAwaitsConnection } }

    func body(content: Content) -> some View {
        content
            .onChange(of: waiting, initial: true) { _, isWaiting in
                guard isWaiting else { return }
                message = String(localized: .settingsNextConnection)
                for game in games where game.settingAwaitsConnection { game.settingAwaitsConnectionShown() }
            }
            .toastNotice($message)
    }
}

extension View {
    /// The game's offer of its secure port while it makes one, answered through answer (IEngine.answerSecureOffer).
    func secureOffer(_ offer: SecureOffer, answer: @escaping (Bool) throws(EngineRefusal) -> Void) -> some View {
        modifier(SecureOfferAlert(offer: offer, answer: answer))
    }

    /// On a settings screen, that a change in one of games, connected, waits for its next connection.
    func nextConnectionNotice(_ games: [any AwaitsConnection]) -> some View {
        modifier(NextConnectionNotice(games: games))
    }
}
