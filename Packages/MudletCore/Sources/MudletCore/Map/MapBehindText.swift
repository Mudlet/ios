import Foundation

/// How strongly the app's map shows behind the main console's text: as strongly as keeps text in the console's default
/// colour readable over the colours the map's frame has; text the game colours is not weighed. Colours are 0xRRGGBB,
/// and the map is blended over the console's background as Android draws it, in sRGB.
///
/// Alphas are Float, as Android's: a blend near a half can round the other way in Double (62 at 0.01 over 12 is 13 in
/// Float, 12 in Double), and the alpha found would differ from Android's by that.
public enum MapBehindText {
    /// The most the map shows, whatever its colours: where a glyph of Mudlet's default text (0xC0C0C0) crosses one of
    /// the exit lines of Mudlet's default map (LightGray, 0xC0C0C0), which Tones leaves out where they are fewer than
    /// outliers, it still keeps WCAG's 3:1 for large text and graphics
    public static let maxAlpha: Float = 0.54

    /// WCAG's least contrast for text, AA
    public static let minContrast = 4.5

    /// The share of a frame's samples, in each channel and at each end, that Tones leaves out
    public static let outliers = 0.01

    // How many rows and columns of a frame are sampled, at most
    static let sampleRows = 128
    static let sampleColumns = 256

    /// A map frame's lightest and darkest colours, each channel on its own, without the lightest and darkest outliers
    /// of each: every colour of the frame bar those few lies between them, channel by channel, so blended over the
    /// background it is no lighter than lightest blended and no darker than darkest. any is any colour at all.
    public struct Tones: Sendable, Hashable {
        public static let any = Tones(lightest: 0xFFFFFF, darkest: 0x000000)

        public var lightest: Int
        public var darkest: Int

        public init(lightest: Int, darkest: Int) {
            self.lightest = lightest
            self.darkest = darkest
        }
    }

    /// The Tones of a frame width by height, from a grid of its pixels: readRow puts row y's 0xAARRGGBB pixels, not
    /// premultiplied, into the array it is given, which is width long. Fully transparent pixels show the background,
    /// so are not counted; others count as opaque, as at less they are nearer the background, which alpha weighs
    /// anyway. Nil where no pixel counts.
    public static func tones(width: Int, height: Int, readRow: (_ y: Int, _ into: inout [UInt32]) -> Void) -> Tones? {
        if width <= 0 || height <= 0 { return nil }
        // Each channel's 256 counts, red's, then green's, then blue's
        var counts = [Int](repeating: 0, count: 3 * 256)
        var row = [UInt32](repeating: 0, count: width)
        let rows = min(height, sampleRows)
        let columns = min(width, sampleColumns)
        var sampled = 0
        for r in 0..<rows {
            readRow(self.sampled(r, count: rows, size: height), &row)
            for c in 0..<columns {
                let pixel = row[self.sampled(c, count: columns, size: width)]
                if pixel >> 24 == 0 { continue }
                counts[Int(pixel >> 16 & 0xFF)] += 1
                counts[256 + Int(pixel >> 8 & 0xFF)] += 1
                counts[512 + Int(pixel & 0xFF)] += 1
                sampled += 1
            }
        }
        if sampled == 0 { return nil }
        let leftOut = Int(Double(sampled) * outliers)
        var lightest = 0
        var darkest = 0
        for channel in 0..<3 {
            let base = channel * 256
            var high = 255
            var above = counts[base + high]
            while high > 0 && above <= leftOut {
                high -= 1
                above += counts[base + high]
            }
            var low = 0
            var below = counts[base + low]
            while low < 255 && below <= leftOut {
                low += 1
                below += counts[base + low]
            }
            let shift = 16 - 8 * channel
            lightest |= high << shift
            darkest |= low << shift
        }
        return Tones(lightest: lightest, darkest: darkest)
    }

    /// The alpha to draw a map of tones at behind text in foreground on background: the most, up to maxAlpha, at which
    /// the text keeps minContrast over every colour between them, or 0 where even the bare background gives it less,
    /// so the map keeps text in foreground readable
    public static func alpha(foreground: Int, background: Int, tones: Tones = .any) -> Float {
        // The background shows where the map is transparent, so it is among the colours weighed
        let lightest = channels(tones.lightest, background, max)
        let darkest = channels(tones.darkest, background, min)
        // In hundredths, down from the most: the colours blended spread from the background's as the alpha grows. The
        // two ends bound every colour between only while the text's luminance is not between them too, which up to
        // maxAlpha it cannot be with both at 4.5:1: that takes ends near black and near white at once
        for hundredths in stride(from: Int((maxAlpha * 100).rounded()), through: 1, by: -1) {
            let alpha = Float(hundredths) / 100
            let light = contrast(foreground, blend(under: background, over: lightest, alpha: alpha))
            let dark = contrast(foreground, blend(under: background, over: darkest, alpha: alpha))
            if min(light, dark) >= minContrast { return alpha }
        }
        return 0
    }

    /// WCAG's contrast ratio of two colours, from 1 to 21
    public static func contrast(_ a: Int, _ b: Int) -> Double {
        ratio(luminance(a), luminance(b))
    }

    /// WCAG's contrast ratio of two relative luminances
    static func ratio(_ la: Double, _ lb: Double) -> Double {
        (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// over drawn at alpha on under, channel by channel in sRGB
    public static func blend(under: Int, over: Int, alpha: Float) -> Int {
        var rgb = 0
        for shift in [16, 8, 0] {
            let channel = Float(under >> shift & 0xFF) * (1 - alpha) + Float(over >> shift & 0xFF) * alpha
            rgb |= min(max(Int(channel.rounded()), 0), 0xFF) << shift
        }
        return rgb
    }

    /// The ith of count samples across size pixels, each in the middle of its share
    static func sampled(_ i: Int, count: Int, size: Int) -> Int {
        (2 * i + 1) * size / (2 * count)
    }

    static func channels(_ a: Int, _ b: Int, _ pick: (Int, Int) -> Int) -> Int {
        var rgb = 0
        for shift in [16, 8, 0] { rgb |= pick(a >> shift & 0xFF, b >> shift & 0xFF) << shift }
        return rgb
    }

    /// WCAG's relative luminance of a 0xRRGGBB colour
    static func luminance(_ rgb: Int) -> Double {
        func linear(_ channel: Int) -> Double {
            let c = Double(channel) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb >> 16 & 0xFF) + 0.7152 * linear(rgb >> 8 & 0xFF) + 0.0722 * linear(rgb & 0xFF)
    }
}
