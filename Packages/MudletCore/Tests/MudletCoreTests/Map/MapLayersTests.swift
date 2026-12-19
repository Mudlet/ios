import Testing
@testable import MudletCore

/// Which of the app's maps the game screen draws: one to read at a time, in front, beside, behind or in the corner
struct MapLayersTests {
    let phone = 393.0
    let tablet = 1366.0

    func layers(
        width: Double, behind: Bool = false, corner: Bool = true, beside: Bool = true, scriptMapper: Bool = false,
        drawn: Bool = false, placement: MapPlacement = MapPlacement()
    ) -> MapLayers {
        MapLayers(
            width: width, behindText: behind, inCorner: corner, besideText: beside, scriptMapper: scriptMapper,
            scriptMapperDrawn: drawn, placement: placement)
    }

    @Test func onAPhoneTheMapIsInTheCornerUntilBroughtToTheFront() {
        let away = layers(width: phone)
        #expect(away.place == MapPlace.none)
        #expect(away.corner && !away.mapBehind && !away.textBehind && !away.cutOut)
        #expect(away.asksAtConsole)
        let front = layers(width: phone, placement: MapPlacement().toggled(fits: away.fits))
        #expect(front.place == .inFront)
        // One map at a time, and the map in front asks for its own size
        #expect(!front.corner && !front.asksAtConsole && !front.textBehind)
    }

    @Test func seeThroughPutsTheMapBehindTheTextAndTheTextBehindTheMap() {
        let away = layers(width: phone, behind: true)
        #expect(away.mapBehind && !away.corner && !away.textBehind)
        // Cut out ahead, so the map in front has a cut-out frame the moment it opens
        #expect(away.cutOut)
        let front = layers(width: phone, behind: true, placement: MapPlacement(inFront: true))
        #expect(front.textBehind && !front.mapBehind && front.cutOut)
    }

    @Test func besideTheTextNoMapIsBehindItOrInItsCorner() {
        let beside = layers(width: tablet, behind: true)
        #expect(beside.place == .beside)
        #expect(beside.besideWidth == MapPlacement.besideWidth(tablet))
        #expect(!beside.mapBehind && !beside.textBehind && !beside.corner && !beside.asksAtConsole)
        // Its frame is drawn whole, as nothing shows through it
        #expect(!beside.cutOut)
        let putAway = layers(width: tablet, placement: MapPlacement().toggled(fits: true))
        #expect(putAway.place == MapPlace.none && putAway.besideWidth == 0)
        #expect(putAway.corner && putAway.asksAtConsole)
    }

    @Test func aScriptsMapperIsTheMapThenSoNoneIsInTheCorner() {
        let script = layers(width: tablet, scriptMapper: true, drawn: true)
        #expect(!script.fits && script.place == MapPlace.none)
        #expect(!script.corner)
        #expect(!layers(width: phone, behind: true, scriptMapper: true, drawn: true).mapBehind)
    }

    @Test func aScriptsMapperShownButNotDrawnTakesTheMapFromBesideTheTextAlone() {
        // As on Android: shown, it leaves the area wide enough to dock it; only drawn is it the map read
        let page = layers(width: tablet, scriptMapper: true)
        #expect(!page.fits && page.place == MapPlace.none)
        #expect(page.corner)
        #expect(layers(width: phone, behind: true, scriptMapper: true).mapBehind)
    }

    @Test func theCornerIsTheSettings() {
        #expect(!layers(width: phone, corner: false).corner)
        #expect(!layers(width: tablet, beside: false, placement: MapPlacement()).fits)
        #expect(layers(width: tablet, beside: false).corner)
    }
}
