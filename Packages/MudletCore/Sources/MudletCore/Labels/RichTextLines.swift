/// A label's text as its lines are drawn, each unwrapped as a QLabel draws it: its spans between its images, each with
/// its link
extension RichText {
    /// A line: a block's text up to a line break (`br`, or a new line in `pre`), aligned as its block is
    public struct Line: Sendable, Hashable {
        public var align: HAlign?
        public var pieces: [Piece]

        public init(align: HAlign?, pieces: [Piece]) {
            self.align = align
            self.pieces = pieces
        }

        /// Whether an image is in it
        public var hasImage: Bool {
            pieces.contains { if case .image = $0 { true } else { false } }
        }
    }

    /// A piece of a line: its spans up to an image, or an image; each with its link's place in `hrefs`, nil for none.
    /// An empty line is one span of no text, in the style of the break that ends it, for the height of its font.
    public enum Piece: Sendable, Hashable {
        case text([LinkedSpan])
        case image(Image, link: Int?)
    }

    public struct LinkedSpan: Sendable, Hashable {
        public var span: Span
        public var link: Int?

        public init(_ span: Span, link: Int?) {
            self.span = span
            self.link = link
        }
    }

    /// Each span's link target, in order, once for each span of a link: a script's href need not be a valid URL, so
    /// the app finds the one tapped by its place here
    public var hrefs: [String] {
        blocks.flatMap { $0.spans.compactMap(\.style.href) }
    }

    /// Its lines, in order: an image linked as its text is, as a QLabel follows a click on either
    public var lines: [Line] {
        var next = 0
        var out: [Line] = []
        for block in blocks {
            var pieces: [Piece] = []
            var run: [LinkedSpan] = []
            func endLine(_ style: Style) {
                if !run.isEmpty { pieces.append(.text(run)) }
                if pieces.isEmpty { pieces = [.text([LinkedSpan(Span("", style), link: nil)])] }
                out.append(Line(align: block.align, pieces: pieces))
                pieces = []
                run = []
            }
            for span in block.spans {
                var link: Int?
                if span.style.href != nil {
                    link = next
                    next += 1
                }
                if let image = span.style.image {
                    if !run.isEmpty { pieces.append(.text(run)) }
                    run = []
                    pieces.append(.image(image, link: link))
                    continue
                }
                // By Character, "\r\n" is one, which is no "\n"
                let parts = span.text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
                for (index, part) in parts.enumerated() {
                    if index > 0 { endLine(span.style) }
                    if !part.isEmpty { run.append(LinkedSpan(Span(String(part), span.style), link: link)) }
                }
            }
            // A break at the end leaves an empty line after it, as in Qt's QTextDocument
            endLine(block.spans.last?.style ?? Style(sizePx: 0))
        }
        return out
    }
}
