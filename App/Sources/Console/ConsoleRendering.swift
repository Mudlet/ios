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
    /// (`ConsoleContrast`). The search's matches (`ScrollbackSearch.matchedRanges`) are in its colours. face is the
    /// console's font, for its bold and italic faces.
    static func attributed(
        _ text: String, runs: [ColorRun], colors: ConsoleColors, blinkMs: Int64? = nil, stamp: String? = nil,
        matched: [Range<Int>] = [], increasedContrast: Bool = false, face: ConsoleFace? = nil
    ) -> AttributedString {
        joined(
            build(
                text, runs: runs, colors: colors, blinkMs: blinkMs, stamp: stamp, matched: matched, links: nil,
                increasedContrast: increasedContrast, face: face))
    }

    /// The line as attributed draws it, as text whose overlined stretches carry their overline's colour
    /// (`ConsoleOverline`), and bold ones in a font with no bold face how it is made (`ConsoleMadeBold`), for
    /// `ConsoleTextRenderer` to draw, as SwiftUI's text can do neither
    static func text(
        _ text: String, runs: [ColorRun], colors: ConsoleColors, blinkMs: Int64? = nil, stamp: String? = nil,
        matched: [Range<Int>] = [], increasedContrast: Bool = false, face: ConsoleFace? = nil
    ) -> Text {
        let pieces = build(
            text, runs: runs, colors: colors, blinkMs: blinkMs, stamp: stamp, matched: matched, links: nil,
            increasedContrast: increasedContrast, face: face)
        guard pieces.contains(where: \.drawnByRenderer) else { return Text(joined(pieces)) }
        // A custom attribute is set on a Text, not in an AttributedString, so the line is the pieces' texts joined
        return pieces.reduce(Text(verbatim: "")) { line, piece in
            var text = Text(piece.text)
            if let overline = piece.overline { text = text.customAttribute(ConsoleOverline(color: overline)) }
            if let bold = piece.madeBold { text = text.customAttribute(bold) }
            return line + text
        }
    }

    /// The line as attributed lays it out, but invisible and with links: each of links taps through linkURL. Drawn
    /// over the line, it takes the taps on the links and gives VoiceOver the links, as SwiftUI draws a link in the
    /// tint, whatever the colour its run gives it.
    static func linkLayer(
        _ text: String, runs: [ColorRun], colors: ConsoleColors, blinkMs: Int64? = nil, stamp: String? = nil,
        links: [LinkSpan], face: ConsoleFace? = nil
    ) -> AttributedString {
        joined(
            build(
                text, runs: runs, colors: colors, blinkMs: blinkMs, stamp: stamp, matched: [], links: links,
                increasedContrast: false, face: face))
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

    /// A stretch of a line in one style, with its overline's colour where it has one
    private struct Piece {
        let text: AttributedString
        var overline: Color?
        var madeBold: ConsoleMadeBold?

        var drawnByRenderer: Bool { overline != nil || madeBold != nil }
    }

    private static func joined(_ pieces: [Piece]) -> AttributedString {
        pieces.reduce(into: AttributedString()) { $0.append($1.text) }
    }

    private static func build(
        _ text: String, runs: [ColorRun], colors: ConsoleColors, blinkMs: Int64?, stamp: String?,
        matched: [Range<Int>], links: [LinkSpan]?, increasedContrast: Bool, face: ConsoleFace?
    ) -> [Piece] {
        var spans = ConsoleText.spans(runs, length: text.utf16.count, colors: colors, blinkMs: blinkMs)
        var colors = colors
        var stampColor = timeStampColor
        if increasedContrast {
            spans = ConsoleContrast.raised(spans, colors: colors)
            stampColor = Color(ConsoleContrast.raised(timeStampConsoleColor, on: colors.background))
            colors = ConsoleContrast.raised(colors)
        }
        spans = ConsoleText.marked(spans, matched: matched)
        var result: [Piece] = []
        if let stamp {
            var style = AttributeContainer()
            style.foregroundColor = links == nil ? stampColor : Color.clear
            result.append(Piece(text: AttributedString(stamp, attributes: style)))
        }
        let cuts = links?.flatMap { [$0.start, $0.end] } ?? []
        for segment in segments(text, spans: spans, cuts: cuts) {
            var style = style(segment.span, colors, face)
            // The link layer is invisible, its overlines and made bold too
            let overline = links == nil ? segment.span?.overlineColor.map { Color($0) } : nil
            var madeBold: ConsoleMadeBold?
            if links == nil, segment.span?.bold == true, let offset = face?.boldOffset {
                // The renderer's to draw, once, under both drawings of the text
                madeBold = ConsoleMadeBold(offset: offset, background: segment.span?.background.map { Color($0) })
                style[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = nil
            }
            if let links {
                style.foregroundColor = Color.clear
                style[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = nil
                let start = text.utf16.distance(from: text.startIndex, to: segment.range.lowerBound)
                if let link = links.first(where: { $0.start <= start && start < $0.end }) {
                    style.link = linkURL(link.link)
                }
            }
            result.append(
                Piece(
                    text: AttributedString(String(text[segment.range]), attributes: style), overline: overline,
                    madeBold: madeBold))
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
        // By halves, as a search for one letter cuts a long line at each
        func boundary(_ utf16Offset: Int) -> Int {
            var low = 0
            var high = starts.count - 1
            while low < high {
                let middle = (low + high) / 2
                if starts[middle] >= utf16Offset { high = middle } else { low = middle + 1 }
            }
            return low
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

    private static func style(
        _ span: ConsoleSpan?, _ colors: ConsoleColors, _ face: ConsoleFace?
    ) -> AttributeContainer {
        var style = AttributeContainer()
        style.foregroundColor = Color(span?.foreground ?? colors.foreground)
        guard let span else { return style }
        if let background = span.background {
            style.backgroundColor = Color(background)
        }
        if let font = face?.styled(bold: span.bold, italic: span.italic) {
            style.font = font
        } else {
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
    /// Where the search matches it, in UTF-16 units
    var matched: [Range<Int>] = []

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.consoleFace) private var face

    var body: some View {
        if ConsoleText.pulses(runs, blinkText: blinkText, reduceMotion: reduceMotion) {
            ConsolePulse { drawn(blinkMs: $0) }
        } else {
            drawn(blinkMs: nil)
        }
    }

    @ViewBuilder
    private func drawn(blinkMs: Int64?) -> some View {
        let line = ConsoleRendering.text(
            text, runs: runs, colors: colors, blinkMs: blinkMs, stamp: stamp, matched: matched,
            increasedContrast: contrast == .increased, face: face)
        let boldMade = face?.boldOffset != nil
        if runs.contains(where: { $0.attributes.contains(.overline) || boldMade && $0.attributes.contains(.bold) }) {
            line.textRenderer(ConsoleTextRenderer())
        } else {
            line
        }
    }
}

extension View {
    /// Has VoiceOver read none of what the game conceals in the line, which is drawn in the colour behind it: the text
    /// itself, which sighted players see as blank, would be read with the rest
    @ViewBuilder
    func readsConcealedAsBlanks(_ text: String, runs: [ColorRun], stamp: String? = nil) -> some View {
        let read = ConsoleLinks.concealed(text, runs: runs)
        if read == text {
            self
        } else {
            accessibilityLabel(Text(verbatim: (stamp ?? "") + read))
        }
    }
}

/// A blinking line drawn ten times a second, by the milliseconds since 1970, while it is in view: a line out of view
/// that has a view all the same, as the console's newest have, would be drawn for nothing
struct ConsolePulse<Line: View>: View {
    @ViewBuilder let line: (_ blinkMs: Int64) -> Line

    @State private var inView = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !inView)) { context in
            line(Int64(context.date.timeIntervalSince1970 * 1000))
        }
        .onScrollVisibilityChange(threshold: 0.01) { inView = $0 }
    }
}

/// The colour of a stretch of text's overline, for `ConsoleTextRenderer`
struct ConsoleOverline: TextAttribute {
    let color: Color
}

/// Bold text in a font that has no bold face, for `ConsoleTextRenderer`: drawn again offset points beside itself, in
/// the columns it has in the plain face, on background
struct ConsoleMadeBold: TextAttribute {
    let offset: CGFloat
    let background: Color?
}

/// Text with its bold made (`ConsoleMadeBold`) and its overlines (`ConsoleOverline`) drawn over it, as desktop's
/// TTextEdit draws a link's or a block element's by hand (drawCustomDecorations): a line 1 point thick, 1 point below
/// the top of the line of text (`textRect.top() + 1`, a pen 1 pixel wide, Qt's pixels being points on iOS), across
/// each overlined run. Every overline is drawn so, where desktop draws text's other overlines with its font's:
/// SwiftUI's text has no overline.
struct ConsoleTextRenderer: TextRenderer {
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            // The line's top rather than each run's, so a line's overlines are level, as desktop's cells' tops are
            let rows = line.typographicBounds.rect
            if line.contains(where: { $0[ConsoleMadeBold.self] != nil }) {
                for run in line { draw(run, rows: rows, in: context) }
            } else {
                context.draw(line)
            }
            for run in line {
                guard let overline = run[ConsoleOverline.self] else { continue }
                let bounds = run.typographicBounds.rect
                context.fill(
                    Path(CGRect(x: bounds.minX, y: rows.minY + 1, width: bounds.width, height: 1)),
                    with: .color(overline.color))
            }
        }
    }

    private func draw(_ run: Text.Layout.Run, rows: CGRect, in context: GraphicsContext) {
        guard let bold = run[ConsoleMadeBold.self] else {
            context.draw(run)
            return
        }
        if let background = bold.background {
            let bounds = run.typographicBounds.rect
            context.fill(
                Path(CGRect(x: bounds.minX, y: rows.minY, width: bounds.width, height: rows.height)),
                with: .color(background))
        }
        context.draw(run)
        var beside = context
        beside.translateBy(x: bold.offset, y: 0)
        beside.draw(run)
    }
}
