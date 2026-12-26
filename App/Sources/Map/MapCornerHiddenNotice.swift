import MudletCore
import SwiftUI

/// Over the game's text after the player hid the map in the corner from its button: where to turn it on again, with
/// Undo, as Android's snackbar. It goes by itself after 10 s, Android's long snackbar, but not while VoiceOver runs,
/// which reads it out as it comes and leaves it for the player to find Undo and dismiss it.
struct MapCornerHiddenNotice: View {
    @Binding var shown: Bool
    let undo: () -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.toastStaysForTests) private var staysForTests

    var body: some View {
        ZStack {
            if shown { bar }
        }
        .onChange(of: shown) { _, shown in
            guard shown else { return }
            AccessibilityNotification.Announcement(String(localized: Self.text)).post()
        }
    }

    static var text: LocalizedStringResource { .mapCornerHidden(String(localized: .settingsMapInCorner)) }

    private var bar: some View {
        // Side by side the buttons would leave the largest text sizes a word a line
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            Text(Self.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button {
                    shown = false
                    undo()
                } label: {
                    Text(.mapCornerUndo)
                        .frame(minWidth: 44, minHeight: 44)
                }
                Button {
                    shown = false
                } label: {
                    Label {
                        Text(.mapCornerDismiss)
                    } icon: {
                        Image(systemName: "xmark")
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .padding(.horizontal)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(8)
        .accessibilityElement(children: .contain)
        .task(id: voiceOver) {
            guard !voiceOver && !staysForTests else { return }
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { shown = false }
        }
    }
}
