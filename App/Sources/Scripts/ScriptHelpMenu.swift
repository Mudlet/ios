import MudletCore
import SwiftUI

/// The library's Help: the manual's introduction to each kind, as desktop's script editor links to it, the Lua
/// functions and the manual, each opened in the browser
struct ScriptHelpMenu: View {
    var body: some View {
        Menu {
            ForEach(ScriptItemKind.allCases, id: \.self) { kind in
                Link(destination: Self.introduction(kind)) {
                    Text(.scriptsHelpIntroduction(String(localized: kind.plural)))
                }
            }
            Link(destination: Self.wiki("Manual:Lua_Functions")) {
                Text(.scriptsHelpLuaFunctions)
            }
            Link(destination: Self.wiki("Manual:Contents")) {
                Text(.scriptsHelpManual)
            }
        } label: {
            Label {
                Text(.scriptsHelp)
            } icon: {
                Image(systemName: "questionmark.circle")
            }
        }
    }

    static func introduction(_ kind: ScriptItemKind) -> URL {
        let anchor =
            switch kind {
            case .trigger: "Triggers"
            case .alias: "Aliases"
            case .script: "Scripts"
            case .timer: "Timers"
            case .key: "Keybindings"
            case .button: "Buttons"
            }
        return wiki("Manual:Introduction", anchor: anchor)
    }

    static func wiki(_ page: String, anchor: String? = nil) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "wiki.mudlet.org"
        components.path = "/w/" + page
        components.fragment = anchor
        return components.url ?? URL(fileURLWithPath: "/")
    }
}
