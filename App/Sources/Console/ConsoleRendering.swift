import MudletCore
import SwiftUI

extension Color {
    init(_ color: ConsoleColor) {
        self.init(
            .sRGB, red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255,
            opacity: color.alpha)
    }
}

/// A console line as SwiftUI text: its runs drawn by MudletCore's ConsoleText, as Android's AnsiText draws them.
enum ConsoleRendering {
    /// A stretch of a line's text between two of its characters' boundaries, in its span's style, or in the console's
    /// own where no span covers it
    struct Segment {
        let range: Range<String.Index>
        let span: ConsoleSpan?
    }

    /// Desktop Mudlet's timestamps' colour, QColor(200, 150, 0), whatever the console's colours
    static let timeStampColor = Color(timeStampConsoleColor)
    private static let timeStampConsoleColor = ConsoleColor(red: 200, green: 150, blue: 0)

    /// The line in its colours, after stamp, the time it came, where timestamps show. With increasedContrast, iOS's
    /// Increase Contrast, text that reads at less than 4.5:1 on what is under it is moved until it does
    /// (`ConsoleContrast`).
    static func attributed(
        _ text: String, runs: [ColorRun], colors: ConsoleColors, blinkMs: Int64? = nil, stamp: String? = nil,
        increasedContrast: Bool = false
    ) -> AttributedString {
        build(
            text, runs: runs, colors: colors, blinkMs: blinkMs, stamp: stamp, links: nil,
            increasedContrast: increasedContrast)
    }

    /// The line as attributed lays it out, but invisible and with links: each of links taps through linkURL. Drawn
    /// over the line, it takes the taps on the links and gives VoiceOver the links, as SwiftUI draws a link in the
    /// tint, whatever the colour its run gives it.
    static func linkLayer(
        _ text: String, runs: [ColorRun], colors: ConsoleColors, blinkMs: Int64? = nil, stamp: String? = nil,
        links: [LinkSpan]
    ) -> AttributedString {
        build(
            text, runs: runs, colors: colors, blinkMs: blinkMs, stamp: stamp, links: links, increasedContrast: false)
    }

    private static let linkScheme = "mudlet-link"

    /// The URL a tap on the link with that id opens, which the console takes for itself
    static func linkURL(_ link: Int) -> URL? {
        URL(string: "\(linkScheme):\(link)")
    }

    /// The link a URL of linkURL names; nil for any other URL
    static func linkID(_ url: URL) -> Int? {
        guard url.scheme == linkScheme else { return nil }
        return Int(url.absoluteString.dropFirst(linkScheme.count + 1))
    }

    private static func build(
        _ text: String, runs: [ColorRun], colors: ConsoleColors, blinkMs: Int64?, stamp: String?, links: [LinkSpan]?,
        increasedContrast: Bool
    ) -> AttributedString {
        var spans = ConsoleText.spans(runs, length: text.utf16.count, colors: colors, blinkMs: blinkMs)
        var colors = colors
        var stampColor = timeStampColor
        if increasedContrast {
            spans = ConsoleContrast.raised(spans, colors: colors)
            stampColor = Color(ConsoleContrast.raised(timeStampConsoleColor, on: colors.background))
            colors = ConsoleContrast.raised(colors)
        }
        var result = AttributedString()
        if let stamp {
            var style = AttributeContainer()
            style.foregroundColor = links == nil ? stampColor : Color.clear
            result.append(AttributedString(stamp, attributes: style))
        }
        let cuts = links?.flatMap { [$0.start, $0.end] } ?? []
        for segment in segments(text, spans: spans, cuts: cuts) {
            var style = style(segment.span, colors)
            if let links {
                style.foregroundColor = Color.clear
                style[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = nil
                let start = text.utf16.distance(from: text.startIndex, to: segment.range.lowerBound)
                if let link = links.first(where: { $0.start <= start && start < $0.end }) {
                    style.link = linkURL(link.link)
                }
            }
            result.append(AttributedString(String(text[segment.range]), attributes: style))
        }
        return result
    }

    /// The text cut where its spans start and end, and at cuts. Spans and cuts count UTF-16 code units, as QString's
    /// do, and a cut inside a character, as in an emoji or before a combining mark, moves to that character's end: the
    /// span that ends there takes it whole, so no character is split between two styles. A later span wins where spans
    /// overlap.
    static func segments(_ text: String, spans: [ConsoleSpan], cuts extra: [Int] = []) -> [Segment] {
        var starts: [Int] = []
        var indices: [String.Index] = []
        var offset = 0
        for index in text.indices {
            starts.append(offset)
            indices.append(index)
            offset += text[index].utf16.count
        }
        starts.append(offset)
        indices.append(text.endIndex)
        func boundary(_ utf16Offset: Int) -> Int {
            starts.firstIndex { $0 >= utf16Offset } ?? starts.count - 1
        }
        let covered = spans.map { boundary($0.start)..<boundary($0.end) }
        var cuts: Set<Int> = [0, starts.count - 1]
        for cut in extra {
            cuts.insert(boundary(cut))
        }
        for range in covered {
            cuts.insert(range.lowerBound)
            cuts.insert(range.upperBound)
        }
        let sorted = cuts.sorted()
        return zip(sorted, sorted.dropFirst()).map { lower, upper in
            let covering = covered.indices.last { covered[$0].lowerBound <= lower && upper <= covered[$0].upperBound }
            return Segment(range: indices[lower]..<indices[upper], span: covering.map { spans[$0] })
        }
    }

    private static func style(_ span: ConsoleSpan?, _ colors: ConsoleColors) -> AttributeContainer {
        var style = AttributeContainer()
        style.foregroundColor = Color(span?.foreground ?? colors.foreground)
        guard let span else { return style }
        if let background = span.background {
            style.backgroundColor = Color(background)
        }
        var intent = InlinePresentationIntent()
        if span.bold {
            intent.insert(.stronglyEmphasized)
        }
        if span.italic {
            intent.insert(.emphasized)
        }
        if !intent.isEmpty {
            style.inlinePresentationIntent = intent
        }
        if span.underline {
            style.underlineStyle = Text.LineStyle.single
        }
        if span.strikeOut {
            style.strikethroughStyle = Text.LineStyle.single
        }
        return style
    }
}

/// A console line in its colours, after stamp where timestamps show, raised to 4.5:1 with Increase Contrast on. One
/// whose runs blink pulses, redrawn ten times a second, while the game's "Blinking text" is on; with it off, or Reduce
/// Motion on, it stays still, its blinking text italic, as desktop Mudlet draws it with blinking off
/// (`ConsoleText.pulses`).
struct ConsoleLineText: View {
    let text: String
    let runs: [ColorRun]
    let colors: ConsoleColors
    let blinkText: Bool
    var stamp: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if ConsoleText.pulses(runs, blinkText: blinkText, reduceMotion: reduceMotion) {
            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                drawn(blinkMs: Int64(context.date.timeIntervalSince1970 * 1000))
            }
        } else {
            drawn(blinkMs: nil)
        }
    }

    private func drawn(blinkMs: Int64?) -> Text {
        Text(
            ConsoleRendering.attributed(
                text, runs: runs, colors: colors, blinkMs: blinkMs, stamp: stamp,
                increasedContrast: contrast == .increased))
    }
}
