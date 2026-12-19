import Foundation
import Observation

/// The map the game offers (IFrontend.mapDownload) and the player's download of it, as the map's download bar shows
/// it: the offer, how far the download has got, and how it ended, kept until dismissed or the next download. An end
/// that comes after the download was seen running is to be read out once, as it comes (Ended.readOut); the first one
/// heard, as from an engine that ended a download before this was made, is shown without being read out, unless the map
/// loaded, which the map itself shows. The profile's session holds one, on the main thread.
@MainActor
@Observable
public final class MapDownloadState {
    /// How a download ended, for the bar to say
    public enum Ending: Sendable, Hashable {
        case loaded(host: String)
        case cancelled
        /// Mudlet's reason, which carries no more of a URL than its scheme and host
        case failed(reason: String)
    }

    /// An ending as shown: seq tells one from the next, even the same ending again
    public struct Ended: Sendable, Hashable {
        public let seq: Int
        public let ending: Ending
        /// Whether it is to be read out, as it came while the download was seen running
        public let readOut: Bool
    }

    @ObservationIgnored private let engine: any IEngine
    @ObservationIgnored private var heard = false
    @ObservationIgnored private var seq = 0

    /// The offer and the download as the engine last told them
    public private(set) var download = MapDownload()
    /// How the last download ended, until dismissed or the next is asked for
    public private(set) var ended: Ended?
    /// downloadMap was called and the engine has said nothing since: a second tap sends nothing
    public private(set) var asked = false

    public init(engine: any IEngine) {
        self.engine = engine
    }

    /// Whether the download button shows: the game offers a map from a host, and none is downloading or asked for
    public var canDownload: Bool {
        download.offered && !download.host.isEmpty && download.state != .downloading && !asked
    }

    public var running: Bool { download.state == .downloading || asked }

    /// Whether Mudlet can still stop the download
    public var cancelable: Bool { download.state == .downloading && download.cancelable }

    /// How far the download has got, 0 to 1; nil while that is not known: before its progress starts, and once it
    /// passes Mudlet's guess of its size
    public var fraction: Double? {
        guard download.state == .downloading, download.maximum > 0, download.value <= download.maximum else { return nil }
        return Double(download.value) / Double(download.maximum)
    }

    /// A new IFrontend.mapDownload
    public func onMapDownload(_ next: MapDownload) {
        let was = heard ? download.state : nil
        // One the player asked for and Mudlet ended before saying it ran is told as one that ran, where Android's
        // shows nothing
        // Not the last one's end again, as the live engine's frames queued before the tap may come after it
        let wasAsked = asked && next != download
        heard = true
        download = next
        asked = false
        guard let ending = Self.ending(next) else {
            ended = nil
            return
        }
        if was == .downloading || wasAsked {
            show(ending, readOut: true)
        } else if was == nil, next.state != .loaded {
            show(ending, readOut: false)
        }
    }

    /// Downloads the offered map in place of the profile's; nothing while one runs or was asked for. Throws why the
    /// engine refused it.
    public func start() throws(EngineRefusal) {
        guard canDownload else { return }
        ended = nil
        asked = true
        do {
            try engine.downloadMap()
        } catch {
            asked = false
            throw error
        }
    }

    /// Stops the download while Mudlet can
    public func cancel() throws(EngineRefusal) {
        guard cancelable else { return }
        try engine.cancelMapDownload()
    }

    /// The player read it, or a load was shown long enough; a later ending stays
    public func dismiss(_ shown: Ended) {
        if ended?.seq == shown.seq { ended = nil }
    }

    /// What a download's state says of how it ended; nil while none has
    public static func ending(_ download: MapDownload) -> Ending? {
        switch download.state {
        case .none, .downloading: nil
        case .loaded: .loaded(host: download.host)
        case .cancelled: .cancelled
        case .failed: .failed(reason: download.error)
        }
    }

    private func show(_ ending: Ending, readOut: Bool) {
        seq += 1
        ended = Ended(seq: seq, ending: ending, readOut: readOut)
    }
}
