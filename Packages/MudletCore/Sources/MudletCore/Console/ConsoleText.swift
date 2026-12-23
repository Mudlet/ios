import Foundation

/// A colour as the console draws it, with its alpha from 0 to 1
public struct ConsoleColor: Sendable, Hashable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8
    public var alpha: Double

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// From 0xRRGGBB
    public init(rgb: Int, alpha: Double = 1) {
        self.init(red: UInt8((rgb >> 16) & 0xFF), green: UInt8((rgb >> 8) & 0xFF), blue: UInt8(rgb & 0xFF), alpha: alpha)
    }

    public var rgb: Int { Int(red) << 16 | Int(green) << 8 | Int(blue) }

    /// HSL lightness, 0 to 255, rounded, as Qt's QColor::lightness() is on either side of 128, where desktop's reverse
    /// rule divides: a full colour, as 0xFF0000, is 128
    public var lightness: Int { (Int(max(red, green, blue)) + Int(min(red, green, blue)) + 1) / 2 }

    public static let transparent = ConsoleColor(red: 0, green: 0, blue: 0, alpha: 0)
}

/// The console's colours where a run sets none (its -1): status `consoleColors`, or the defaults, light grey on black
public struct ConsoleColors: Sendable, Hashable {
    public static let defaultForeground = ConsoleColor(rgb: 0xC0C0C0)
    public static let defaultBackground = ConsoleColor(rgb: 0x000000)

    public var foreground: ConsoleColor
    public var background: ConsoleColor

    public init(foreground: ConsoleColor = defaultForeground, background: ConsoleColor = defaultBackground) {
        self.foreground = foreground
        self.background = background
    }

    /// Status `consoleColors`, `<fg> <bg>` each `#rrggbb`; the defaults when it is missing or malformed
    public static func of(_ status: String?) -> ConsoleColors {
        guard let status else { return ConsoleColors() }
        let parts = status.split(separator: " ", omittingEmptySubsequences: false)
        func color(_ part: Substring) -> ConsoleColor? {
            let hex = part.dropFirst()
            guard part.first == "#", hex.count == 6, hex.allSatisfy(\.isHexDigit), let rgb = Int(hex, radix: 16) else { return nil }
            return ConsoleColor(rgb: rgb)
        }
        guard parts.count == 2, let fg = color(parts[0]), let bg = color(parts[1]) else { return ConsoleColors() }
        return ConsoleColors(foreground: fg, background: bg)
    }
}

/// A stretch of a line in one style, as the console draws it: UTF-16 offsets into the line's text, as ColorRun's
public struct ConsoleSpan: Sendable, Hashable {
    public var start: Int
    public var end: Int
    public var foreground: ConsoleColor
    /// None for the console's own
    public var background: ConsoleColor?
    public var bold: Bool
    public var italic: Bool
    public var underline: Bool
    public var strikeOut: Bool
    /// A line along the top in the foreground, as desktop's TTextEdit draws it: with the font's overline, or by hand a
    /// pixel below the cell's top for a link or a block element
    public var overline: Bool

    public init(start: Int, end: Int, foreground: ConsoleColor, background: ConsoleColor? = nil, bold: Bool = false, italic: Bool = false, underline: Bool = false, strikeOut: Bool = false, overline: Bool = false) {
        self.start = start
        self.end = end
        self.foreground = foreground
        self.background = background
        self.bold = bold
        self.italic = italic
        self.underline = underline
        self.strikeOut = strikeOut
        self.overline = overline
    }

    /// The colour of the span's overline, nil where it has none: its foreground as drawn, after reverse, a pulse,
    /// concealing and any `ConsoleContrast.raised`, as desktop's drawCustomDecorations is given
    /// paintGraphemeForeground's effectiveFgColor
    public var overlineColor: ConsoleColor? { overline ? foreground : nil }
}

/// How the console draws a line's runs (Android's ui/AnsiText.kt), for the app to turn into attributed text
public enum ConsoleText {
    // ANSI black is lifted to dark grey so it stays readable on the black console
    static let ansi: [ConsoleColor] = [
        0x5C5C5C, 0xCD0000, 0x00CD00, 0xCDCD00, 0x2060EE, 0xCD00CD, 0x00CDCD, 0xE5E5E5,
        0x7F7F7F, 0xFF0000, 0x00FF00, 0xFFFF00, 0x5C5CFF, 0xFF00FF, 0x00FFFF, 0xFFFFFF,
    ].map { ConsoleColor(rgb: $0) }

    /// The app's own lines in the console, as a reconnect's, are drawn in amber
    public static let markerColor = ConsoleColor(rgb: 0xFFB000)

    /// A match of the search, as desktop's TTextEdit draws one: black on yellow
    public static let matchForeground = ConsoleColor(rgb: 0x000000)
    public static let matchBackground = ConsoleColor(rgb: 0xFFFF00)

