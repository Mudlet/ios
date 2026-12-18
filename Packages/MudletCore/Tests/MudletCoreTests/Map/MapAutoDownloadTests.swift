import Testing
@testable import MudletCore

/// The map a game offers, downloaded by itself once in a profile's life into a map with no rooms
@MainActor
struct MapAutoDownloadTests {
    func offer(_ state: MapDownload.State = .none, offered: Bool = true, host: String = "maps.example.org") -> MapDownload {
        MapDownload(offered: offered, host: host, state: state)
    }

    @Test func aMapWithNoRoomsIsDownloadedOnceAndTheProfileDecided() {
        let auto = MapAutoDownload(decided: false)
        #expect(auto.offered(offer()), "an offer asks whether the map has rooms")
        #expect(!auto.decided, "not decided until the areas are known")
        #expect(auto.areas(anyRooms: false) == .download)
        #expect(auto.decided)
        #expect(!auto.offered(offer()), "the same offer again asks nothing")
        #expect(!auto.offered(offer(.downloading)), "nor its download running")
    }

    @Test func aMapWithRoomsIsKeptAndTheProfileDecided() {
        let auto = MapAutoDownload(decided: false)
        #expect(auto.offered(offer()))
        #expect(auto.areas(anyRooms: true) == .keepMap)
        #expect(auto.decided)
        // The player may empty the map later: the first offer decided, and the button is theirs
        #expect(!auto.offered(offer()))
        #expect(auto.areas(anyRooms: false) == .notAsked)
    }

    @Test func aDecidedProfileNeverAsksAgain() {
        let auto = MapAutoDownload(decided: true)
        #expect(!auto.offered(offer()))
        #expect(auto.areas(anyRooms: false) == .notAsked)
    }

    @Test func aFailedDownloadIsNotTriedAgain() {
        let auto = MapAutoDownload(decided: false)
        _ = auto.offered(offer())
        #expect(auto.areas(anyRooms: false) == .download)
        #expect(!auto.offered(offer(.downloading)))
        #expect(!auto.offered(offer(.failed)), "its failure")
        // A restarted engine, or the profile opened again, has downloaded nothing yet
        auto.attached()
        #expect(!auto.offered(offer()), "the offer of a restarted engine")
        #expect(auto.decided)
    }

    @Test func onlyAnOfferFromAHostWithNoDownloadYetIsAskedAbout() {
        let auto = MapAutoDownload(decided: false)
        #expect(!auto.offered(offer(offered: false)), "no offer")
        #expect(!auto.offered(offer(.downloading)), "a download running")
        #expect(!auto.offered(offer(.loaded)), "the player's download loaded")
        #expect(!auto.offered(offer(.failed)), "failed")
        #expect(!auto.offered(offer(.cancelled)), "cancelled")
        #expect(!auto.offered(offer(host: "")), "a URL with no host, as a file's")
        #expect(!auto.decided)
        #expect(auto.offered(offer()))
    }

    @Test func oneAskAtATime() {
        let auto = MapAutoDownload(decided: false)
        #expect(auto.offered(offer()))
        #expect(!auto.offered(offer()), "the offer again while asking asks no second time")
        #expect(!auto.decided)
        #expect(auto.areas(anyRooms: false) == .download)
        #expect(auto.areas(anyRooms: false) == .notAsked, "an answer is taken once")
    }

    @Test func anOfferThatWentWhileAskedDecidesNothing() {
        let auto = MapAutoDownload(decided: false)
        _ = auto.offered(offer())
        _ = auto.offered(offer(offered: false))
        #expect(auto.areas(anyRooms: false) == .wait)
        #expect(!auto.decided)
        // The player's own download began meanwhile
        #expect(auto.offered(offer()))
        _ = auto.offered(offer(.downloading))
        #expect(auto.areas(anyRooms: false) == .wait)
        #expect(!auto.decided)
        // The player tapped the button meanwhile, which Mudlet has not answered yet
        #expect(auto.offered(offer()))
        #expect(auto.areas(anyRooms: false, downloadAsked: true) == .wait)
        #expect(!auto.decided)
    }

    @Test func aRefusedAskIsAskedAgainAtTheNextOffer() {
        let auto = MapAutoDownload(decided: false)
        #expect(!auto.refused(), "nothing asked")
        _ = auto.offered(offer())
        #expect(auto.refused())
        #expect(!auto.decided)
        #expect(auto.areas(anyRooms: false) == .notAsked, "a late answer to it is not taken")
        #expect(auto.offered(offer()))
    }

    @Test func anAskOfTheLastEngineGoesUnansweredOnceAttachedAgain() {
        let auto = MapAutoDownload(decided: false)
        _ = auto.offered(offer())
        auto.attached()
        #expect(auto.areas(anyRooms: false) == .notAsked)
        #expect(auto.offered(offer()), "the new engine's offer is asked about")
        #expect(auto.areas(anyRooms: false) == .download)
    }
}
