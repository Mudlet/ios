import SwiftUI
import UIKit

/// Says once, in the toast message shows, that the font chosen for the game's text is gone (`ConsoleFonts.lost`), and
/// that the device's own is drawn instead. Another message may take its place before the player has read it, or be up
/// already: it is said after that one. Where something covers the screen, or the player leaves it first, it is said
/// once they are back.
private struct LostFontNotice: ViewModifier {
    @Binding var message: ToastMessage?

    @Environment(AppEngine.self) private var engine
    @State private var said: ToastMessage?
    /// Counts the times it is to be said
    @State private var due = 0
    @State private var cover = CoverProbe()
    /// Whether the player left the app while it was said
    @State private var left = false

    func body(content: Content) -> some View {
        content
            .coverProbe(cover)
            .onChange(of: engine.fonts.lost, initial: true) { _, lost in
                if lost { due += 1 }
            }
            .onChange(of: message) { old, new in
                guard new == nil, engine.fonts.lost else { return }
                // The toast goes by itself under a sheet and in the background too, where nobody read it
                if old == said, !cover.covered, !left {
                    engine.fonts.lostTold()
                } else {
                    due += 1
                }
                left = false
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScene.didEnterBackgroundNotification)) { _ in
                if message != nil, message == said { left = true }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScene.willEnterForegroundNotification)) { _ in
                // Still up as the player returns, it starts afresh: what is left of its time may be none
                if left, message == said { message = nil }
            }
            .task(id: due) {
                guard due > 0 else { return }
                // UIKit tells no one that what covered the screen went
                while cover.covered || UIApplication.shared.applicationState == .background {
                    guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
                }
                guard engine.fonts.lost, message == nil else { return }
                let notice = ToastMessage(String(localized: .fontLost))
                said = notice
                message = notice
            }
    }
}

extension View {
    func lostFontNotice(in message: Binding<ToastMessage?>) -> some View {
        modifier(LostFontNotice(message: message))
    }
}
