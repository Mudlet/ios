import Testing
@testable import MudletCore

/// The text size the player pinches a script console to, against the size its scripts give it
struct ConsoleZoomTests {
    @Test func thePlayersSizesStayWithinTheRange() {
        #expect(ConsoleZoom.clamp(16, start: 8) == 16)
        #expect(ConsoleZoom.clamp(90, start: 30) == ConsoleZoom.maxSize)
        #expect(ConsoleZoom.clamp(1, start: 8) == ConsoleZoom.minSize)
        // A script's size outside the range is not pulled into it by a pinch that has barely begun
        #expect(ConsoleZoom.clamp(60, start: 60) == 60)
        #expect(ConsoleZoom.clamp(2, start: 2) == 2)
        #expect(ConsoleZoom.clamp(54, start: 60) == 54)
        #expect(ConsoleZoom.clamp(70, start: 60) == 60)
    }

    @Test func theEnginesSizeInWholePoints() {
        #expect(ConsoleZoom.points(8.0) == 8)
        #expect(ConsoleZoom.points(10.5) == 11)
        #expect(ConsoleZoom.points(0.0) == 0)
        #expect(ConsoleZoom.points(-1.0) == 0)
        // Swift traps where Kotlin's roundToInt() saturates
        #expect(ConsoleZoom.points(.infinity) == Int.max)
        #expect(ConsoleZoom.points(1e30) == Int.max)
        #expect(ConsoleZoom.points(.nan) == 0)
    }

    @Test func aSizeAScriptSetsLaterIsSetBackToThePlayers() {
        let (afterScript, send) = ConsoleZoom(chosen: 12, scripts: 8).reported(10)
        #expect(send == 12)
        #expect(afterScript.scripts == 10)
        // The engine then reports the player's size: nothing more to send
        let (settled, none) = afterScript.reported(12)
        #expect(none == nil)
        #expect(settled == ConsoleZoom(chosen: 12, scripts: 10))
    }

    @Test func aConsoleMadeAgainGetsThePlayersSize() {
        // Geyser makes its consoles at 8 points
        let (zoom, send) = ConsoleZoom(chosen: 14, scripts: 8).reported(8)
        #expect(send == 14)
        #expect(zoom.scripts == 8)
    }

    @Test func aScriptThatSetsItsSizeAgainInAnswerKeepsIt() {
        let (sent, send) = ConsoleZoom(chosen: 14, scripts: 8).reported(10)
        #expect(send == 14)
        // Its handler of sysFontChangeEvent sets 10 again, in the same turn, so the engine never reports 14
        let (afterAnswer, again) = sent.reported(10)
        #expect(again == nil)
        #expect(afterAnswer == sent)
        // A size it sets later is fought once more
        #expect(afterAnswer.reported(14).zoom.reported(12).send == 14)
    }

    @Test func theAnswerToAnOlderSendIsNoScriptsSize() {
        // 12 then 14 went before the engine answered either
        let zoom = ConsoleZoom(chosen: 10, scripts: 8).chosen(12).chosen(14)
        #expect(zoom.inFlight == [12, 14])
        let (afterOld, send) = zoom.reported(12)
        #expect(send == nil)
        #expect(afterOld.scripts == 8)
        let (settled, none) = afterOld.reported(14)
        #expect(none == nil)
        #expect(settled == ConsoleZoom(chosen: 14, scripts: 8))
    }

    @Test func aFontSizedInPixelsIsLeftAlone() {
        let zoom = ConsoleZoom(chosen: 12, scripts: 8)
        let (after, send) = zoom.reported(0)
        #expect(after == zoom && send == nil)
    }

    @Test func choosingTheSameSizeSendsNothing() {
        let zoom = ConsoleZoom(chosen: 12, scripts: 8)
        #expect(zoom.chosen(12) == zoom)
    }

    @Test func theLuaSetsTheSizeAsAScriptWould() {
        let lua = ConsoleZoom.setFontSizeLua("chat \"room\"\n", size: 14)
        #expect(lua.contains("local name, size = \"chat \\\"room\\\"\\n\", 14"))
        #expect(lua.contains("if setFontSize(name, size)"))
        // Auto wrap is redone, never Geyser's setFontSize(), which can resize the window
        #expect(lua.contains("pcall(w.resetAutoWrap, w)"))
        #expect(!lua.contains(":setFontSize"))
    }

    @Test func luaStrings() {
        #expect(ConsoleZoom.luaString("a \"b\" \\ c\n\r\té") == "\"a \\\"b\\\" \\\\ c\\n\\r\\009é\"")
    }
}
