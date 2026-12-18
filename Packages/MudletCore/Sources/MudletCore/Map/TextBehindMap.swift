import Foundation

/// How strongly the main console's text shows behind the app's map in front, the swap of MapBehindText: as strongly as
/// keeps each of the map's rooms and exit lines at WCAG 1.4.11's 3:1 against the faint text drawn around it. Colours
/// are 0xRRGGBB, blended in sRGB.
///
/// The engine paints the frame's background opaque (Mudlet's map background colour), so text behind it would never
/// show. The text is drawn over that colour instead, and the frame on top with the pixels of exactly that colour cut
/// out (cutOut): the text shows where the map has nothing drawn, as it would behind a transparent one.
public enum TextBehindMap {
    /// The most the text shows, whatever the map: no more than the map shows behind the text at most
    public static let maxAlpha = MapBehindText.maxAlpha

    /// WCAG 1.4.11's least contrast for graphics, such as a map's rooms and exits
    public static let minContrast = 3.0

    /// The fewest pixels a colour is solid in to count: fewer are stray, such as where two edges meet
    public static let minPixels = 64

    // How far a blend's channels may be from the exact mix, for the renderer's rounding
    static let rounding = 2.0

    // No colour's, so that no pixel is taken for the background of a frame that has none
    static let noColour: UInt32 = 0xFFFF_FFFF

    /// What of a frame the text behind it is weighed against: its background, nil where it is transparent, and solid,
    /// the colours other than it that its rooms and exit lines are drawn in
    public struct Ground: Sendable, Hashable {
        public var background: Int?
        public var solid: [Int]

        public init(background: Int?, solid: [Int]) {
            self.background = background
            self.solid = solid
        }
    }

    /// How a pixel's bytes lie in the UInt32 it is read as. Only an opaque pixel's colour is read, so the pixels may be
    /// premultiplied or not.
    public enum Layout: Sendable {
        /// 0xAARRGGBB
        case argb
        /// 0xAABBGGRR: the bytes of a bitmap whose pixels are red first, as a CGContext of byteOrder32Big and
        /// premultipliedLast keeps them, read as the UInt32s of a little-endian device
        case abgr

        var red: UInt32 { self == .argb ? 16 : 0 }
        var blue: UInt32 { self == .argb ? 0 : 16 }

        // The colour of a pixel of this layout as 0xRRGGBB, and of a 0xRRGGBB as this layout has it: red and blue stay
        // or change places
        func rgb(_ colour: UInt32) -> UInt32 {
            ((colour >> red & 0xFF) << 16) | (colour & 0xFF00) | (colour >> blue & 0xFF)
        }
    }

    /// Makes each opaque pixel of exactly the frame's background colour transparent, so what is under them shows, and
    /// gives the Ground of the frame, width by height of pixels in layout, row by row, the same whichever. Its
    /// background is the commonest colour of the grid MapBehindText.tones samples, or none where at least half of them
    /// are not opaque: no pixel changes then. A solid colour is one at least minPixels opaque pixels have on both sides
    /// along a row, a column or a diagonal, but not those of them that lie between the background and a colour beside
    /// them across that line, the antialiased edge of a room or of a line drawn between pixels, which is seen as part
    /// of what it edges. Nil for a frame of no pixels.
    public static func cutOut(_ pixels: inout [UInt32], width: Int, height: Int, layout: Layout = .argb) -> Ground? {
        scan(&pixels, width: width, height: height, layout: layout)?.ground
    }

    /// What cutOut found, and what it took: steps, the times its pass went on, once for each run of the background
    /// along a row and once for each other pixel, and weighed, the pixels it tried line by line, which those within a
    /// room are not
    struct Scan {
        var ground: Ground
        var steps: Int
        var weighed: Int
    }

