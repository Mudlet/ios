import SwiftUI
import UIKit

/// Says the game `name` closed, over what VoiceOver's new focus reads, as the focus leaves the button that closed it
@MainActor
func announceGameClosed(_ name: String) {
    var announcement = AttributedString(String(localized: .gameClosed(name)))
    announcement.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(announcement).post()
}

extension View {
    @ViewBuilder
    func closeGameQuestion(_ closing: Binding<String?>, close: @escaping (String) -> Void) -> some View {
        if UserDefaults.standard.bool(forKey: "closeAlert") {
            alert(
                Text(.gameCloseTitle(closing.wrappedValue ?? "")),
                isPresented: Binding(
                    get: { closing.wrappedValue != nil }, set: { if !$0 { closing.wrappedValue = nil } }),
                presenting: closing.wrappedValue
            ) { name in
                Button(role: .cancel) {} label: { Text(.cancel) }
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
        } else {
            closeGameDialog(closing, close: close)
        }
    }

    /// The question before the connected game `closing` closes, which `close` closes and Cancel keeps open
    func closeGameDialog(_ closing: Binding<String?>, close: @escaping (String) -> Void) -> some View {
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

extension View {
    /// Delete on a hardware keyboard, with the focus in this row of a list that `closesFocusedGameOnDelete`, closes its
    /// game as its button does. Not as the key repeats: the focus goes on to the next row, whose game would close too
    func closesOnDelete(_ close: (() -> Void)?) -> some View {
        // For the focus on a button in the row, as the large game's Play
        onKeyPress(keys: [.delete, .deleteForward], phases: .down) { _ in
            guard let close else { return .ignored }
            close()
            return .handled
        }
        .background(RowCloseMarker(close: close))
    }

    /// Delete closes the game of the row with the focus. An iPad gives the focus to the list's cell, which is outside
    /// what SwiftUI knows of the row, so its keys reach the list's `onKeyPress` and not the row's
    func closesFocusedGameOnDelete() -> some View {
        onKeyPress(keys: [.delete, .deleteForward], phases: .down) { _ in
            guard let close = RowCloseMarker.inFocusedCell?.close else { return .ignored }
            close()
            return .handled
        }
    }
}

/// In a row, how to close its game, to be found from the cell the focus is on
private struct RowCloseMarker: UIViewRepresentable {
    let close: (() -> Void)?

    final class MarkerView: UIView {
        var close: (() -> Void)?
    }

    func makeUIView(context: Context) -> MarkerView {
        let view = MarkerView()
        view.isUserInteractionEnabled = false
        view.close = close
        return view
    }

    func updateUIView(_ view: MarkerView, context: Context) {
        view.close = close
    }

    static var inFocusedCell: MarkerView? {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            guard let cell = scene.focusSystem?.focusedItem as? UICollectionViewCell else { continue }
            if let marker = marker(in: cell) { return marker }
        }
        return nil
    }

    private static func marker(in view: UIView) -> MarkerView? {
        if let marker = view as? MarkerView { return marker }
        for subview in view.subviews {
            if let marker = marker(in: subview) { return marker }
        }
        return nil
    }
}
