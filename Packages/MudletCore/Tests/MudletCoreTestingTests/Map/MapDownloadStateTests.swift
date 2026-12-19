import Foundation
import MudletCore
import MudletCoreTesting
import Testing

/// The map the game offers and the player's download of it, against the fake engine's map
@MainActor
@Suite struct MapDownloadStateTests {
    let engine = FakeEngine(game: .demo)
    let session = FakeMapSession(map: FakeMap())
    let state: MapDownloadState

    init() {
        engine.map = session
        state = MapDownloadState(engine: engine)
        session.downloadHeard = { [state] in state.onMapDownload($0) }
    }

    @Test func theButtonShowsOnlyForAnOfferFromAHostWithNoDownloadUnderWay() throws {
        #expect(!state.canDownload)
        session.offer(host: "")
        #expect(!state.canDownload)
        session.offer(host: "example.org")
        #expect(state.canDownload)
        try state.start()
        #expect(!state.canDownload)
        #expect(state.running)
        session.endDownload(loaded: nil, error: "timed out")
        #expect(state.canDownload)
        #expect(!state.running)
    }

    @Test func aSecondTapBeforeTheEngineAnswersSendsNothing() throws {
        session.offer(host: "example.org")
        // The engine says nothing from inside the call, as it may not
        session.downloadHeard = nil
        try state.start()
        #expect(state.asked)
        try state.start()
        #expect(session.download.state == .downloading)
        state.onMapDownload(session.download)
        #expect(!state.asked)
    }

    @Test func askingAgainHidesHowTheLastEndedBeforeTheEngineAnswers() throws {
        session.offer(host: "example.org")
        try state.start()
        session.endDownload(loaded: nil, error: "timed out")
        #expect(state.ended != nil)
        session.downloadHeard = nil
        try state.start()
        #expect(state.ended == nil)
    }

    @Test func aDownloadThatFailsBeforeItRunsIsToldAsOneThatFailedRunning() throws {
        session.offer(host: "example.org")
        session.downloadHeard = nil
        try state.start()
        // Mudlet fails it at once, never having said it was downloading
        state.onMapDownload(MapDownload(offered: true, host: "example.org", state: .failed, error: "host not found"))
        #expect(state.ended?.readOut == true)
    }

    @Test func theLastEndAgainAfterATapIsNoAnswerToIt() throws {
        session.offer(host: "example.org")
        try state.start()
        session.endDownload(loaded: nil, error: "timed out")
        let last = session.download
        session.downloadHeard = nil
        try state.start()
        // The live engine's frame of the last end, queued before the tap, comes after it
        state.onMapDownload(last)
        #expect(state.ended?.readOut != true)
    }

    @Test func aRefusedDownloadThrowsAndCanBeAskedAgain() throws {
        session.offer(host: "example.org")
        try state.start()
        // Mudlet refuses a second while one runs
        state.onMapDownload(MapDownload(offered: true, host: "example.org"))
        #expect(throws: EngineRefusal("the map is already downloading")) { try state.start() }
        #expect(!state.asked)
        #expect(state.canDownload)
    }

    @Test func progressIsAFractionOfMudletsGuessUntilItPassesIt() throws {
        session.offer(host: "example.org")
        try state.start()
        #expect(state.fraction == nil)
        session.downloadProgress(value: 1_000_000)
        #expect(state.fraction == 0.25)
        session.downloadProgress(value: 5_000_000)
        #expect(state.fraction == nil)
    }

    @Test func cancelGoesOnlyWhileMudletCanStopIt() throws {
        session.offer(host: "example.org")
        try state.cancel()
        try state.start()
        session.downloadProgress(value: 4_000_000, cancelable: false)
        #expect(!state.cancelable)
        try state.cancel()
        session.downloadProgress(value: 10)
        #expect(state.cancelable)
        try state.cancel()
        #expect(state.ended?.ending == .cancelled)
        #expect(state.ended?.readOut == true)
        #expect(!state.cancelable)
    }

    @Test func anEndingStaysUntilDismissedOrTheNextDownloadAndIsReadOutOnce() throws {
        session.offer(host: "example.org")
        try state.start()
        session.endDownload(loaded: nil, error: "host not found")
        let failed = try #require(state.ended)
        #expect(failed.ending == .failed(reason: "host not found"))
        #expect(failed.readOut)
        // The same end again, as the engine may repeat it, is not a new one
        state.onMapDownload(session.download)
        #expect(state.ended == failed)
        try state.start()
        #expect(state.ended == nil)
        session.endDownload(loaded: .demo)
        let loaded = try #require(state.ended)
        #expect(loaded.ending == .loaded(host: "example.org"))
        #expect(loaded.seq != failed.seq)
        // An older ending's dismissal leaves a later one
        state.dismiss(failed)
        #expect(state.ended == loaded)
        state.dismiss(loaded)
        #expect(state.ended == nil)
    }

    @Test func anEndingHeardFirstIsShownWithoutBeingReadOutUnlessTheMapLoaded() {
        state.onMapDownload(MapDownload(offered: true, host: "example.org", state: .failed, error: "refused"))
        #expect(state.ended?.ending == .failed(reason: "refused"))
        #expect(state.ended?.readOut == false)

        let later = MapDownloadState(engine: engine)
        later.onMapDownload(MapDownload(offered: true, host: "example.org", state: .loaded))
        #expect(later.ended == nil)
    }

    @Test func aProfileClosingForgetsTheEnding() throws {
        session.offer(host: "example.org")
        try state.start()
        session.endDownload(loaded: nil, error: "x")
        state.onMapDownload(MapDownload())
        #expect(state.ended == nil)
        #expect(!state.canDownload)
    }
}
