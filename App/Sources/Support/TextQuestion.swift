import SwiftUI

/// Asks for a short text, in a sheet on a phone as low as its field, with what accepts and cancels it in its bar. Not an alert with
/// a field in it: on a small phone on its side at the largest text the keyboard leaves that no room for its buttons.
struct TextQuestion<Field: View>: View {
    let title: LocalizedStringResource
    let accept: LocalizedStringResource
    let cancel: LocalizedStringResource
    /// What is typed so far, in the field
    let text: String
    var mayAccept = true
    /// Called before the sheet closes
    let accepted: () -> Void
    @ViewBuilder let field: Field

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @FocusState private var typing: Bool
    @AccessibilityFocusState private var titleFocused: Bool
    /// A second tap or Return can come before the sheet has gone
    @State private var answered = false
    /// The size of the field's text
    @ScaledMetric(relativeTo: .body) private var textSize = 17.0

    var body: some View {
        NavigationStack {
            Form {
                field
                    .focused($typing)
                    .accessibilityIdentifier(AccessibilityIDs.textQuestion)
                    .submitLabel(.done)
                    .onSubmit {
                        if mayAccept {
                            acceptIt()
                        } else {
                            // Return ends the typing once this is done
                            Task { typing = true }
                        }
                    }
            }
            // The keyboard leaves a phone on its side little more than the field's height
            .contentMargins(.top, 8, for: .scrollContent)
            .barTitle(Text(title), focused: $titleFocused)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(cancel)
                    }
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        acceptIt()
                    } label: {
                        Text(accept)
                    }
                    // The field has no focus while VoiceOver reads the title
                    .keyboardShortcut(.defaultAction)
                    .disabled(!mayAccept)
                }
            }
        }
        // The bar, the field's row and the space round it
        .presentationDetents([.height(130 + textSize * 1.3)])
        // As an alert: what was typed goes only by Cancel
        .interactiveDismissDisabled()
        // Without a form's notice that the game waits, which would cover the field
        .staysForAGame(open: true, typed: !text.isEmpty)
        .onAppear {
            // VoiceOver goes where the keyboard does, past what is asked
            if voiceOver { titleFocused = true } else { typing = true }
        }
    }

    private func acceptIt() {
        guard !answered else { return }
        answered = true
        accepted()
        dismiss()
    }
}
