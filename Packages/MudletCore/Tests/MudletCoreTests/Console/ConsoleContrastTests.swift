import Testing
@testable import MudletCore

struct ConsoleContrastTests {
    private let console = ConsoleColors()

    @Test func aColourWithEnoughContrastIsKept() {
        #expect(ConsoleContrast.raised(ConsoleColors.defaultForeground, on: ConsoleColors.defaultBackground) == ConsoleColors.defaultForeground)
        let yellow = ConsoleColor(rgb: 0xFFFF00)
        #expect(ConsoleContrast.raised(yellow, on: ConsoleColor(rgb: 0x000000)) == yellow)
    }

    @Test func darkBlueOnBlackIsLightenedJustToTheMinimum() {
        // Reads at about 1.6:1 on black
        let blue = ConsoleColor(rgb: 0x0000CD)
        let raised = ConsoleContrast.raised(blue, on: ConsoleColor(rgb: 0x000000))
        let ratio = MapBehindText.contrast(raised.rgb, 0x000000)
        #expect(ratio >= 4.5)
        #expect(ratio < 4.7)
        // Still blue: lightened toward white, its blue the strongest
        #expect(raised.blue > raised.red && raised.blue > raised.green)
    }

    @Test func lightTextOnWhiteIsDarkened() {
        let raised = ConsoleContrast.raised(ConsoleColor(rgb: 0xFFFF55), on: ConsoleColor(rgb: 0xFFFFFF))
        #expect(MapBehindText.contrast(raised.rgb, 0xFFFFFF) >= 4.5)
        #expect(raised.rgb != 0x000000)
    }

    @Test func whereLighterCannotReachItTheTextGoesDarker() {
        // Lighter than the grey under it, but white would not reach 4.5:1 there: it goes to the dark side
        let background = ConsoleColor(rgb: 0x808080)
        let raised = ConsoleContrast.raised(ConsoleColor(rgb: 0x888888), on: background)
        #expect(MapBehindText.contrast(raised.rgb, background.rgb) >= 4.5)
        #expect(MapBehindText.luminance(raised.rgb) < MapBehindText.luminance(background.rgb))
    }

    @Test func aRunsAlphaIsKept() {
        let raised = ConsoleContrast.raised(ConsoleColor(rgb: 0x000080, alpha: 0.7), on: ConsoleColor(rgb: 0x000000))
        #expect(raised.alpha == 0.7)
    }

    @Test func spansAreRaisedOnTheirOwnBackgroundOrTheConsoles() {
        let spans = [
            ConsoleSpan(start: 0, end: 4, foreground: ConsoleColor(rgb: 0x000080)),
            ConsoleSpan(start: 4, end: 8, foreground: ConsoleColor(rgb: 0x000080), background: ConsoleColor(rgb: 0xFFFFFF)),
        ]
        let raised = ConsoleContrast.raised(spans, colors: console)
        #expect(MapBehindText.contrast(raised[0].foreground.rgb, 0x000000) >= 4.5)
        // Navy on white already reads
        #expect(raised[1].foreground == spans[1].foreground)
        #expect(raised[0].start == 0 && raised[0].end == 4)
    }

    @Test func theConsolesOwnForegroundIsRaised() {
        let dim = ConsoleColors(foreground: ConsoleColor(rgb: 0x303030), background: ConsoleColor(rgb: 0x000000))
        #expect(MapBehindText.contrast(ConsoleContrast.raised(dim).foreground.rgb, 0x000000) >= 4.5)
        #expect(ConsoleContrast.raised(dim).background == dim.background)
    }
}
