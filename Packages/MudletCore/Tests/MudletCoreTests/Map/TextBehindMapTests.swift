import Foundation
import Testing
@testable import MudletCore

/// How strongly the console's text shows behind the map in front, and the frame's background cut out for it
struct TextBehindMapTests {
    static let opaque: UInt32 = 0xFF00_0000

    // The console's defaults, consoleForeground on consoleBackground
    let consoleForeground = 0xC0C0C0
    let consoleBackground = 0x000000

    // Qt's colours that Mudlet's map uses by default (Host's mGreen_2, mCyan_2, mRed_2 and mFgColor_2)
    static let darkGreen = 0x008000
    static let darkCyan = 0x008080
    static let darkRed = 0x800000
    static let lightGray = 0xC0C0C0

    // A frame as 0xAARRGGBB pixels, row by row
    struct Frame {
        let width: Int
        let height: Int
        var pixels: [UInt32]

        init(_ width: Int, _ height: Int, _ fill: UInt32) {
            self.width = width
            self.height = height
            pixels = [UInt32](repeating: fill, count: width * height)
        }

        mutating func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ colour: UInt32) {
            for row in y..<(y + h) {
                for column in x..<(x + w) { pixels[row * width + column] = colour }
            }
        }

        // Of a copy, as the frame is cut out while its ground is found
        func ground() -> TextBehindMap.Ground? {
            var copy = pixels
            return TextBehindMap.cutOut(&copy, width: width, height: height)
        }

        func kept() -> [UInt32] { pixels.map(TextBehindMapTests.kept) }

        func keptGround() -> TextBehindMap.Ground? {
            var copy = kept()
            return TextBehindMap.cutOut(&copy, width: width, height: height, layout: .abgr)
        }

