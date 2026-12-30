import SwiftUI

/// What a listed game is: its logo, address, description and links, as its info in Mudlet's connection dialog, with a
/// Connect that adds and connects it, as the list's row does.
struct ListedGameDetail: View {
    let game: ListedGame
    var connect: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    GameLogo(game: game, height: 48)
                        .listRowBackground(Color.clear)
                        .frame(maxWidth: .infinity)
                }
                Section {
                    AddressText(host: game.host, port: game.port, tls: game.tls, saysSecure: true)
                } header: {
                    Text(.listedGameAddress)
                        .sectionHeading()
                }
                Section {
                    ForEach(Array(game.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                        Text(verbatim: paragraph)
                    }
                }
                if !game.links.isEmpty {
                    Section {
                        ForEach(game.links, id: \.self) { link in
                            Link(destination: link.url) {
                                Text(verbatim: link.label)
                            }
                        }
                    } header: {
                        Text(.listedGameLinks)
                            .sectionHeading()
                    }
                }
            }
            .barTitle(Text(verbatim: game.name))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.close)
                    }
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                        connect()
                    } label: {
                        Text(.listedGameConnect)
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
    }
}

extension View {
    /// A list section's heading in the body's colour and a text style that follows Dynamic Type all the way: the
    /// system's grey heading falls short of the contrast the accessibility audit asks, and its size stops growing
    func sectionHeading() -> some View {
        font(.headline)
            // Not foregroundColor, which leaves a stack of texts, as a settings row's label, in the heading's own grey
            .foregroundStyle(Color.primary)
            .textCase(nil)
            .accessibilityIdentifier(AccessibilityIDs.sectionHeading)
    }

    /// A list section's footer in the body's colour: the system's grey, about 3.3 to 1 on the list's background, falls
    /// short of the contrast the accessibility audit asks. The colour, not the hierarchical .primary, which a footer
    /// resolves to its own grey
    func sectionFooter() -> some View {
        foregroundStyle(Color.primary)
    }
}

/// What the UI tests find elements by where no label tells them apart
enum AccessibilityIDs {
    static let sectionHeading = "sectionHeading"
    /// The settings' list of pages, an iPad's sidebar
    static let settingsPages = "settingsPages"
    static let consoleLine = "consoleLine"
    /// A row of a script's console, in the colours the game's scripts chose
    static let windowLine = "windowLine"
    /// A script's label, its text in the script's pixels at the label's scale, as the script laid it out for them
    static let scriptLabel = "scriptLabel"
    /// The field of a sheet that asks for a short text, whose label a page under it may have too
    static let textQuestion = "textQuestion"
    /// The game's last lines at the script library's foot, each cut to one line
    static let gameStrip = "gameStrip"
    /// The game menu's Map item, which the title bar's map button shares its label with
    static let gameMenuMap = "gameMenuMap"
    /// The game menu's Settings item, which the start screen's settings button, beside it in a split view, shares its
    /// label with
    static let gameMenuSettings = "gameMenuSettings"
    /// The game menu's Help and about item, which the start screen's button, beside it in a split view, shares its
    /// label with
    static let gameMenuAbout = "gameMenuAbout"
    /// The title bar's Scripts and game menu buttons, which the tour finds them by (`TourTargets.frame(of:)`)
    static let titleBarScripts = "titleBarScripts"
    static let titleBarMenu = "titleBarMenu"
    /// The game switcher's list, so a test tells its rows from the start screen's Open games, which read the same
    static let gameSwitcher = "gameSwitcher"
    /// A button of the script library's that no one sees, there for its keyboard shortcut alone, and its words, which an
    /// iPad's accessibility audit takes for text
    static let unseenKey = "unseenKey"
}