    // One pass for the colours and the cut: a frame is ten megabytes, and a second pass over it costs as much again as
    // passing its background does. A pixel that was cut counts for those after it as the background did: it is not
    // their colour, and edges nothing
    static func scan(_ pixels: inout [UInt32], width: Int, height: Int, layout: Layout) -> Scan? {
        guard width > 0, height > 0, pixels.count >= width * height else { return nil }
        let background = Self.background(pixels, width: width, height: height, layout: layout)
        let ground = background.map { layout.rgb(UInt32($0)) } ?? noColour
        // The pixel that is passed and cut: with no background the transparent one, which stays what it is
        let skip: UInt32 = background != nil ? 0xFF00_0000 | ground : 0
        var counts: [UInt32: Int] = [:]
        // Counted a run at a time, as a room's pixels come one after another
        var run = 0
        var runColour: UInt32 = 0
        var steps = 0
        var weighed = 0
        pixels.withUnsafeMutableBufferPointer { p in
            // The pixels at a frame's sides have none on both sides of them, so they are only cut
            for i in 0..<width where p[i] == skip { p[i] = 0 }
            for i in ((height - 1) * width)..<(height * width) where p[i] == skip { p[i] = 0 }
            guard height > 2 else { return }
            for y in 1..<(height - 1) {
                let row = y * width
                let end = row + width - 1
                if p[row] == skip { p[row] = 0 }
                if p[end] == skip { p[end] = 0 }
                var i = row + 1
                while i < end {
                    steps += 1
                    let pixel = p[i]
                    if pixel == skip {
                        // Most of a map is its background, so a run of it is passed with one comparison a pixel
                        repeat {
                            p[i] = 0
                            i += 1
                        } while i < end && p[i] == skip
                        continue
                    }
                    let at = i
                    i += 1
                    if pixel >> 24 != 0xFF { continue }
                    // Within a room, its colour above, below and on both sides, it is solid along the row with no edge
                    // to weigh. Else a row, the two diagonals and a column, each with the one across it
                    if p[at - 1] != pixel || p[at + 1] != pixel || p[at - width] != pixel || p[at + width] != pixel {
                        weighed += 1
                        let along = solid(p, at, along: 1, across: width, background: ground, layout: layout)
                            || solid(p, at, along: width + 1, across: width - 1, background: ground, layout: layout)
                            || solid(p, at, along: width - 1, across: width + 1, background: ground, layout: layout)
                            || solid(p, at, along: width, across: 1, background: ground, layout: layout)
                        if !along { continue }
                    }
                    if pixel != runColour && run > 0 {
                        counts[layout.rgb(runColour), default: 0] += run
                        run = 0
                    }
                    runColour = pixel
                    run += 1
                }
            }
        }
        if run > 0 { counts[layout.rgb(runColour), default: 0] += run }
        let colours = counts.filter { $0.value >= minPixels }.keys.map { Int($0) }.sorted()
        return Scan(ground: Ground(background: background, solid: colours), steps: steps, weighed: weighed)
    }

    /// The alpha to draw the console at behind a map of ground: the text in foreground on background, with around about
    /// the console, each blended over the frame's background, or over background where the frame has none. The most,
    /// up to maxAlpha, at which every solid colour of the frame that has minContrast against the frame's background
    /// keeps it against every colour between those blends; colours of the frame already below it are not weighed, as
    /// no alpha would give it them. 0 with no frame, or where even a hundredth would leave a colour short.
    public static func alpha(ground: Ground?, foreground: Int, background: Int, around: Int? = nil) -> Float {
        guard let ground else { return 0 }
        let around = around ?? background
        let under = ground.background ?? background
        let luminance = MapBehindText.luminance(under)
        // Only the two nearest the background's luminance, one on each side, can lose their contrast first
        var lighter = Double.infinity
        var darker = -Double.infinity
        for colour in ground.solid {
            let l = MapBehindText.luminance(colour)
            if MapBehindText.ratio(l, luminance) < minContrast { continue }
            if l > luminance { lighter = min(lighter, l) } else { darker = max(darker, l) }
        }
        let most = Int((maxAlpha * 100).rounded())
        for hundredths in stride(from: most, through: 1, by: -1) {
            let alpha = Float(hundredths) / 100
            let drawn = [
                under, MapBehindText.blend(under: under, over: foreground, alpha: alpha),
                MapBehindText.blend(under: under, over: background, alpha: alpha),
                MapBehindText.blend(under: under, over: around, alpha: alpha),
            ]
            // Every colour between the blends, channel by channel, has a luminance between these
            let darkest = MapBehindText.luminance(drawn.dropFirst().reduce(drawn[0]) { MapBehindText.channels($0, $1, min) })
            let lightest = MapBehindText.luminance(drawn.dropFirst().reduce(drawn[0]) { MapBehindText.channels($0, $1, max) })
            let lighterKeeps = lighter == .infinity || (lighter > lightest && MapBehindText.ratio(lighter, lightest) >= minContrast)
            let darkerKeeps = darker == -.infinity || (darker < darkest && MapBehindText.ratio(darker, darkest) >= minContrast)
            if lighterKeeps && darkerKeeps { return alpha }
        }
        return 0
    }

