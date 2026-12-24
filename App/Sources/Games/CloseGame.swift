import SwiftUI

/// Says the game `name` closed, over what VoiceOver's new focus reads, as the focus leaves the button that closed it
@MainActor
func announceGameClosed(_ name: String) {
    var announcement = AttributedString(String(localized: .gameClosed(name)))
    announcement.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(announcement).post()
}

extension View {
    /// The question before the connected game `closing` closes, which `close` closes and Cancel keeps open
    func closeGameQuestion(_ closing: Binding<String?>, close: @escaping (String) -> Void) -> some View {
        confirmationDialog(
            Text(.gameCloseTitle(closing.wrappedValue ?? "")),
            isPresented: Binding(get: { closing.wrappedValue != nil }, set: { if !$0 { closing.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: closing.wrappedValue
        ) { name in
            Button(role: .destructive) {
                closing.wrappedValue = nil
                close(name)
            } label: {
                Text(.gameCloseConfirm)
            }
            .keyboardShortcut(.defaultAction)
        } message: { _ in
            Text(.gameCloseText)
        }
    }
}
