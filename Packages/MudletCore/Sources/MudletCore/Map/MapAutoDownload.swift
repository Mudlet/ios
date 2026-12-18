import Foundation

/// Whether the app downloads the map a game offers (IFrontend.mapDownload) by itself, with no tap: once in a profile's
/// life, and only into a map with no rooms, so a map the player loaded, made or edited is never replaced. The first
/// offer heard for the profile decides it: the map's areas that have rooms (IEngine.mapAreas) are asked as the offer
/// comes, not as the profile was made, as a map may have been loaded since, and the map downloads only where there are
/// none. Either way it is decided, which the app keeps, and nothing is asked or downloaded by itself again, a download
/// that failed included. The player's own download button stays.
/// The profile's session holds one, on the main thread.
@MainActor
public final class MapAutoDownload {
    /// What the map's areas, asked for as offered() said, mean
    public enum Answer: Sendable, Hashable {
        /// Nothing was asked
        case notAsked
        /// The offer went, or a download began or was asked for, while it was asked: nothing is decided until the next
        case wait
        /// The map has rooms: it stays, and the profile is decided
        case keepMap
        /// The map has no rooms: the offered map is to be downloaded now, and the profile is decided
        case download
    }

    /// Whether the profile's first offer has been decided, downloaded or not: from then on nothing is done by itself
    public private(set) var decided: Bool

    // Whether the areas are being asked for, the engine having been called back from the offer
    private var asking = false
    private var offer: MapDownload?

    public init(decided: Bool) {
        self.decided = decided
    }

    /// A new IFrontend.mapDownload: true when the map's areas are to be asked for, once the engine has returned from
    /// telling it, then given to areas()
    public func offered(_ download: MapDownload) -> Bool {
        offer = download
        guard !decided, !asking, Self.downloadable(download) else { return false }
        asking = true
        return true
    }

    /// The map's areas that have rooms, or not (anyRooms), as asked for; downloadAsked when the player's own download
    /// was asked for and Mudlet has not said it began, as Mudlet refuses a second one meanwhile
    public func areas(anyRooms: Bool, downloadAsked: Bool = false) -> Answer {
        guard asking else { return .notAsked }
        asking = false
        guard !decided, !downloadAsked, let offer, Self.downloadable(offer) else { return .wait }
        decided = true
        return anyRooms ? .keepMap : .download
    }

    /// The engine refused the areas asked for: the next offer asks again. False when none were asked.
    public func refused() -> Bool {
        guard asking else { return false }
        asking = false
        return true
    }

    /// The profile's engine is a new one: what was asked of the last goes unanswered, and the new one says its offer
    public func attached() {
        asking = false
        offer = nil
    }

    // An offer from a host, with no download asked for since the profile loaded. The engine offers only http and https
    // URLs with a host (Mudlet/Mudlet#13022); the host check is a second guard
    private static func downloadable(_ download: MapDownload) -> Bool {
        download.offered && download.state == .none && !download.host.isEmpty
    }
}
