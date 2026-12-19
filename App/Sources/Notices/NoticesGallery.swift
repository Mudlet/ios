#if DEBUG
    import SwiftUI

    /// The notices that need a control of the game screen's to point at, over stand-ins for them, for the UI tests
    /// (`-noticesGallery YES`) while the game screen is in another branch
    struct NoticesGallery: View {
        var body: some View {
            NavigationStack {
                VStack {
                    Text(verbatim: "Achaea")
                        .font(.title2)
                        .featureCallout(.gameSwitching, wanted: true)
                    Spacer()
                }
                .padding()
            }
        }
    }
#endif
