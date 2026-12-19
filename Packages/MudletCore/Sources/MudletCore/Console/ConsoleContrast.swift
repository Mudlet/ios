import Foundation

/// The game's colours with iOS's Increase Contrast on: text that reads at less than WCAG's 4.5:1 (AA) against what is
/// under it is moved toward white or black, as little as reaches it, so it keeps its hue as far as it can. With the
/// setting off the game's colours are drawn as they are, as desktop Mudlet draws them (`docs/divergences.md`).
public enum ConsoleContrast {
    /// WCAG's least contrast for text, AA
    public static let minimum = MapBehindText.minContrast

    /// foreground, or the least blend of it toward white or black that has minimum against background. Toward the end
    /// on its own side of the background where that end can reach it, else the other; its alpha is kept.
    public static func raised(_ foreground: ConsoleColor, on background: ConsoleColor, minimum: Double = minimum) -> ConsoleColor {
        let under = background.rgb
        let fg = foreground.rgb
        if MapBehindText.contrast(fg, under) >= minimum { return foreground }
        let lighter = MapBehindText.luminance(fg) >= MapBehindText.luminance(under)
        let ends = lighter ? [0xFFFFFF, 0x000000] : [0x000000, 0xFFFFFF]
        // One of white and black has at least 4.58:1 against any colour, so only a minimum above that finds neither
        guard let end = ends.first(where: { MapBehindText.contrast($0, under) >= minimum }) else {
            let best = ends.max { MapBehindText.contrast($0, under) < MapBehindText.contrast($1, under) } ?? 0
            return ConsoleColor(rgb: best, alpha: foreground.alpha)
        }
        // Along the blend the contrast falls until it passes the background's luminance, then rises: those that reach
        // minimum are a stretch up to the end, so halving finds where it starts
        var low: Float = 0
        var high: Float = 1
        for _ in 0..<16 {
            let mid = (low + high) / 2
            if MapBehindText.contrast(MapBehindText.blend(under: fg, over: end, alpha: mid), under) >= minimum {
                high = mid
            } else {
                low = mid
            }
        }
        return ConsoleColor(rgb: MapBehindText.blend(under: fg, over: end, alpha: high), alpha: foreground.alpha)
    }

    /// The spans with each foreground raised against its own background, drawn over the console's, or the console's
    public static func raised(_ spans: [ConsoleSpan], colors: ConsoleColors) -> [ConsoleSpan] {
        spans.map { span in
            var span = span
            let under = span.background.map {
                ConsoleColor(rgb: MapBehindText.blend(under: colors.background.rgb, over: $0.rgb, alpha: Float($0.alpha)))
            }
            span.foreground = raised(span.foreground, on: under ?? colors.background)
            return span
        }
    }

    /// The console's colours with its own foreground raised against its background
    public static func raised(_ colors: ConsoleColors) -> ConsoleColors {
        ConsoleColors(foreground: raised(colors.foreground, on: colors.background), background: colors.background)
    }
}
