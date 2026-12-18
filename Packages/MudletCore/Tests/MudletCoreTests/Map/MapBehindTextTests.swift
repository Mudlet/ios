import Testing
@testable import MudletCore

/// How strongly the map shows behind the console's text, so the text stays readable
struct MapBehindTextTests {
    private static let opaque: UInt32 = 0xFF00_0000

    // The console's defaults, consoleForeground on consoleBackground
    private static let consoleForeground = 0xC0C0C0
    private static let consoleBackground = 0x000000

    // Qt's colours that Mudlet's map uses by default (Host's mGreen_2, mCyan_2, mRed_2 and mFgColor_2)
    private static let darkGreen = 0x008000
    private static let darkCyan = 0x008080
    private static let darkRed = 0x800000
    private static let lightGray = 0xC0C0C0

    private func readable(_ foreground: Int, _ background: Int, _ alpha: Float) -> Bool {
        [0xFFFFFF, 0x000000, 0x808080, 0xFF0000, 0x00FF00, 0x0000FF].allSatisfy {
            MapBehindText.contrast(foreground, MapBehindText.blend(under: background, over: $0, alpha: alpha)) >= MapBehindText.minContrast
        }
    }

    // A frame as an array of 0xAARRGGBB pixels, row by row, with its tones
    private struct Frame {
        let width: Int
        let height: Int
        var pixels: [UInt32]

        init(_ width: Int, _ height: Int, fill: UInt32) {
            self.width = width
            self.height = height
            pixels = [UInt32](repeating: fill, count: width * height)
        }

        mutating func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ colour: UInt32) {
            for row in y..<(y + h) {
                for column in x..<(x + w) { pixels[row * width + column] = colour }
            }
        }

        func tones() -> MapBehindText.Tones? {
            MapBehindText.tones(width: width, height: height) { y, into in
                into.replaceSubrange(0..<width, with: pixels[(y * width)..<(y * width + width)])
            }
        }

