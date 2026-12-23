import Testing
@testable import MudletCore

struct ConsoleTextTests {
    // Android's BlinkTextTest: blinking text as desktop Mudlet draws it, pulsing with "Blinking text" on, steady in
    // italics with it off
    private let runs = [ColorRun(start: 0, length: 4, attributes: .blink), ColorRun(start: 5, length: 4, attributes: .fastBlink)]

    private func spanAt(_ spans: [ConsoleSpan], _ index: Int) -> ConsoleSpan? {
        let found = spans.filter { index >= $0.start && index < $0.end }
        return found.count == 1 ? found[0] : nil
    }

    @Test func aPulseRunsFromWholeToFaintAndBack() {
        #expect(abs(ConsoleText.blinkOpacity(0, fast: false) - 1) < 1e-6)
        #expect(abs(ConsoleText.blinkOpacity(1000, fast: false) - 0.4) < 1e-6)
        #expect(abs(ConsoleText.blinkOpacity(500, fast: false) - 0.7) < 1e-6)
        #expect(abs(ConsoleText.blinkOpacity(2000, fast: false) - 1) < 1e-6)
        #expect(abs(ConsoleText.blinkOpacity(500, fast: true) - 0.4) < 1e-6)
        #expect(abs(ConsoleText.blinkOpacity(1000, fast: true) - 1) < 1e-6)
    }

    @Test func aBlinkingLinePulsesOnlyWithBlinkingTextOnAndMotionNotReduced() {
        #expect(ConsoleText.pulses(runs, blinkText: true, reduceMotion: false))
        #expect(!ConsoleText.pulses(runs, blinkText: false, reduceMotion: false), "off, it is drawn still, in italics")
        #expect(!ConsoleText.pulses(runs, blinkText: true, reduceMotion: true))
        #expect(!ConsoleText.pulses([ColorRun(start: 0, length: 5)], blinkText: true, reduceMotion: false))
    }

    @Test func onlyALineWithABlinkingRunBlinks() {
        #expect(ConsoleText.blinks(runs))
        #expect(!ConsoleText.blinks([ColorRun(start: 0, length: 5)]))
    }

    @Test func pulsingTextFadesAndSteadyTextIsItalic() {
        let pulsing = ConsoleText.spans(runs, length: 15, blinkMs: 500)
        #expect(abs((spanAt(pulsing, 0)?.foreground.alpha ?? 0) - 0.7) < 0.01)
        #expect(abs((spanAt(pulsing, 5)?.foreground.alpha ?? 0) - 0.4) < 0.01)
        #expect(spanAt(pulsing, 0)?.italic == false)

        let steady = ConsoleText.spans(runs, length: 15)
        #expect(spanAt(steady, 0)?.foreground.alpha == 1)
        #expect(spanAt(steady, 0)?.italic == true)
        #expect(spanAt(steady, 5)?.italic == true)
    }

    // What ui/AnsiText.kt draws, which Android has no test of its own for

    @Test func thePaletteTheCubeAndTheGreys() {
        #expect(ConsoleText.ansiColor(1) == ConsoleColor(rgb: 0xCD0000))
        // Black is lifted to dark grey
        #expect(ConsoleText.ansiColor(0) == ConsoleColor(rgb: 0x5C5C5C))
        #expect(ConsoleText.ansiColor(16) == ConsoleColor(rgb: 0x000000))
        #expect(ConsoleText.ansiColor(196) == ConsoleColor(rgb: 0xFF0000))
        #expect(ConsoleText.ansiColor(231) == ConsoleColor(rgb: 0xFFFFFF))
        #expect(ConsoleText.ansiColor(67) == ConsoleColor(rgb: 0x5F87AF))
        #expect(ConsoleText.ansiColor(232) == ConsoleColor(rgb: 0x080808))
        #expect(ConsoleText.ansiColor(255) == ConsoleColor(rgb: 0xEEEEEE))
        #expect(ConsoleText.ansiColor(300) == ConsoleColor(rgb: 0xEEEEEE))
    }

