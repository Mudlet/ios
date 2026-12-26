import MudletCore
import SwiftUI

/// What a toast says; each is new, so one that says the same again is read again and stays its whole time
struct ToastMessage: Equatable {
    let text: String
    private let id = UUID()

    init(_ text: String) { self.text = text }
}

/// A message that shows for a while at an edge of the screen and goes, as Android's snackbar: with a Close button,
/// and read by VoiceOver as it comes. message is set to show one, and set back to nil as it goes.
struct ToastNotice: ViewModifier {
    @Binding var message: ToastMessage?
    let edge: Alignment

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.toastStaysForTests) private var staysForTests

    func body(content: Content) -> some View {
        content
            // The toast spans the screen the modifier is on, however narrow what is in it
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: edge) {
                if let message {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) {
                            text(message)
                            close
                        }
                        // Scrolled where the screen has no room for all its lines, Close always in view
                        ViewThatFits(in: .vertical) {
                            VStack(alignment: .leading) {
                                text(message)
                                close
                            }
                            VStack(alignment: .leading) {
                                ScrollView { text(message) }
                                close
                            }
                        }
                    }
                    .padding()
                    // The shadow is the toast's, not its text's
                    .background {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(.secondarySystemBackground))
                            .shadow(radius: 4)
                    }
                    .frame(maxWidth: 560)
                    .padding()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("toast")
                    .task(id: message) {
                        AccessibilityNotification.Announcement(message.text).post()
                    }
                    // Android's snackbar goes after 4 seconds, longer where its accessibility settings ask for more
                    // time; iOS has no such setting, so the toast stays twice as long, and until Close for VoiceOver,
                    // which would lose its place in the toast as it went. VoiceOver turned off starts it afresh.
                    .task(id: voiceOver || staysForTests ? nil : message) {
                        guard !voiceOver && !staysForTests else { return }
                        try? await Task.sleep(for: .seconds(8))
                        if !Task.isCancelled { self.message = nil }
                    }
                }
            }
    }

    private func text(_ message: ToastMessage) -> some View {
        Text(verbatim: message.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var close: some View {
        Button {
            message = nil
        } label: {
            Text(.noticeClose)
                .frame(minWidth: 44, minHeight: 44)
        }
    }
}

extension EnvironmentValues {
    /// The toast stays until Close, as for VoiceOver, which a UI test cannot turn on; the script library's and
    /// the hidden map's notices too
    @Entry var toastStaysForTests = false
}

extension View {
    func toastNotice(_ message: Binding<ToastMessage?>, at edge: Alignment = .bottom) -> some View {
        modifier(ToastNotice(message: message, edge: edge))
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

/// Says that a setting changed in one of `games` while it is connected takes effect at its next connection, as
/// Android's `SettingsNotices`: once for the settings changed while it shows.
struct NextConnectionNotice: ViewModifier {
    let games: [any AwaitsConnection]

    @State private var message: ToastMessage?

    private var waiting: Bool { games.contains { $0.settingAwaitsConnection } }

    func body(content: Content) -> some View {
        content
            .onChange(of: waiting, initial: true) { _, isWaiting in
                guard isWaiting else { return }
                if message == nil { message = ToastMessage(String(localized: .settingsNextConnection)) }
                for game in games where game.settingAwaitsConnection { game.settingAwaitsConnectionShown() }
            }
            .toastNotice($message)
    }
}

extension View {
    /// On a settings screen, that a change in one of `games`, connected, waits for its next connection.
    func nextConnectionNotice(_ games: [any AwaitsConnection]) -> some View {
        modifier(NextConnectionNotice(games: games))
    }
}