        func share(_ colour: UInt32) -> Double {
            Double(pixels.count { $0 == colour }) / Double(pixels.count)
        }
    }

    // Mudlet's default map: DarkGreen and DarkCyan rooms on its black background, joined by exits in LightGray a
    // pixel wide, the player's room DarkRed; roomColours instead where given
    private func mudletMap(_ roomColours: [Int] = [darkGreen, darkCyan]) -> Frame {
        var frame = Frame(1080, 1500, fill: Self.opaque | 0x000000)
        let step = 120
        for y in stride(from: step / 2, to: frame.height - step / 2, by: step) {
            for x in stride(from: step / 2, to: frame.width - step / 2, by: step) {
                frame.rect(x, y, step, 1, Self.opaque | UInt32(Self.lightGray))
                frame.rect(x - 20, y - 20, 40, 40, Self.opaque | UInt32(roomColours[(x + y) / step % roomColours.count]))
            }
        }
        frame.rect(frame.width / 2 - 20, frame.height / 2 - 20, 40, 40, Self.opaque | UInt32(Self.darkRed))
        return frame
    }

    @Test func mudletsDefaultMapShowsFarMoreThanTheWorstCase() throws {
        let frame = mudletMap()
        let exits = frame.share(Self.opaque | UInt32(Self.lightGray))
        #expect(exits < MapBehindText.outliers, "the exits are a thin share of it: \(exits)")
        let tones = try #require(frame.tones())
        #expect(tones == MapBehindText.Tones(lightest: 0x008080, darkest: 0x000000), "the rooms' colours, not the thin exits'")
        let worst = MapBehindText.alpha(foreground: Self.consoleForeground, background: Self.consoleBackground)
        let alpha = MapBehindText.alpha(foreground: Self.consoleForeground, background: Self.consoleBackground, tones: tones)
        #expect(worst == 0.31)
        #expect(alpha == MapBehindText.maxAlpha, "as strong as it goes")
        for room in [Self.darkGreen, Self.darkCyan, 0x000000] {
            let over = MapBehindText.blend(under: Self.consoleBackground, over: room, alpha: alpha)
            #expect(MapBehindText.contrast(Self.consoleForeground, over) >= MapBehindText.minContrast, "default text over \(room)")
        }
    }

    @Test func aWhiteRoomKeepsTheMapAsFaintAsTheWorstCase() throws {
        let tones = try #require(mudletMap([Self.darkGreen, 0xFFFFFF]).tones())
        #expect(tones.lightest == 0xFFFFFF)
        let alpha = MapBehindText.alpha(foreground: Self.consoleForeground, background: Self.consoleBackground, tones: tones)
        #expect(alpha == MapBehindText.alpha(foreground: Self.consoleForeground, background: Self.consoleBackground))
        #expect(alpha == 0.31)
        #expect(readable(Self.consoleForeground, Self.consoleBackground, alpha))
    }

    @Test func aFewBrightPixelsDoNotDecideIt() {
        var frame = mudletMap()
        let before = frame.tones()
        // A white column, which one of the 256 columns sampled falls on
        frame.rect(2, 0, 1, frame.height, Self.opaque | 0xFFFFFF)
        #expect(frame.tones() == before)
        // A white band across 3% of it counts
        frame.rect(0, 0, frame.width, frame.height * 3 / 100, Self.opaque | 0xFFFFFF)
        #expect(frame.tones()?.lightest == 0xFFFFFF)
    }

    @Test func transparentPixelsAreTheBackgroundAndAnEmptyFrameHasNoTones() {
        var frame = mudletMap()
        let tones = frame.tones()
        frame.rect(0, 0, frame.width, frame.height / 2, 0x00FF_FFFF)
        #expect(frame.tones() == tones, "a transparent white is not white")
        #expect(Frame(10, 10, fill: 0).tones() == nil)
        #expect(MapBehindText.tones(width: 0, height: 10) { _, _ in } == nil)
    }

    @Test func textAlreadyHardToReadGetsNoMapHoweverDarkTheMap() throws {
        // Mudlet's dark blue on black is below 4.5:1 on its own
        #expect(MapBehindText.contrast(0x000080, 0x000000) < MapBehindText.minContrast)
        #expect(MapBehindText.alpha(foreground: 0x000080, background: 0x000000) == 0)
        let tones = try #require(mudletMap().tones())
        #expect(MapBehindText.alpha(foreground: 0x000080, background: 0x000000, tones: tones) == 0)
        #expect(MapBehindText.alpha(foreground: 0x000080, background: 0x000000, tones: MapBehindText.Tones(lightest: 0x000000, darkest: 0x000000)) == 0)
    }

    @Test func theMostIsWhereDefaultTextOverADefaultExitKeepsThreeToOne() {
        func overExit(_ alpha: Float) -> Double {
            MapBehindText.contrast(Self.consoleForeground, MapBehindText.blend(under: Self.consoleBackground, over: Self.lightGray, alpha: alpha))
        }
        #expect(overExit(MapBehindText.maxAlpha) >= 3.0)
        #expect(overExit(MapBehindText.maxAlpha + 0.01) < 3.0)
        // A map of the background's colour alone changes nothing, and shows at the most
        #expect(MapBehindText.alpha(foreground: Self.consoleForeground, background: Self.consoleBackground, tones: MapBehindText.Tones(lightest: 0, darkest: 0)) == MapBehindText.maxAlpha)
    }

    @Test func textKeepsItsContrastOverEveryColourBetweenTheTonesAndTheBackground() {
        var random = SplitMix64(seed: 9011)
        for _ in 0..<2000 {
            let foreground = Int.random(in: 0..<0x1000000, using: &random)
            let background = Int.random(in: 0..<0x1000000, using: &random)
            let a = Int.random(in: 0..<0x1000000, using: &random)
            let b = Int.random(in: 0..<0x1000000, using: &random)
            let tones = MapBehindText.Tones(lightest: channels(a, b, max), darkest: channels(a, b, min))
            let alpha = MapBehindText.alpha(foreground: foreground, background: background, tones: tones)
            if alpha == 0 { continue }
            for _ in 0..<50 {
                // A colour between the tones, or the background, drawn at the alpha or less, as a translucent pixel is
                var between = 0
                for channel in 0..<3 {
                    let shift = 16 - 8 * channel
                    let low = min(tones.darkest >> shift & 0xFF, background >> shift & 0xFF)
                    let high = max(tones.lightest >> shift & 0xFF, background >> shift & 0xFF)
                    between |= Int.random(in: low...high, using: &random) << shift
                }
                let over = MapBehindText.blend(under: background, over: between, alpha: alpha * Float.random(in: 0..<1, using: &random))
                let contrast = MapBehindText.contrast(foreground, over)
                #expect(
                    contrast >= MapBehindText.minContrast - 0.05,
                    "\(hex(foreground)) on \(hex(background)) at \(alpha) over \(hex(between)): \(contrast)"
                )
            }
        }
    }

    @Test func dimmerTextGetsAFainterMapThatKeepsItReadable() {
        let alpha = MapBehindText.alpha(foreground: 0x808080, background: 0x000000)
        #expect(alpha > 0 && alpha < 0.31, "fainter than the worst case's for the defaults, but some: \(alpha)")
        #expect(readable(0x808080, 0x000000, alpha))
        #expect(!readable(0x808080, 0x000000, alpha + 0.01), "the next step up would not be")
    }

    @Test func onALightBackgroundTheMapsDarkRoomsAreWhatDimItsText() {
        // A white room changes nothing on white: the dark ones are what the alpha is held down by
        let alpha = MapBehindText.alpha(foreground: 0x606060, background: 0xFFFFFF)
        #expect(alpha > 0 && alpha < MapBehindText.maxAlpha, "fainter than the most, but some: \(alpha)")
        #expect(readable(0x606060, 0xFFFFFF, alpha))
        #expect(!readable(0x606060, 0xFFFFFF, alpha + 0.01), "the next step up would not be")
        #expect(alpha == MapBehindText.alpha(foreground: 0x606060, background: 0xFFFFFF, tones: MapBehindText.Tones(lightest: 0xFFFFFF, darkest: 0x000000)))
    }

    @Test func theContrastAndBlendAreWcagsAndSrgbs() {
        #expect(abs(MapBehindText.contrast(0xFFFFFF, 0x000000) - 21) <= 1e-9)
        #expect(abs(MapBehindText.contrast(0x123456, 0x123456) - 1) <= 1e-9)
        #expect(MapBehindText.blend(under: 0x000000, over: 0xFFFFFF, alpha: 0.3) == 0x4D4D4D)
        #expect(MapBehindText.blend(under: 0x804020, over: 0x000000, alpha: 0) == 0x804020)
        // In Float, as Android blends: in Double this is 12
        #expect(MapBehindText.blend(under: 12, over: 62, alpha: 0.01) == 13)
    }

    private func channels(_ a: Int, _ b: Int, _ pick: (Int, Int) -> Int) -> Int {
        (0..<3).reduce(0) { rgb, channel in
            let shift = 16 - 8 * channel
            return rgb | pick(a >> shift & 0xFF, b >> shift & 0xFF) << shift
        }
    }

    private func hex(_ rgb: Int) -> String {
        let digits = String(rgb, radix: 16)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }
}

// A seeded generator, so the random cases are the same on every run
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
