import MudletCore
import SwiftUI

/// A colour setting's row: its label beside its "#rrggbb" and a swatch, which opens the colour dialog. What the dialog
/// gives on OK is kept as it closes, once, and for a game's setting sent to the engine then.
struct ColourSettingRow: View {
    let row: SettingsRow
    let setting: Setting<Int>
    let owner: any SettingsOwner
    let refused: @MainActor (EngineRefusal) -> Void

    @State private var picking = false
    // Kept as the sheet closes, not while it does, so a refusal's alert is not lost with it
    @State private var picked: Int?

    var body: some View {
        let rgb = owner.value(setting)
        Button {
            picking = true
        } label: {
            SettingsRowLayout {
                SettingsRowLabel(row: row)
                HStack(spacing: 8) {
                    Text(verbatim: colourName(rgb))
                        .font(.body.monospaced())
                        .foregroundStyle(Color.primary)
                    ColourSwatch(rgb: rgb)
                }
            }
            .foregroundStyle(.primary)
        }
        .settingsHint(row)
        // From the dialog's OK until it is kept: the dialog gone, this screen would go for the game that waits
        .staysForAGame(open: picked != nil, typed: true)
        .sheet(isPresented: $picking, onDismiss: keep) {
            let preview = ColourPreview.of(setting)
            ColourDialog(
                title: SettingsText.label(row.id).map { Text($0) } ?? Text(verbatim: row.id), initial: rgb,
                mudlets: setting.mudletDefault, preview: preview, otherRgb: owner.value(preview.other)
            ) { picked = $0 }
        }
    }

    private func keep() {
        guard let rgb = picked else { return }
        picked = nil
        if rgb != owner.value(setting) {
            SettingsBinding.change(setting, to: rgb, of: owner, refused: refused)
        }
    }
}