    @Test func runsTakeTheConsolesColoursWhereTheySetNone() {
        let colors = ConsoleColors(foreground: ConsoleColor(rgb: 0x00FF00), background: ConsoleColor(rgb: 0x101010))
        let spans = ConsoleText.spans([ColorRun(start: 0, length: 2), ColorRun(start: 2, length: 3, fg: ColorRun.rgb(0x123456), bg: 4)], length: 5, colors: colors)
        #expect(spans == [
            ConsoleSpan(start: 0, end: 2, foreground: ConsoleColor(rgb: 0x00FF00)),
            ConsoleSpan(start: 2, end: 5, foreground: ConsoleColor(rgb: 0x123456), background: ConsoleColor(rgb: 0x2060EE)),
        ])
    }

    @Test func textInTheConsolesBackgroundIsLiftedToShow() {
        let black = ConsoleSpan(start: 0, end: 1, foreground: ConsoleColor(rgb: 0x5C5C5C))
        #expect(ConsoleText.spans([ColorRun(start: 0, length: 1, fg: ColorRun.rgb(0))], length: 1) == [black])
        // On a background of its own it shows as it is
        let onWhite = ConsoleText.spans([ColorRun(start: 0, length: 1, fg: ColorRun.rgb(0), bg: 15)], length: 1)
        #expect(onWhite.first?.foreground == ConsoleColor(rgb: 0))
    }

    @Test func reverseSwapsAndConcealedHides() {
        let reversed = ConsoleText.spans([ColorRun(start: 0, length: 1, fg: 1, attributes: .reverse)], length: 1)
        #expect(reversed.first?.foreground == ConsoleColors.defaultBackground)
        #expect(reversed.first?.background == ConsoleColor(rgb: 0xCD0000))
        let concealed = ConsoleText.spans([ColorRun(start: 0, length: 1, fg: 1, attributes: .concealed)], length: 1)
        #expect(concealed.first?.foreground == .transparent)
        let onBlue = ConsoleText.spans([ColorRun(start: 0, length: 1, fg: 1, bg: 4, attributes: .concealed)], length: 1)
        #expect(onBlue.first?.foreground == ConsoleColor(rgb: 0x2060EE))
    }

    @Test func stylesAndARunPastTheTextsEnd() {
        let spans = ConsoleText.spans([ColorRun(start: 1, length: 10, attributes: [.bold, .italic, .underline, .strikeOut]), ColorRun(start: 9, length: 2)], length: 4)
        #expect(spans == [ConsoleSpan(start: 1, end: 4, foreground: ConsoleColors.defaultForeground, bold: true, italic: true, underline: true, strikeOut: true)])
    }

    @Test func theConsoleColoursStatus() {
        #expect(ConsoleColors.of("#112233 #a0B0c0") == ConsoleColors(foreground: ConsoleColor(rgb: 0x112233), background: ConsoleColor(rgb: 0xA0B0C0)))
        for bad in [nil, "", "#112233", "#11223 #a0b0c0", "112233 #a0b0c0", "#112233  #a0b0c0", "#11223g #a0b0c0", "#112233 #a0b0c0 "] {
            #expect(ConsoleColors.of(bad) == ConsoleColors(), "\(String(describing: bad))")
        }
    }

    @Test func aRunPastTheEndOfEveryIntEndsWithTheLine() {
        // A run's start and length come from the engine: their sum overflowing would trap in Swift
        let spans = ConsoleText.spans([ColorRun(start: 1, length: Int.max, fg: 2)], length: 5)
        #expect(spans.map { [$0.start, $0.end] } == [[1, 5]])
    }

    // As desktop's TTextEdit::resolveRunColors and drawCustomDecorations, Mudlet/Mudlet development at 6f87138a

    @Test func overlinedTextHasItsLine() {
        let spans = ConsoleText.spans([ColorRun(start: 0, length: 2, fg: 1, attributes: .overline)], length: 2)
        #expect(spans.first?.overline == true)
        #expect(ConsoleText.spans([ColorRun(start: 0, length: 2, fg: 1)], length: 2).first?.overline == false)
    }

    @Test func anOverlineIsInTheRunsForegroundAsDrawn() {
        let colors = ConsoleColors(foreground: ConsoleColor(rgb: 0xC0C0C0), background: ConsoleColor(rgb: 0x000000))
        func color(_ run: ColorRun, blinkMs: Int64? = nil) -> ConsoleColor? {
            ConsoleText.spans([run], length: 1, colors: colors, blinkMs: blinkMs).first?.overlineColor
        }
        let red = ColorRun.rgb(0xFF0000)
        let blue = ColorRun.rgb(0x0000FF)
        #expect(color(ColorRun(start: 0, length: 1, fg: red, attributes: .overline)) == ConsoleColor(rgb: 0xFF0000))
        #expect(color(ColorRun(start: 0, length: 1)) == nil, "SGR 55 ends it: the run after has none")
        // After reverse, as desktop's paintGraphemeForeground gives drawCustomDecorations effectiveFgColor
        #expect(color(ColorRun(start: 0, length: 1, fg: red, bg: blue, attributes: [.overline, .reverse])) == ConsoleColor(rgb: 0x0000FF))
        #expect(color(ColorRun(start: 0, length: 1, fg: red, bg: red, attributes: [.overline, .reverse])) == ConsoleColor(rgb: 0xFF0000))
        #expect(color(ColorRun(start: 0, length: 1, fg: red, attributes: [.overline, .reverse])) == ConsoleColor(rgb: 0x000000))
        // Faded with the text as it pulses, and hidden with it where concealed
        let faded = color(ColorRun(start: 0, length: 1, fg: red, attributes: [.overline, .blink]), blinkMs: 1000)
        #expect(abs((faded?.alpha ?? 1) - 0.4) < 1e-6)
        #expect(color(ColorRun(start: 0, length: 1, fg: red, bg: blue, attributes: [.overline, .concealed])) == ConsoleColor(rgb: 0x0000FF))
        // Raised with the text where Increase Contrast raises it
        let dim = ConsoleText.spans([ColorRun(start: 0, length: 1, fg: ColorRun.rgb(0x202020), attributes: .overline)], length: 1, colors: colors)
        let raised = ConsoleContrast.raised(dim, colors: colors).first
        #expect(raised?.overlineColor == raised?.foreground)
        #expect(raised?.overlineColor != ConsoleColor(rgb: 0x202020))
    }

    @Test func reversedTextInItsBackgroundsColourKeepsItAndGetsWhiteOrBlack() {
        let colors = ConsoleColors(foreground: ConsoleColor(rgb: 0xC0C0C0), background: ConsoleColor(rgb: 0x000000))
        // Dark: on white
        // A background of its own, as the console's is lifted to show (textInTheConsolesBackgroundIsLiftedToShow)
        let dark = ConsoleText.spans(
            [ColorRun(start: 0, length: 1, fg: ColorRun.rgb(0x000000), bg: ColorRun.rgb(0x000000), attributes: .reverse)],
            length: 1, colors: colors)
        #expect(dark.first?.foreground == ConsoleColor(rgb: 0x000000))
        #expect(dark.first?.background == ConsoleColor(rgb: 0xFFFFFF))
        // Light: on black
        let light = ConsoleText.spans(
            [ColorRun(start: 0, length: 1, fg: ColorRun.rgb(0xF0F0F0), bg: ColorRun.rgb(0xF0F0F0), attributes: .reverse)],
            length: 1, colors: colors)
        #expect(light.first?.foreground == ConsoleColor(rgb: 0xF0F0F0))
        #expect(light.first?.background == ConsoleColor(rgb: 0x000000))
    }

    @Test func lightnessRoundsAsQtsDoes() {
        // QColor::lightness() rounds (max + min) / 2, so a full colour is 128, light, and reversed on itself gets black
        #expect(ConsoleColor(rgb: 0xFF0000).lightness == 128)
        #expect(ConsoleColor(rgb: 0x7F7F7F).lightness == 127)
        #expect(ConsoleColor(rgb: 0x808080).lightness == 128)
        let red = ColorRun.rgb(0xFF0000)
        let reversed = ConsoleText.spans([ColorRun(start: 0, length: 1, fg: red, bg: red, attributes: .reverse)], length: 1)
        #expect(reversed.first?.background == ConsoleColor(rgb: 0x000000))
    }

    @Test func aMatchIsBlackOnYellowAndKeepsTheRestOfItsStyle() {
        let red = ConsoleText.ansiColor(1)
        let black = ConsoleText.matchForeground
        let yellow = ConsoleText.matchBackground
        let spans = [
            ConsoleSpan(start: 0, end: 4, foreground: red, bold: true),
            ConsoleSpan(start: 6, end: 9, foreground: red, background: red, underline: true),
        ]
        // From inside the first, over the text no span covers, into the second
        #expect(
            ConsoleText.marked(spans, matched: [2..<7]) == spans + [
                ConsoleSpan(start: 2, end: 4, foreground: black, background: yellow, bold: true),
                ConsoleSpan(start: 4, end: 6, foreground: black, background: yellow),
                ConsoleSpan(start: 6, end: 7, foreground: black, background: yellow, underline: true),
            ])
        #expect(ConsoleText.marked(spans, matched: []) == spans)
    }
}