    /// The spans with those of matched (`ScrollbackSearch.matchedRanges`) after them, which are drawn over them: each
    /// stretch in the search's colours, and otherwise in the style it had
    public static func marked(_ spans: [ConsoleSpan], matched: [Range<Int>]) -> [ConsoleSpan] {
        spans
            + matched.flatMap { match in
                let edges = spans.flatMap { [$0.start, $0.end] }.filter { match.lowerBound < $0 && $0 < match.upperBound }
                let cuts = Set(edges + [match.lowerBound, match.upperBound]).sorted()
                return zip(cuts, cuts.dropFirst()).map { start, end in
                    // The one drawn there, a later span being over an earlier one
                    let under = spans.last { $0.start <= start && end <= $0.end }
                    var span = under ?? ConsoleSpan(start: start, end: end, foreground: matchForeground)
                    span.start = start
                    span.end = end
                    span.foreground = matchForeground
                    span.background = matchBackground
                    return span
                }
            }
    }

    /// ANSI colour code, 0 to 255, as the console draws it: the first 16 as above, then xterm's 6x6x6 cube and its
    /// greys, as Mudlet's Host::getAnsiColor() makes them
    public static func ansiColor(_ code: Int) -> ConsoleColor {
        switch code {
        case 0...15:
            return ansi[code]
        case 16...231:
            func level(_ step: Int) -> UInt8 { step == 0 ? 0 : UInt8((step - 1) * 40 + 95) }
            let cube = code - 16
            return ConsoleColor(red: level(cube / 36), green: level(cube / 6 % 6), blue: level(cube % 6))
        default:
            let grey = UInt8((min(max(code, 232), 255) - 232) * 10 + 8)
            return ConsoleColor(red: grey, green: grey, blue: grey)
        }
    }

    /// A run's fg or bg: the palette's for 0-15, an exact colour with ColorRun.rgbFlag, none for the default
    static func runColor(_ code: Int) -> ConsoleColor? {
        if (0...15).contains(code) { return ansi[code] }
        if code >= ColorRun.rgbFlag { return ConsoleColor(rgb: code & 0xFFFFFF) }
        return nil
    }

    /// Whether any of the runs blinks, slowly or fast
    public static func blinks(_ runs: [ColorRun]) -> Bool {
        runs.contains { !$0.attributes.isDisjoint(with: [.blink, .fastBlink]) }
    }

    /// Whether a line of runs pulses as it is drawn: it blinks, the game's "Blinking text" (`AppSetting.blinkText`) is
    /// on, and the player has not asked iOS to reduce motion. Otherwise its blinking text is drawn still, in italics, as
    /// desktop Mudlet draws it with blinking off (`spans` with no blinkMs).
    public static func pulses(_ runs: [ColorRun], blinkText: Bool, reduceMotion: Bool) -> Bool {
        blinkText && !reduceMotion && blinks(runs)
    }

    /// How opaque blinking text is ms into its pulse, as desktop Mudlet's computeBlinkPulseOpacity(): from 1 down to
    /// 0.4 and back, over two seconds, or one when fast
    public static func blinkOpacity(_ ms: Int64, fast: Bool) -> Double {
        let period: Int64 = fast ? 1000 : 2000
        let phase = Double(ms % period) / Double(period)
        return 0.7 + 0.3 * cos(2 * Double.pi * phase)
    }

    /// The spans a line of text length long draws its runs as (Android's docs/protocol.md, "Runs"), on colors where
    /// they set none. Blinking runs pulse, blinkMs into their pulse; with no blinkMs they are italic, as desktop Mudlet
    /// draws them with blinking text off. Text outside every run is the console's foreground.
    public static func spans(_ runs: [ColorRun], length: Int, colors: ConsoleColors = ConsoleColors(), blinkMs: Int64? = nil) -> [ConsoleSpan] {
        runs.compactMap { run in
            let start = max(0, min(run.start, length))
            // Saturating, as the engine's start and length could sum past Int, which traps
            let (sum, overflow) = run.start.addingReportingOverflow(run.length)
            let end = overflow ? (run.length > 0 ? length : 0) : min(sum, length)
            guard start < end else { return nil }
            let attributes = run.attributes
            var fg = runColor(run.fg) ?? colors.foreground
            var bg = runColor(run.bg)
            // Text in the console's own background colour, as black on the default black, would not show
            if bg == nil && fg == colors.background { fg = ansi[0] }
            // As desktop's TTextEdit::resolveRunColors: reversed text in its background's colour keeps its colour, on
            // white, or black where that colour is light. A run with no background of its own, in the console's background
            // colour, was lifted above, so it no longer matches and is swapped instead: black on the black console
            // reversed is black on the grey, where desktop's is on white
            if attributes.contains(.reverse) {
                let background = bg ?? colors.background
                if fg == background {
                    bg = background.lightness < 128 ? ConsoleColor(rgb: 0xFFFFFF) : ConsoleColor(rgb: 0x000000)
                } else {
                    // Opaque, as desktop makes it, since a script can make the console's background translucent
                    var swapped = background
                    swapped.alpha = 1
                    bg = fg
                    fg = swapped
                }
            }
            if attributes.contains(.concealed) { fg = bg ?? .transparent }
            let blink = !attributes.isDisjoint(with: [.blink, .fastBlink])
            if blink, let blinkMs {
                fg.alpha *= blinkOpacity(blinkMs, fast: attributes.contains(.fastBlink))
            }
            return ConsoleSpan(
                start: start, end: end, foreground: fg, background: bg,
                bold: attributes.contains(.bold),
                italic: attributes.contains(.italic) || (blink && blinkMs == nil),
                underline: attributes.contains(.underline),
                strikeOut: attributes.contains(.strikeOut),
                overline: attributes.contains(.overline)
            )
        }
    }
}
