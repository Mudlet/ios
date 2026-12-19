import Foundation
import MudletCore
import MudletCoreTesting
import Testing

/// The map a game offers, downloaded by itself once in a profile's life, against the fake engine's map
@MainActor
@Suite final class MapAutoDownloaderTests {
    let frontend = RecordingFrontend()
    let engine: FakeEngine
    let session = FakeMapSession(map: FakeMap())
    let suite = "MapAutoDownloaderTests-\(UUID().uuidString)"
    let defaults: UserDefaults
    let store: MapAutoDownloadStore
    let state: MapDownloadState
    let laterBlocks = MapRoomsTests.LaterBlocks()

    init() throws {
        engine = FakeEngine(game: .demo, frontend: frontend)
        engine.map = session
        defaults = try #require(UserDefaults(suiteName: suite))
        store = MapAutoDownloadStore(defaults: defaults)
        state = MapDownloadState(engine: engine)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    /// A profile's downloader, given each IFrontend.mapDownload with the bar's state, as the app's session gives them
    func downloader(_ profile: String = "Achaea") -> MapAutoDownloader {
        let blocks = laterBlocks
        let auto = MapAutoDownloader(profile: profile, engine: engine, download: state, store: store, later: { blocks.blocks.append($0) })
        session.downloadHeard = { [state] in
            state.onMapDownload($0)
            auto.onMapDownload($0)
        }
        return auto
    }

    @Test func theFirstOfferIntoAMapWithNoRoomsDownloadsItAndDecides() {
        let auto = downloader()
        session.offer(host: "maps.example.org")
        // Not from inside the engine's call
        #expect(session.download.state == .none)
        laterBlocks.run()
        #expect(session.download.state == .downloading)
        #expect(auto.notice?.host == "maps.example.org")
        #expect(auto.notice?.running == true)
        #expect(auto.decided)
        #expect(store.decided(profile: "Achaea"))
        session.endDownload(loaded: .demo)
        #expect(auto.notice?.ending == .loaded(host: "maps.example.org"))
        #expect(frontend.events.contains { if case .mapDownload(let d) = $0 { d.state == .loaded } else { false } })
    }

    @Test func dismissingTheNoticeTakesHowItEndedFromTheMapsBarToo() {
        let auto = downloader()
        session.offer(host: "maps.example.org")
        laterBlocks.run()
        session.endDownload(loaded: nil, error: "no route to host")
        #expect(state.ended != nil)
        auto.dismiss()
        #expect(auto.notice == nil)
        #expect(state.ended == nil, "the map does not show again what the player dismissed")
    }

    @Test func dismissingTheNoticeWhileItRunsLeavesTheDownloadRunning() {
        let auto = downloader()
        session.offer(host: "maps.example.org")
        laterBlocks.run()
        auto.dismiss()
        #expect(auto.notice == nil)
        #expect(state.running)
        session.endDownload(loaded: .demo)
        #expect(auto.notice == nil, "a dismissed notice does not come back as the download ends")
        #expect(state.ended?.ending == .loaded(host: "maps.example.org"), "the map's bar still tells how it ended")
    }

    @Test func onlyALoadGoesByItself() {
        let auto = downloader()
        session.offer(host: "maps.example.org")
        laterBlocks.run()
        #expect(auto.notice?.goesByItself == false)
        session.endDownload(loaded: .demo)
        #expect(auto.notice?.goesByItself == true)
        for ending in [MapDownloadState.Ending.cancelled, .failed(reason: "no route to host")] {
            #expect(!MapAutoDownloader.Notice(host: "maps.example.org", ending: ending).goesByItself)
        }
    }

    @Test func aMapWithRoomsIsKeptAndDecides() {
        session.map = .demo
        let auto = downloader()
        session.offer(host: "maps.example.org")
        laterBlocks.run()
        #expect(session.download.state == .none)
        #expect(auto.notice == nil)
        #expect(store.decided(profile: "Achaea"))
    }

    @Test func aDecidedProfileNeverAsks() {
        store.setDecided(profile: "achaea")
        let auto = downloader("ACHAEA")
        session.offer(host: "maps.example.org")
        #expect(laterBlocks.blocks.isEmpty)
        #expect(auto.notice == nil)
        #expect(session.download.state == .none)
    }

    @Test func thePlayersOwnDownloadAskedMeanwhileWaits() throws {
        let auto = downloader()
        session.offer(host: "maps.example.org")
        // The player taps before the engine has said it began
        let heard = session.downloadHeard
        session.downloadHeard = nil
        try state.start()
        session.downloadHeard = heard
        laterBlocks.run()
        #expect(!auto.decided)
        #expect(!store.decided(profile: "Achaea"))
        #expect(auto.notice == nil)
    }

    @Test func aRefusedDownloadShowsAsItsFailureAndDecides() {
        let auto = downloader()
        session.offer(host: "maps.example.org")
        // An engine with no map has none with rooms, and refuses the download
        engine.map = nil
        laterBlocks.run()
        #expect(auto.notice?.ending == .failed(reason: "the fake engine has no downloadMap()"))
        #expect(store.decided(profile: "Achaea"))
    }

    @Test func aNewEngineLeavesWhatTheLastWasAskedAndTheNewOnesOfferDecides() {
        let auto = downloader()
        session.offer(host: "maps.example.org")
        auto.attached()
        laterBlocks.run()
        #expect(session.download.state == .none)
        #expect(!auto.decided)
        session.offer(host: "maps.example.org")
        laterBlocks.run()
        #expect(session.download.state == .downloading)
        #expect(auto.decided)
        auto.attached()
        #expect(auto.notice == nil, "the last engine's download is gone with it")
    }

    @Test func thePlayersNextDownloadTakesTheNoticeAway() throws {
        let auto = downloader()
        session.offer(host: "maps.example.org")
        laterBlocks.run()
        session.endDownload(loaded: nil, error: "timed out")
        #expect(auto.notice?.ending == .failed(reason: "timed out"))
        try state.start()
        #expect(auto.notice == nil)
    }

    @Test func theDecisionIsKeptUnderAndroidsKeyUntilTheProfileIsForgotten() {
        _ = downloader("Achaea")
        session.map = .demo
        session.offer(host: "maps.example.org")
        laterBlocks.run()
        #expect(defaults.object(forKey: "mapAutoDownload:achaea") as? Bool == true, "under the name it has always had")
        store.forget(profile: "ACHAEA")
        #expect(defaults.object(forKey: "mapAutoDownload:achaea") == nil)
    }
}
