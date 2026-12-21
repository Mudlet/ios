import MudletCore
import SwiftUI

/// The row last in each design's library that names the design the script editor has, Settings' "Script editor
/// design", marked experimental (Android's EditorDesignRow). Its menu lists the designs as Settings does, and a pick
/// changes the setting, which the library follows at once. At the top, it would push the items down, off a small
/// phone's screen.
struct EditorDesignRow: View {
    @Environment(AppEngine.self) private var engine

    var body: some View {
        let chosen = engine.settings[AppSetting.scriptEditorDesign].inUse
        Menu {
            Section {
                ForEach(ScriptEditorDesign.offered, id: \.self) { design in
                    Toggle(
                        isOn: Binding(
                            get: { design == chosen },
                            set: { if $0 { engine.settings.set(AppSetting.scriptEditorDesign, design) } })
                    ) {
                        Text(design.name)
                        Text(design.hint)
                    }
                }
            } header: {
                Text(.settingsScriptEditorDesign)
            }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(.settingsScriptEditorDesign)
                    Text(chosen.name)
                        .font(.subheadline)
                    Label {
                        Text(.settingsExperimental)
                    } icon: {
                        Image(systemName: "flask")
                    }
                    .font(.caption)
                }
            } icon: {
                Image(systemName: "wand.and.stars")
            }
        }
        // In the primary colour: a menu's label takes the tint, and the tint's lighter shades, as the secondary
        // colour's, fall short of the contrast the accessibility audit asks
        .tint(.primary)
        // One element, as the library's other rows: alone, the design's name is a text the audit takes for cut at
        // the larger sizes
        .accessibilityElement(children: .combine)
    }
}

extension ScriptEditorDesign {
    /// The design's name, as Settings lists it
    var name: LocalizedStringResource {
        switch self {
        case .current: .settingsScriptEditorCurrent
        case .workbench: .settingsScriptEditorWorkbench
        // Not offered yet, so never shown: the library opens as the current design (inUse)
        case .onePage, .recipes: .settingsScriptEditorCurrent
        }
    }

    /// What the design is like, under its name
    var hint: LocalizedStringResource {
        switch self {
        case .current: .settingsScriptEditorCurrentHint
        case .workbench: .settingsScriptEditorWorkbenchHint
        // As name
        case .onePage, .recipes: .settingsScriptEditorCurrentHint
        }
    }
}
