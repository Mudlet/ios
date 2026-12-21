#if DEBUG
    import MudletCore
    import SwiftUI

    /// The notices that need a control of the game screen's to point at, over stand-ins for them, for the UI tests that
    /// check each apart from a game: `-noticesGallery callout`, `tour` or `connection`, the tour held
    /// with `-tourHeld YES`, the toast kept until Close with `-toastStays YES`
    struct NoticesGallery: View {
        let kind: String

        var body: some View {
            switch kind {
            case "tour":
                // Over the stack, not inside it, so that the tour dims and holds the navigation bar too
                NavigationStack { tour }
                    .gameTour(held: UserDefaults.standard.bool(forKey: "tourHeld"))
                    .environment(\.tourSpotlightForTests, true)
            case "connection":
                NavigationStack { ConnectionGallery() }
                    .environment(\.toastStaysForTests, UserDefaults.standard.bool(forKey: "toastStays"))
            default:
                NavigationStack { callout }
            }
        }

        private var callout: some View {
            VStack {
                Text(verbatim: "Achaea")
                    .font(.title2)
                    .featureCallout(.gameSwitching, wanted: true)
                Spacer()
            }
            .padding()
        }

        private var tour: some View {
            VStack(spacing: 0) {
                ScrollView {
                    Text(verbatim: "You stand in a forest clearing.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .tourTarget(.console)
                Text(verbatim: "look")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.quaternary)
                    .tourTarget(.inputLine)
            }
            .tourScreen(ready: true)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // An element of its own laid-out size, which the tour's ring goes around: the symbol's is its
                    // drawing's, a little less
                    Image(systemName: "curlybraces")
                        .accessibilityElement()
                        .accessibilityLabel(Text(verbatim: "Scripts"))
                        .tourTarget(.scripts)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityElement()
                        .accessibilityLabel(Text(verbatim: "More"))
                        .tourTarget(.settings)
                }
            }
        }
    }

    /// A setting that waits for the next connection, changed by a button
    private struct ConnectionGallery: View {
        @State private var game = WaitingGame()

        var body: some View {
            Button {
                game.settingAwaitsConnection = true
            } label: {
                Text(verbatim: "Change a setting")
            }
            .nextConnectionNotice([game])
        }
    }

    @MainActor @Observable
    private final class WaitingGame: AwaitsConnection {
        var settingAwaitsConnection = false

        func settingAwaitsConnectionShown() { settingAwaitsConnection = false }
    }
#endif
