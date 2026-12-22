import Foundation
import Observation

/// The map a game offers, downloaded by itself once in a profile's life (MapAutoDownload decides): each
/// IFrontend.mapDownload is given to it, and as the profile's first offer comes it asks the map's areas that have rooms,
/// and where there are none downloads the offered map through download, the bar's MapDownloadState, so the player's
/// button waits on it as on their own. The profile is then decided in store, downloaded or kept. notice is what the
/// game screen shows of the download it began: "No map yet: downloading the map the game offers from <host>…" while it
/// runs, then how it ended, a refusal of downloadMap as its failure. The profile's session holds one, on the main thread.
@MainActor
@Observable
public final class MapAutoDownloader {
    /// The download begun by itself: from host, running until ending says how it ended
    public struct Notice: Sendable, Hashable {
        public let host: String
        public fileprivate(set) var ending: MapDownloadState.Ending?

        public init(host: String, ending: MapDownloadState.Ending? = nil) {
            self.host = host
            self.ending = ending
        }

        public var running: Bool { ending == nil }

        /// A load is shown a moment and goes by itself, as the map shows it; how else it ended stays till dismissed
        public var goesByItself: Bool {
            if case .loaded = ending { true } else { false }
        }
    }

    @ObservationIgnored private let profile: String
    @ObservationIgnored private let engine: any IEngine
    @ObservationIgnored private let download: MapDownloadState
    @ObservationIgnored private let store: MapAutoDownloadStore
    @ObservationIgnored private let later: (@escaping @MainActor () -> Void) -> Void
    @ObservationIgnored private let auto: MapAutoDownload
    // Told apart from the last engine instance's, whose areas asked for go unanswered
    @ObservationIgnored private var instance = 0

    /// The download begun by itself, until dismissed, the player downloads again, or the engine is a new one
    public private(set) var notice: Notice?

    /// later runs a block on the main thread after the engine has returned to it: mapDownload comes from inside the
    /// engine's call to IFrontend, which the engine is not called back from
    public init(
        profile: String, engine: any IEngine, download: MapDownloadState, store: MapAutoDownloadStore = .init(),
        later: @escaping (@escaping @MainActor () -> Void) -> Void = { block in Task { @MainActor in block() } }
    ) {
        self.profile = profile
        self.engine = engine
        self.download = download
        self.store = store
        self.later = later
        auto = MapAutoDownload(decided: store.decided(profile: profile))
    }

    /// Whether the profile's first offer has been decided, downloaded or not
    public var decided: Bool { auto.decided }

    /// A new IFrontend.mapDownload, given to download too
    public func onMapDownload(_ next: MapDownload) {
        if let shown = notice {
            if shown.running, let ending = MapDownloadState.ending(next) {
                notice?.ending = ending
            } else if !shown.running, next.state == .downloading {
                notice = nil
            }
        }
        guard auto.offered(next) else { return }
        let asked = instance
        later { [weak self, engine] in
            engine.whenFree("offered map") {
                guard let self, self.instance == asked else { return }
                self.answer()
            }
        }
    }

    /// The profile's engine is a new one: what was asked of the last goes unanswered, and its download is gone
    public func attached() {
        instance += 1
        auto.attached()
        notice = nil
    }

    /// The player dismissed notice, and how the download ended with it, which the map's bar then shows no more, as
    /// Android's; a download still running runs on, which the map's bar still shows
    public func dismiss() {
        notice = nil
        if let ended = download.ended { download.dismiss(ended) }
    }

    private func answer() {
        let areas: [MapAreaInfo]
        do throws(EngineRefusal) {
            areas = try engine.mapAreas()
        } catch {
            _ = auto.refused()
            return
        }
        let answer = auto.areas(anyRooms: !areas.isEmpty, downloadAsked: download.asked)
        guard answer == .download || answer == .keepMap else { return }
        store.setDecided(profile: profile)
        guard answer == .download else { return }
        notice = Notice(host: download.download.host)
        do throws(EngineRefusal) {
            try download.start()
        } catch {
            notice?.ending = .failed(reason: error.reason)
        }
    }
}

/// Which profiles have decided the map their game offers (MapAutoDownloader): UserDefaults' "mapAutoDownload:" before
/// the profile's name in lower case, holding true, as Android's preference of the same name
public struct MapAutoDownloadStore: @unchecked Sendable {
    // UserDefaults is thread-safe, though not marked Sendable on every platform
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public static func key(profile: String) -> String { "mapAutoDownload:" + profile.lowercased() }

    public func decided(profile: String) -> Bool { defaults.bool(forKey: Self.key(profile: profile)) }

    public func setDecided(profile: String) { defaults.set(true, forKey: Self.key(profile: profile)) }

    /// The profile is gone, and what was kept for it goes with it
    public func forget(profile: String) { defaults.removeObject(forKey: Self.key(profile: profile)) }
}
