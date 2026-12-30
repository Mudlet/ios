import Foundation

/// A game Mudlet's connection dialog offers, from Mudlet's src/TGameDetails.h by way of Mudlet/android's games.json.
/// Its description and link labels are the game's own English, untranslated, as on the desktop.
struct ListedGame: Decodable, Identifiable, Hashable, Sendable {
    struct Link: Decodable, Hashable, Sendable {
        let label: String
        let url: URL
    }

    let name: String
    let host: String
    let port: Int
    let tls: Bool
    let links: [Link]
    let description: String
    /// The logo's file name in `ListedGames.iconFolder`.
    let icon: String
    let alternateHosts: [String]

    var id: String { name }

    /// The description's paragraphs, each a row of its own in the game's details
    var paragraphs: [String] {
        description.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// The description's first paragraph, for the list.
    var summary: String { paragraphs.first ?? "" }

    private enum CodingKeys: String, CodingKey {
        case name, host, port, tls, links, description, icon, alternateHosts
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        // The walk: a stray tap on a listed game connects to nothing real
        host = UserDefaults.standard.integer(forKey: "walkPort") > 0 ? "127.0.0.1" : try values.decode(String.self, forKey: .host)
        port = try values.decode(Int.self, forKey: .port)
        tls = try values.decode(Bool.self, forKey: .tls)
        links = try values.decode([Link].self, forKey: .links)
        description = try values.decode(String.self, forKey: .description)
        icon = try values.decode(String.self, forKey: .icon)
        alternateHosts = UserDefaults.standard.integer(forKey: "walkPort") > 0 ? [] : try values.decodeIfPresent([String].self, forKey: .alternateHosts) ?? []
    }
}

/// What a listed game is matched against: one of the player's profiles.
struct ProfileAddress: Hashable, Sendable {
    let name: String
    let host: String
    let port: Int
}

/// The games in App/Resources/Games, copied from Mudlet/android's by App/Scripts/copy-android-games.sh.
enum ListedGames {
    static let folder = "Games"
    static let iconFolder = "Games/icons"

    static func load(from bundle: Bundle = .main) -> [ListedGame] {
        guard let url = bundle.url(forResource: "games", withExtension: "json", subdirectory: folder),
            let data = try? Data(contentsOf: url),
            let games = try? parse(data)
        else { return [] }
        // As the player's language sorts them
        return games.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func parse(_ data: Data) throws -> [ListedGame] {
        struct File: Decodable { let games: [ListedGame] }
        return try JSONDecoder().decode(File.self, from: data).games
    }

    static func iconURL(of game: ListedGame, in bundle: Bundle = .main) -> URL? {
        bundle.resourceURL?.appendingPathComponent(iconFolder).appendingPathComponent(game.icon)
    }

    /// The player's profile that is `game`: the one of its name, as the desktop takes a profile named after a game for
    /// that game, else one at its address (any of its hosts, and its port), so that it is never added twice.
    static func profile(for game: ListedGame, in profiles: [ProfileAddress]) -> ProfileAddress? {
        if let named = profiles.first(where: { $0.name.caseInsensitiveCompare(game.name) == .orderedSame }) {
            return named
        }
        let hosts = [game.host] + game.alternateHosts
        return profiles.first { profile in
            let host = profile.host.trimmingCharacters(in: .whitespaces)
            return profile.port == game.port && hosts.contains { $0.caseInsensitiveCompare(host) == .orderedSame }
        }
    }

    /// The game `profile` is: the one of its name, else one at its address, as `profile(for:in:)` matches them
    static func game(of profile: ProfileAddress, in games: [ListedGame]) -> ListedGame? {
        games.first { $0.name.caseInsensitiveCompare(profile.name) == .orderedSame }
            ?? games.first { self.profile(for: $0, in: [profile]) != nil }
    }

    /// The `games` with `query` in their name, then those with it only in what they say of themselves, as Android's
    /// search has them; all of them for a blank one
    static func search(_ games: [ListedGame], for query: String) -> [ListedGame] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return games }
        let named = games.filter { $0.name.localizedStandardContains(text) }
        return named
            + games.filter {
                !$0.name.localizedStandardContains(text) && $0.description.localizedStandardContains(text)
            }
    }

    /// The games the player has no profile for yet, which the start screen offers behind "Find a game".
    static func offered(_ games: [ListedGame], profiles: [ProfileAddress]) -> [ListedGame] {
        games.filter { profile(for: $0, in: profiles) == nil }
    }

    /// The listed game the list offers again now that the profile `name` is deleted: only a game of that name, as
    /// Android says so only of a profile named after its game
    static func stays(deleted name: String, games: [ListedGame], profiles: [ProfileAddress]) -> ListedGame? {
        offered(games, profiles: profiles).first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The names in `hidden` whose game the player now has a profile for, which `HiddenGames` forgets: hiding is only
    /// about the offer, so a game whose profile is deleted later is offered again in view.
    static func hiddenWithProfile(
        _ games: [ListedGame], profiles: [ProfileAddress], hidden: Set<String>
    ) -> Set<String> {
        Set(games.filter { hidden.contains($0.name) && profile(for: $0, in: profiles) != nil }.map(\.name))
    }
}
