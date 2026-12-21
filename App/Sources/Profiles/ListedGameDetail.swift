import SwiftUI

/// What a listed game is: its logo, address, description and links, as its info in Mudlet's connection dialog, with a
/// Connect that adds and connects it, as the list's row does.
struct ListedGameDetail: View {
    let game: ListedGame
    var connect: () -> Void

    @Environment(\.dismiss) private var dismiss

    /// The address as VoiceOver reads it: "host:port" is no word
    private var spokenAddress: Text {
        game.tls
            ? Text(.addressSpokenSecure(game.host, String(game.port)))
            : Text(.addressSpoken(game.host, String(game.port)))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    GameLogo(game: game, height: 48)
                        .listRowBackground(Color.clear)
                        .frame(maxWidth: .infinity)
                }
                Section {
                    Group {
                        if game.tls {
                            Text(.listedGameAddressSecure(game.host, String(game.port)))
                        } else {
                            Text(verbatim: "\(game.host):\(game.port)")
                        }
                    }
                    .accessibilityLabel(spokenAddress)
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
            .navigationTitle(Text(verbatim: game.name))
            .navigationBarTitleDisplayMode(.inline)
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

extension Text {
    /// A list section's heading in the body's colour and a text style that follows Dynamic Type all the way: the
    /// system's grey heading falls short of the contrast the accessibility audit asks, and its size stops growing
    func sectionHeading() -> some View {
        font(.headline)
            .foregroundColor(.primary)
            .textCase(nil)
            .accessibilityIdentifier(AccessibilityIDs.sectionHeading)
    }
}

extension View {
    /// What a list section says under it, in the body's colour: the system's grey falls short of the contrast the
    /// accessibility audit asks. The colour, not the hierarchical .primary, which a footer resolves to its own grey
    func sectionFooter() -> some View {
        foregroundStyle(Color.primary)
    }
}

/// What the UI tests find elements by where no label tells them apart
enum AccessibilityIDs {
    static let sectionHeading = "sectionHeading"
    static let consoleLine = "consoleLine"
    /// A row of a script's console, in the colours the game's scripts chose
    static let windowLine = "windowLine"
    /// A script's label, its text in the script's pixels at the label's scale, as the script laid it out for them
    static let scriptLabel = "scriptLabel"
    /// The game menu's Map item, which the title bar's map button shares its label with
    static let gameMenuMap = "gameMenuMap"
    /// The game menu's Settings item, which the profile list's settings button, beside it in a split view, shares its
    /// label with
    static let gameMenuSettings = "gameMenuSettings"
    /// The game menu's Help and about item, which the profile list's button, beside it in a split view, shares its
    /// label with
    static let gameMenuAbout = "gameMenuAbout"
    /// The game switcher's list, so a test tells its rows from the profile list's Open games, which read the same
    static let gameSwitcher = "gameSwitcher"
}
