import SwiftUI

/// What a listed game is: its logo, address, description and links, as its info in Mudlet's connection dialog.
struct ListedGameDetail: View {
    let game: ListedGame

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
                    if game.tls {
                        Text(.listedGameAddressSecure(game.host, game.port))
                    } else {
                        Text(verbatim: "\(game.host):\(game.port)")
                    }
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
    }
}
