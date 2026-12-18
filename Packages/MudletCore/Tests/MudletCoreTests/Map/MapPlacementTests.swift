import Testing
@testable import MudletCore

/// Where the app's map is: beside the text on a wide screen, in front of it or away
struct MapPlacementTests {
    let phone = 393.0
    let expanded = MapPlacement.besideLeastWidth
    let tablet = 1366.0

    @Test func onAWideScreenTheMapIsBesideTheTextFromTheFirst() {
        #expect(MapPlacement.fitsBeside(width: expanded, beside: true, scriptMapper: false))
        #expect(MapPlacement.fitsBeside(width: tablet, beside: true, scriptMapper: false))
        #expect(MapPlacement().place(fits: true) == .beside)
        // Just short of it, an iPad in Split View or a phone in landscape, it is not
        #expect(!MapPlacement.fitsBeside(width: expanded - 1, beside: true, scriptMapper: false))
        #expect(!MapPlacement.fitsBeside(width: phone, beside: true, scriptMapper: false))
        #expect(MapPlacement().place(fits: false) == MapPlace.none)
    }

    @Test func withoutTheSettingOrWithAScriptsMapperTheMapIsNeverBeside() {
        #expect(!MapPlacement.fitsBeside(width: tablet, beside: false, scriptMapper: false))
        #expect(!MapPlacement.fitsBeside(width: tablet, beside: true, scriptMapper: true))
        // The map button then brings it to the front, as on a phone
        #expect(MapPlacement().toggled(fits: false).place(fits: false) == .inFront)
    }

    @Test func theMapButtonPutsTheMapBesideTheTextAwayAndBringsItBack() {
        let hidden = MapPlacement().toggled(fits: true)
        #expect(hidden.place(fits: true) == MapPlace.none)
        let back = hidden.toggled(fits: true)
        #expect(back.place(fits: true) == .beside)
        #expect(back == MapPlacement())
    }

    @Test func onAPhoneTheMapButtonSwapsTheMapAndTheText() {
        let front = MapPlacement().toggled(fits: false)
        #expect(front.place(fits: false) == .inFront)
        #expect(front.toggled(fits: false).place(fits: false) == MapPlace.none)
        // Sent back there, it was never put away beside the text: a wider screen has it there
        #expect(front.toggled(fits: false).place(fits: true) == .beside)
    }

    @Test func aResizeKeepsWhatThePlayerChose() {
        // The map in front in Split View goes beside the text as the app gets the whole screen, and to the front again
        let front = MapPlacement().toggled(fits: false)
        #expect(front.place(fits: true) == .beside)
        #expect(front.place(fits: false) == .inFront)
        // Put away there, with the button, it stays away either way
        let away = front.toggled(fits: true)
        #expect(away.place(fits: false) == MapPlace.none)
        #expect(away.place(fits: true) == MapPlace.none)
        // A map beside the text that the screen narrows under leaves the text, rather than covering it
        #expect(MapPlacement().place(fits: false) == MapPlace.none)
        // Hidden beside the text, the button on a narrow screen brings it to the front, which is beside again on a wide one
        let frontAgain = away.toggled(fits: false)
        #expect(frontAgain.place(fits: false) == .inFront)
        #expect(frontAgain.place(fits: true) == .beside)
    }

    @Test func theMapBesideTheTextLeavesBothTheirLeast() {
        #expect(MapPlacement.besideWidth(expanded) == MapPlacement.mapLeastWidth)
        #expect(MapPlacement.besideWidth(expanded) == expanded - MapPlacement.consoleLeastWidth)
        #expect(MapPlacement.besideWidth(tablet) == tablet * 0.4)
        for width in [expanded, 900, tablet, 2560] {
            let map = MapPlacement.besideWidth(width)
            #expect(map >= MapPlacement.mapLeastWidth && width - map >= MapPlacement.consoleLeastWidth, "\(width): the map \(map)")
        }
    }

    @Test func aScriptsMapperCountsOnlyWhileItIsOnTheScreen() {
        func window(_ name: String, kind: String = "miniConsole", shown: Bool = true) -> ScriptWindowInfo {
            var window = ScriptWindowInfo()
            window.name = name
            window.kind = kind
            window.shown = shown
            return window
        }
        #expect(MapPlacement.scriptMapperShown([window("chat"), window("map", kind: "mapper")]))
        #expect(!MapPlacement.scriptMapperShown([window("map", kind: "mapper", shown: false)]))
        #expect(!MapPlacement.scriptMapperShown([window("chat")]))
    }
}
