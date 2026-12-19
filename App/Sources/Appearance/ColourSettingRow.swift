import MudletCore
import SwiftUI

/// A colour setting's row: its label beside its "#rrggbb" and a swatch, which opens the colour dialog. What the dialog
/// gives on OK is kept, once, as a game's is sent to the engine.
struct ColourSettingRow: View {
    let row: SettingsRow
    let setting: Setting<Int>
    let owner: any SettingsOwner
    let refused: @MainActor (EngineRefusal) -> Void

    @State private var picking = false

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
                        .foregroundStyle(.secondary)
                    ColourSwatch(rgb: rgb)
                }
            }
            .foregroundStyle(.primary)
        }
        .settingsHint(row)
        .sheet(isPresented: $picking) {
            let preview = ColourPreview.of(setting)
            ColourDialog(
                title: SettingsText.label(row.id).map { Text($0) } ?? Text(verbatim: row.id), initial: rgb,
                mudlets: setting.mudletDefault, preview: preview, otherRgb: owner.value(preview.other)
            ) { picked in
                if picked != owner.value(setting) {
                    SettingsBinding.change(setting, to: picked, of: owner, refused: refused)
                }
            }
        }
    }
}