        // The steps a pass takes: one for each run of the background along a row within the frame's sides, and one for
        // each other pixel there
        func steps(_ background: UInt32) -> Int {
            var steps = 0
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let pixel = pixels[y * width + x]
                    if pixel != background || x == 1 || pixels[y * width + x - 1] != background { steps += 1 }
                }
            }
            return steps
        }
    }

    // The 0xAARRGGBB pixel as a bitmap of premultiplied red-first bytes keeps it, read as a little-endian device's
    static func kept(_ pixel: UInt32) -> UInt32 {
        let alpha = pixel >> 24
        let channels = [16, 8, 0].map { ((pixel >> UInt32($0) & 0xFF) * alpha + 127) / 255 }
        return alpha << 24 | channels[2] << 16 | channels[1] << 8 | channels[0]
    }

    // Mudlet's default map: DarkGreen and DarkCyan rooms on its black background, joined by exits in LightGray a pixel
    // wide, the player's room DarkRed; roomColours and background instead where given
    func mudletMap(_ roomColours: [Int] = [darkGreen, darkCyan], background: UInt32 = opaque | 0x000000) -> Frame {
        var frame = Frame(1080, 1500, background)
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

    // Whether each solid colour of ground with 3:1 against its background keeps it against the text drawn at alpha:
    // the blends of the console's colours over that background, and every colour between them
    func keeps(_ ground: TextBehindMap.Ground, _ alpha: Float, foreground: Int? = nil, background: Int? = nil) -> Bool {
        let foreground = foreground ?? consoleForeground
        let background = background ?? consoleBackground
        let under = ground.background ?? background
        let drawn = [under, MapBehindText.blend(under: under, over: foreground, alpha: alpha), MapBehindText.blend(under: under, over: background, alpha: alpha)]
        let corners = (0..<8).map { corner in
            (0..<3).reduce(0) { rgb, channel in
                let shift = 16 - 8 * channel
                let values = drawn.map { $0 >> shift & 0xFF }
                let value = (corner >> channel) & 1 == 0 ? values.min() ?? 0 : values.max() ?? 0
                return rgb | value << shift
            }
        }
        let luminances = corners.map { MapBehindText.luminance($0) }
        let low = luminances.min() ?? 0
        let high = luminances.max() ?? 0
        return ground.solid.filter { MapBehindText.contrast($0, under) >= TextBehindMap.minContrast }.allSatisfy { colour in
            !(low...high).contains(MapBehindText.luminance(colour))
                && (drawn + corners).allSatisfy { MapBehindText.contrast(colour, $0) >= TextBehindMap.minContrast }
        }
    }

    // The next alpha up from alpha that TextBehindMap tries, made as it makes it
    func step(_ alpha: Float) -> Float { Float(Int((alpha * 100).rounded()) + 1) / 100 }

    func alpha(_ ground: TextBehindMap.Ground?) -> Float {
        TextBehindMap.alpha(ground: ground, foreground: consoleForeground, background: consoleBackground)
    }

    @Test func mudletsDefaultMapIsHeldDownByItsDarkGreenRooms() throws {
        let ground = try #require(mudletMap().ground())
        #expect(ground == TextBehindMap.Ground(background: 0x000000, solid: [Self.darkGreen, Self.darkCyan, Self.darkRed, Self.lightGray]), "the rooms' and the exits' colours on its black")
        let alpha = alpha(ground)
        #expect(alpha == 0.19)
        #expect(keeps(ground, alpha))
        #expect(!keeps(TextBehindMap.Ground(background: 0, solid: [Self.darkGreen]), step(alpha)), "the next step up loses DarkGreen's 3:1")
    }

    @Test func whiteRoomsLeaveItToTheExitsWhichAllowTheMost() throws {
        let ground = try #require(mudletMap([0xFFFFFF]).ground())
        let alpha = alpha(ground)
        #expect(alpha == TextBehindMap.maxAlpha, "the swap of the map behind the text: default text over a default exit at 3:1")
        #expect(keeps(ground, alpha))
        #expect(!keeps(TextBehindMap.Ground(background: 0, solid: [Self.lightGray]), step(alpha)))
    }

    @Test func roomsBarelyAtThreeToOneLeaveNoRoomForText() throws {
        #expect((3.0...3.01).contains(MapBehindText.contrast(0x575A56, 0x000000)))
        let ground = try #require(mudletMap([0x575A56]).ground())
        #expect(ground.solid.contains(0x575A56))
        #expect(alpha(ground) == 0)
    }

    @Test func colourBelowThreeToOneAlreadyIsNotWeighed() {
        // Mudlet's dark blue on black has no 3:1 to lose
        #expect(alpha(TextBehindMap.Ground(background: 0x000000, solid: [0x000080, Self.lightGray])) == TextBehindMap.maxAlpha)
    }

    @Test func noFrameShowsNoTextAndAnEmptyOneTheMost() throws {
        #expect(alpha(nil) == 0)
        var none: [UInt32] = []
        #expect(TextBehindMap.cutOut(&none, width: 0, height: 10) == nil)
        let empty = try #require(Frame(200, 100, Self.opaque | 0x102030).ground())
        #expect(empty == TextBehindMap.Ground(background: 0x102030, solid: []))
        #expect(alpha(empty) == TextBehindMap.maxAlpha)
    }

    @Test func antialiasedEdgesAreNotRoomsOfTheirOwn() {
        var frame = Frame(600, 600, Self.opaque | 0x000000)
        for x in stride(from: 50, to: 550, by: 100) {
            // A LightGray room with an edge a pixel wide of half LightGray all round it
            frame.rect(x - 1, 49, 42, 42, Self.opaque | 0x606060)
            frame.rect(x, 50, 40, 40, Self.opaque | UInt32(Self.lightGray))
            // A line drawn between rows, as two rows of different shares of it
            frame.rect(x, 300, 80, 1, Self.opaque | 0x686868)
            frame.rect(x, 301, 80, 1, Self.opaque | 0x989898)
            // and one on a row of its own, alone
            frame.rect(x, 400, 80, 1, Self.opaque | 0x707070)
            // and a diagonal one
            for i in 0..<60 { frame.rect(x + i, 450 + i, 1, 1, Self.opaque | 0x7070A0) }
        }
        #expect(MapBehindText.contrast(0x606060, 0x000000) > 3.0 && MapBehindText.contrast(0x686868, 0x000000) > 3.0, "the edges would count")
        #expect(frame.ground()?.solid == [0x707070, 0x7070A0, 0x989898, Self.lightGray])
    }

    @Test func strayPixelsDoNotCount() {
        var frame = mudletMap()
        frame.rect(5, 5, TextBehindMap.minPixels + 1, 1, Self.opaque | 0x575A56)
        #expect(frame.ground()?.solid.contains(0x575A56) == false, "63 inside a row of 65")
        frame.rect(5, 5, TextBehindMap.minPixels + 2, 1, Self.opaque | 0x575A56)
        #expect(frame.ground()?.solid.contains(0x575A56) == true)
    }

    @Test func onALightMapItsDarkRoomsAreWhatHoldTheTextDown() throws {
        let ground = try #require(mudletMap([0x000080, 0x404040], background: Self.opaque | 0xFFFFFF).ground())
        #expect(ground.background == 0xFFFFFF)
        let alpha = alpha(ground)
        #expect(alpha > 0 && alpha < TextBehindMap.maxAlpha, "some, but less than the most: \(alpha)")
        #expect(keeps(ground, alpha))
        #expect(!keeps(ground, step(alpha)))
    }

    @Test func aTransparentFrameIsWeighedOverTheConsolesBackground() throws {
        var frame = mudletMap(background: 0)
        let ground = try #require(frame.ground())
        #expect(ground.background == nil)
        #expect(ground.solid == [Self.darkGreen, Self.darkCyan, Self.darkRed, Self.lightGray])
        #expect(alpha(mudletMap().ground()) == alpha(ground))
        // Translucent pixels are an edge's, not a room's
        frame.rect(0, 0, 200, 200, 0x80FF_FFFF)
        #expect(frame.ground() == ground)
    }

    @Test func aFrameOfManyColoursKeepsEachOfThem() {
        // Apart in one channel alone, as a map's colours often are
        let colours = (0..<200).map { 0x400000 + 0x100 * $0 }
        var frame = Frame(20 * 16 + 4, 10 * 16 + 4, Self.opaque)
        for (i, colour) in colours.enumerated() {
            frame.rect(4 + i % 20 * 16, 4 + i / 20 * 16, 12, 12, Self.opaque | UInt32(colour))
        }
        #expect(frame.ground()?.solid == colours)
    }

    // frame cut out is frame with each pixel of background transparent and no other changed, in either layout
    func expectCutOut(_ what: String, _ frame: Frame, _ background: UInt32?, sourceLocation: SourceLocation = #_sourceLocation) {
        let expected = frame.pixels.map { $0 == background ? 0 : $0 }
        var cut = frame.pixels
        let found = TextBehindMap.cutOut(&cut, width: frame.width, height: frame.height)?.background
        #expect(found == background.map { Int($0 & 0xFF_FFFF) }, "\(what)", sourceLocation: sourceLocation)
        #expect(cut == expected, "\(what)", sourceLocation: sourceLocation)
        var kept = frame.kept()
        _ = TextBehindMap.cutOut(&kept, width: frame.width, height: frame.height, layout: .abgr)
        #expect(kept == expected.map(Self.kept), "\(what), as a bitmap keeps it", sourceLocation: sourceLocation)
    }

    @Test func theCutOutClearsTheBackgroundAlone() {
        let background = Self.opaque | 0x102030
        var map = mudletMap(background: background)
        // What is not the background, at the frame's sides and in its corners too: a colour next to it, a colour with
        // red and blue the other way about, its colour translucent, and a room's
        let others: [UInt32] = [Self.opaque | 0x102031, Self.opaque | 0x302010, 0x7F10_2030, Self.opaque | UInt32(Self.darkGreen)]
        for (i, other) in others.enumerated() {
            map.rect(0, 200 * i, 3, 90, other)
            map.rect(map.width - 2, 200 * i + 100, 2, 90, other)
            map.rect(250 * i, 0, 125, 2, other)
            map.rect(250 * i + 125, map.height - 1, 125, 1, other)
            map.rect(400, 300 + 200 * i, 200, 90, other)
        }
        expectCutOut("a map", map, background)

        // Frames too small to have a pixel within their sides, or a row or a column of them
        for (width, height) in [(1, 1), (2, 2), (7, 1), (1, 7), (7, 2), (2, 7), (3, 3), (7, 3), (3, 7)] {
            var frame = Frame(width, height, background)
            frame.pixels[0] = Self.opaque | 0x102031
            if width * height > 4 { frame.pixels[frame.pixels.count - 1] = 0x7F10_2030 }
            expectCutOut("\(width) by \(height)", frame, width * height == 1 ? Self.opaque | 0x102031 : background)
        }
    }

    @Test func aFrameWithNoBackgroundIsNotCut() {
        var frame = mudletMap(background: 0)
        frame.rect(0, 0, 200, 200, 0x80FF_FFFF)
        // Opaque black and white, the nearest there is to a colour that no pixel has
        frame.rect(300, 60, 90, 3, Self.opaque)
        frame.rect(300, 180, 90, 3, Self.opaque | 0xFFFFFF)
        frame.rect(0, 300, 1, 90, Self.opaque | 0xFFFFFF)
        expectCutOut("a transparent frame", frame, nil)
    }

    @Test func aRunOfTheBackgroundIsPassedInOneStep() {
        // A frame is weighed and cut out as each comes, millions of pixels of it, and most of them the map's background
        let background = Self.opaque | 0x102030
        var empty = Frame(1000, 800, background).pixels
        #expect(TextBehindMap.scan(&empty, width: 1000, height: 800, layout: .argb)?.steps == 798)
        let map = mudletMap(background: background)
        let steps = map.steps(background)
        #expect(steps < map.pixels.count / 5, "\(steps) steps for a map of \(map.pixels.count) pixels")
        var copy = map.pixels
        #expect(TextBehindMap.scan(&copy, width: map.width, height: map.height, layout: .argb)?.steps == steps)
        var kept = map.kept()
        #expect(TextBehindMap.scan(&kept, width: map.width, height: map.height, layout: .abgr)?.steps == steps)
        // and a transparent frame's, with nothing to cut
        var transparent = mudletMap(background: 0).pixels
        #expect(TextBehindMap.scan(&transparent, width: map.width, height: map.height, layout: .argb)?.steps == steps)
    }

    @Test func aPixelWithinARoomIsNotTriedLineByLine() {
        // Rooms are most of what a map draws, and a pixel's lines cost several times what passing it does
        var frame = Frame(300, 300, Self.opaque | 0x102030)
        frame.rect(100, 100, 100, 100, Self.opaque | UInt32(Self.darkGreen))
        let scan = TextBehindMap.scan(&frame.pixels, width: frame.width, height: frame.height, layout: .argb)
        #expect(scan?.ground == TextBehindMap.Ground(background: 0x102030, solid: [Self.darkGreen]))
        #expect(scan?.weighed == 4 * 99, "the room's outermost pixels alone")
    }

    @Test func anEdgeTwoPixelsWideIsNoRoomWhereItHasItsColourOnThreeSides() {
        // A room with an edge two pixels wide on each side, each a share of its grey: the outer pixels of each count,
        // 38 of them, and the inner ones, with the room on their fourth side, do not, or each edge would have 76
        var frame = Frame(200, 200, Self.opaque)
        frame.rect(78, 80, 2, 40, Self.opaque | 0x303030)
        frame.rect(120, 80, 2, 40, Self.opaque | 0x404040)
        frame.rect(80, 78, 40, 2, Self.opaque | 0x505050)
        frame.rect(80, 120, 40, 2, Self.opaque | 0x606060)
        frame.rect(80, 80, 40, 40, Self.opaque | UInt32(Self.lightGray))
        #expect(frame.ground() == TextBehindMap.Ground(background: 0x000000, solid: [Self.lightGray]))
        #expect(frame.ground() == frame.keptGround())
        // Long enough for its outer pixels alone, each edge counts
        frame.rect(78, 60, 2, 80, Self.opaque | 0x303030)
        #expect(frame.ground()?.solid == [0x303030, Self.lightGray])
    }

    @Test func aBitmapsOwnPixelsHaveTheGroundTheirColoursHave() {
        let usual = mudletMap(background: Self.opaque | 0x102030)
        #expect(usual.ground() == TextBehindMap.Ground(background: 0x102030, solid: [Self.darkGreen, Self.darkCyan, Self.darkRed, Self.lightGray]))
        #expect(usual.ground() == usual.keptGround())

        // Translucent pixels, whose colours a bitmap keeps premultiplied, are not weighed as colours either way
        var transparent = mudletMap(background: 0)
        transparent.rect(0, 0, 200, 200, 0x80FF_FFFF)
        transparent.rect(300, 60, 90, 3, 0xFE30_70B0)
        #expect(transparent.ground() == TextBehindMap.Ground(background: nil, solid: [Self.darkGreen, Self.darkCyan, Self.darkRed, Self.lightGray]))
        #expect(transparent.ground() == transparent.keptGround())

        var random = SeededGenerator(seed: 9011)
        for n in 0..<20 {
            // Rooms, lines and their edges in colours that differ in every channel, on a background of one
            let colours = (0..<6).map { _ in Self.opaque | UInt32.random(in: 0..<0x100_0000, using: &random) }
            var frame = Frame(160, 120, colours[0])
            for _ in 0..<40 {
                let colour = colours[Int.random(in: 1..<colours.count, using: &random)]
                let x = Int.random(in: 2..<130, using: &random)
                let y = Int.random(in: 2..<90, using: &random)
                let w = Int.random(in: 1..<28, using: &random)
                let h = Int.random(in: 1..<28, using: &random)
                frame.rect(x, y, w, h, colour)
                // An edge of a share of it over the background, as antialiasing leaves
                let share = Double(Int.random(in: 1..<8, using: &random)) / 8
                let edge = [0, 8, 16].reduce(Self.opaque) { mixed, shift in
                    let from = Double(colours[0] >> UInt32(shift) & 0xFF)
                    let to = Double(colour >> UInt32(shift) & 0xFF)
                    return mixed | UInt32((from + share * (to - from)).rounded()) << UInt32(shift)
                }
                frame.rect(x - 1, y, 1, h, edge)
                frame.rect(x, y - 1, w, 1, edge)
            }
            #expect(frame.ground() == frame.keptGround(), "frame \(n)")
            expectCutOut("frame \(n)", frame, colours[0])
        }
    }

    @Test func whereTwoColoursAreAsCommonTheBackgroundIsTheLesserInEitherLayout() {
        // Blue is the lesser as 0xRRGGBB, and the greater as a bitmap keeps it
        var frame = Frame(100, 100, Self.opaque | 0x0000FF)
        frame.rect(50, 0, 50, 100, Self.opaque | 0x010000)
        #expect(frame.ground()?.background == 0x0000FF)
        #expect(frame.keptGround()?.background == 0x0000FF)
    }

    @Test func anEdgeIsMeasuredByRedBeforeBlueInEitherLayout() {
        // Beside 0xC864C8 over black, red and blue are as far apart: by red, half way, 0x643462 is its edge to within
        // rounding; by blue, 49% of the way, its green is too strong for one
        var frame = Frame(200, 100, Self.opaque)
        frame.rect(20, 40, 100, 1, Self.opaque | 0x643462)
        frame.rect(20, 41, 100, 1, Self.opaque | 0xC864C8)
        #expect(frame.ground() == TextBehindMap.Ground(background: 0x000000, solid: [0xC864C8]))
        #expect(frame.ground() == frame.keptGround())
        // and the same with red and blue the other way about, where it is no edge
        var mirrored = Frame(200, 100, Self.opaque)
        mirrored.rect(20, 40, 100, 1, Self.opaque | 0x623464)
        mirrored.rect(20, 41, 100, 1, Self.opaque | 0xC864C8)
        #expect(mirrored.ground() == TextBehindMap.Ground(background: 0x000000, solid: [0x623464, 0xC864C8]))
        #expect(mirrored.ground() == mirrored.keptGround())
    }

    @Test func everyRoomKeepsThreeToOneAndOneMoreStepWouldLoseIt() {
        var random = SeededGenerator(seed: 9011)
        for _ in 0..<2000 {
            let solid = (0..<Int.random(in: 1..<5, using: &random)).map { _ in Int.random(in: 0..<0x100_0000, using: &random) }
            let ground = TextBehindMap.Ground(background: Int.random(in: 0..<0x100_0000, using: &random), solid: solid)
            let foreground = Int.random(in: 0..<0x100_0000, using: &random)
            let background = Int.random(in: 0..<0x100_0000, using: &random)
            let alpha = TextBehindMap.alpha(ground: ground, foreground: foreground, background: background)
            let message = "\(ground), #\(String(foreground, radix: 16)) on #\(String(background, radix: 16)): \(alpha)"
            if alpha > 0 { #expect(keeps(ground, alpha, foreground: foreground, background: background), "\(message)") }
            if alpha < TextBehindMap.maxAlpha { #expect(!keeps(ground, step(alpha), foreground: foreground, background: background), "\(message)") }
        }
    }
}

// Seeded, as Kotlin's Random(9011) cannot be reproduced here
private struct SeededGenerator: RandomNumberGenerator {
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
