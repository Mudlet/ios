import Foundation

/// A colour as the colour dialog's square and hue bar pick it: `hue` in degrees from 0 to 360, `saturation` and
/// `brightness` from 0 to 1.
public struct Hsb: Sendable, Hashable {
    public var hue: Float
    public var saturation: Float
    public var brightness: Float

    public init(hue: Float, saturation: Float, brightness: Float) {
        self.hue = hue
        self.saturation = saturation
        self.brightness = brightness
    }

    /// How many steps VoiceOver's adjustments of the square take from none to full: 5% each.
    public static let steps = 20

    /// As 0xRRGGBB, each channel the nearest of 0 to 255.
    public func toRgb() -> Int {
        let chroma = brightness * saturation
        let sector = Self.floorMod(hue, 360) / 60
        let x = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (Float, Float, Float) =
            switch Self.int(sector) {
            case 0: (chroma, x, 0)
            case 1: (x, chroma, 0)
            case 2: (0, chroma, x)
            case 3: (0, x, chroma)
            case 4: (x, 0, chroma)
            default: (chroma, 0, x)
            }
        let m = brightness - chroma
        func channel(_ c: Float) -> Int { min(max(Self.int(((c + m) * 255).rounded()), 0), 255) }
        return channel(r) << 16 | channel(g) << 8 | channel(b)
    }

    /// `by` steps of VoiceOver's adjustments of the square, each to the next multiple of a step.
    public func stepSaturation(by: Int) -> Hsb {
        Hsb(hue: hue, saturation: Self.stepped(saturation, by: by), brightness: brightness)
    }

    public func stepBrightness(by: Int) -> Hsb {
        Hsb(hue: hue, saturation: saturation, brightness: Self.stepped(brightness, by: by))
    }

    // A value a quarter of a step or less from a multiple counts as on it, so a step never moves too little to hear
    private static func stepped(_ fraction: Float, by: Int) -> Float {
        let scaled = fraction * Float(steps)
        let from = by > 0 ? (scaled + 0.25).rounded(.down) : (scaled - 0.25).rounded(.up)
        return Float(min(max(int(from + Float(by)), 0), steps)) / Float(steps)
    }

    // As Kotlin's toInt, 0 for NaN and the nearest Int past either end, where Swift's Int(_:) traps: a drag across a
    // bar laid out with no width gives NaN or infinity
    private static func int(_ value: Float) -> Int {
        if value.isNaN { return 0 }
        if value >= Float(Int.max) { return .max }
        if value <= Float(Int.min) { return .min }
        return Int(value)
    }

    private static func floorMod(_ value: Float, _ modulus: Float) -> Float {
        let remainder = value.truncatingRemainder(dividingBy: modulus)
        return remainder < 0 ? remainder + modulus : remainder
    }

    /// `rgb`'s. A grey has no hue, and black no saturation either, so those stay `previous`'s, and the square's and
    /// hue bar's thumbs stay where the player left them.
    public static func of(_ rgb: Int, previous: Hsb? = nil) -> Hsb {
        let r = Float(rgb >> 16 & 0xFF) / 255
        let g = Float(rgb >> 8 & 0xFF) / 255
        let b = Float(rgb & 0xFF) / 255
        let maxChannel = max(r, g, b)
        let delta = maxChannel - min(r, g, b)
        let hue: Float =
            if delta == 0 {
                previous?.hue ?? 0
            } else if maxChannel == r {
                60 * floorMod((g - b) / delta, 6)
            } else if maxChannel == g {
                60 * ((b - r) / delta + 2)
            } else {
                60 * ((r - g) / delta + 4)
            }
        let saturation = maxChannel == 0 ? previous?.saturation ?? 0 : delta / maxChannel
        return Hsb(hue: hue, saturation: saturation, brightness: maxChannel)
    }
}

/// The colour dialog's choices besides its square and hue bar.
public enum ColourPicking {
    /// The colours the dialog offers to tap: `palette`, after `mudlets` where it is none of them.
    public static func quickPicks(palette: [Int], mudlets: Int) -> [Int] {
        palette.contains(mudlets) ? palette : [mudlets] + palette
    }

    /// Whether a mark drawn on `rgb` reads better black than white: whichever has the higher contrast, as WCAG
    /// reckons it.
    public static func darkMarkReads(_ rgb: Int) -> Bool {
        let luminance = MapBehindText.luminance(rgb)
        return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05)
    }
}
