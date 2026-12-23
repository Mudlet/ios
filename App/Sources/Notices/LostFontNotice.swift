import SwiftUI

/// Says once, in the toast message shows, that the font chosen for the game's text is gone (`ConsoleFonts.lost`), and
/// that the device's own is drawn instead. Another message may take its place before the player has read it, or be up
/// already: it is said after that one. Where the player leaves the screen first, it is said the next time.
private struct LostFontNotice: ViewModifier {
    @Binding var message: ToastMessage?

    @Environment(AppEngine.self) private var engine
    @State private var said: ToastMessage?

    func body(content: Content) -> some View {
        content
            .onChange(of: engine.fonts.lost, initial: true) { _, lost in
                if lost, message == nil { say() }
            }
            .onChange(of: message) { old, new in
                guard new == nil, engine.fonts.lost else { return }
                if old == said {
                    engine.fonts.lostTold()
                } else {
                    say()
                }
            }
    }

    private func say() {
        let notice = ToastMessage(String(localized: .fontLost))
        said = notice
        message = notice
    }
}

extension View {
    func lostFontNotice(in message: Binding<ToastMessage?>) -> some View {
        modifier(LostFontNotice(message: message))
    }
}