    // The commonest colour of the sampled grid's opaque pixels, or nil where at least half are not opaque
    private static func background(_ pixels: [UInt32], width: Int, height: Int, layout: Layout) -> Int? {
        let rows = min(height, MapBehindText.sampleRows)
        let columns = min(width, MapBehindText.sampleColumns)
        var opaque: [UInt32] = []
        opaque.reserveCapacity(rows * columns)
        for r in 0..<rows {
            let row = MapBehindText.sampled(r, count: rows, size: height) * width
            for c in 0..<columns {
                let pixel = pixels[row + MapBehindText.sampled(c, count: columns, size: width)]
                if pixel >> 24 == 0xFF { opaque.append(layout.rgb(pixel)) }
            }
        }
        if 2 * opaque.count <= rows * columns { return nil }
        opaque.sort()
        var best = opaque[0]
        var bestRun = 0
        var start = 0
        for i in 1...opaque.count {
            if i < opaque.count && opaque[i] == opaque[start] { continue }
            if i - start > bestRun {
                bestRun = i - start
                best = opaque[start]
            }
            start = i
        }
        return Int(best)
    }

    // Whether the pixel at i has its colour on both sides along a line, and is not the blend of background, if any,
    // and the pixel on either side across it, all in layout. This runs for every pixel of a frame that is not its
    // background or within a room, so it makes no array
    private static func solid(_ p: UnsafeMutableBufferPointer<UInt32>, _ i: Int, along: Int, across: Int, background: UInt32, layout: Layout) -> Bool {
        let pixel = p[i]
        if p[i - along] != pixel || p[i + along] != pixel { return false }
        return background == noColour
            || (!edge(pixel, beside: p[i - across], background: background, layout: layout)
                && !edge(pixel, beside: p[i + across], background: background, layout: layout))
    }

    // Whether pixel is a blend of background and the opaque beside it, another colour, to within rounding
    private static func edge(_ pixel: UInt32, beside: UInt32, background: UInt32, layout: Layout) -> Bool {
        if beside >> 24 != 0xFF || beside == pixel || beside & 0xFF_FFFF == background { return false }
        // How far along from the background to the colour beside it, by the channel in which they are furthest apart:
        // red's before green's before blue's where they are as far, whichever layout
        var widest = layout.red
        if apart(beside, background, 8) > apart(beside, background, widest) { widest = 8 }
        if apart(beside, background, layout.blue) > apart(beside, background, widest) { widest = layout.blue }
        let share = Double(channel(pixel, widest) - channel(background, widest)) / Double(channel(beside, widest) - channel(background, widest))
        if share < 0 || share > 1 { return false }
        return blended(pixel, beside, background, share, 16) && blended(pixel, beside, background, share, 8)
            && blended(pixel, beside, background, share, 0)
    }

    private static func channel(_ colour: UInt32, _ shift: UInt32) -> Int { Int(colour >> shift & 0xFF) }

    private static func apart(_ a: UInt32, _ b: UInt32, _ shift: UInt32) -> Int { abs(channel(a, shift) - channel(b, shift)) }

    private static func blended(_ pixel: UInt32, _ beside: UInt32, _ background: UInt32, _ share: Double, _ shift: UInt32) -> Bool {
        let from = Double(channel(background, shift))
        return abs(from + share * (Double(channel(beside, shift)) - from) - Double(channel(pixel, shift))) <= rounding
    }
}
