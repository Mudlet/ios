import Foundation

// A label's rich text, apart from its drawing: Android's protocol/RichText.kt. The parser counts its text in UTF-16
// code units, as QString does and as the contract's positions do: the longest entity name it reads, 8, is 8 units.

/// A label's text as the app draws it: Qt's rich text, of which ``parse(_:baseSizePx:)`` reads the tags Geyser and
/// scripts write, `b`, `i`, `u`, `s`, `font`, `span` and any tag's `style`, `br`, `p`, `div`, `center` and `a`, and
/// also `h1` to `h5`, `sub`, `sup`, `img`, `pre` and a table's rows (`tr`), each a line with its cells (`td`, `th`)
/// apart. Any other tag keeps its text without its formatting; one that holds no text to show (`head`, `style`,
/// `script`, `title`) is dropped with it.
public struct RichText: Sendable, Hashable {
    public var blocks: [Block]

    public init(blocks: [Block]) {
        self.blocks = blocks
    }

    /// How a block sits across the label: Qt's alignment flags.
    public enum HAlign: Sendable, Hashable { case left, center, right, justify }

    /// A paragraph: `align` across the label, nil for the label's own.
    public struct Block: Sendable, Hashable {
        public var align: HAlign?
        public var spans: [Span]

        public init(align: HAlign?, spans: [Span]) {
            self.align = align
            self.spans = spans
        }
    }

    public struct Span: Sendable, Hashable {
        public var text: String
        public var style: Style

        public init(text: String, style: Style) {
            self.text = text
            self.style = style
        }

        /// Its text as a screen reader is given it: none for an image, as Mudlet's `TLabelModel` reads a label.
        public var readText: String { style.image == nil ? text : "" }
    }

    /// An `img`: the engine's file at `path`, or the image a `data:` URL holds, its `width` and `height` in Mudlet's
    /// pixels where they are given, a number alone as Qt reads them, rounded to a whole pixel as `QTextImageHandler`
    /// rounds it, and -2 for one that is no number, as Qt keeps it (but -1, Qt's own for a side not given, is nil),
    /// and its `alt` or else its `title`, for a screen reader. Its span's text is Qt's object replacement character.
    public struct Image: Sendable, Hashable {
        public var path: String
        public var widthPx: Double?
        public var heightPx: Double?
        public var alt: String

        public init(path: String, widthPx: Double?, heightPx: Double?, alt: String = "") {
            self.path = path
            self.widthPx = widthPx
            self.heightPx = heightPx
            self.alt = alt
        }

        public struct Extent: Sendable, Hashable {
            public var width: Double
            public var height: Double

            public init(width: Double, height: Double) {
                self.width = width
                self.height = height
            }
        }

        /// Its size in Mudlet's pixels, as Qt's `QTextImageHandler` sizes it, of an image `w` by `h` pixels, or nil
        /// while it has not loaded: both attributes as given, one with the other kept in proportion and rounded,
        /// neither the image's own size; and along a side whose size is negative the image's own, as
        /// `QPainter::drawPixmap()` draws a negative width or height, which draws nothing for a side of 0, so a size
        /// of 0, given or rounded to, hides it but keeps its room along the other side, as Qt's layout does. Nil to
        /// draw nothing: an image that does not load takes room only where both are given and neither is negative.
        /// Each side 4096 at most, a style sheet's longest length, so a script's size is never one the app cannot lay
        /// out.
        public func size(_ w: Int?, _ h: Int?) -> Extent? {
            if let widthPx, let heightPx, widthPx >= 0, heightPx >= 0 { return bounded(widthPx, heightPx) }
            guard let w, let h, w > 0, h > 0 else { return nil }
            let across = widthPx ?? heightPx.map { RichText.qRound($0 * (Double(w) / Double(h))) } ?? Double(w)
            let down = heightPx ?? widthPx.map { RichText.qRound($0 * (Double(h) / Double(w))) } ?? Double(h)
            if across == 0 || down == 0 { return bounded(max(across, 0), max(down, 0)) }
            return bounded(across < 0 ? Double(w) : across, down < 0 ? Double(h) : down)
        }

        /// The bytes of the image a `data:` URL in base64 at `path` holds, as Qt's `qDecodeDataUrl()` reads them, its
        /// percent-escapes decoded first and then past what is not base64; nil for any other path, as for one that is
        /// not base64, which the app does not read.
        public func data() -> Data? {
            let units = Array(path.utf16)
            guard units.count >= 5, RichText.lowercased(units[0..<5]) == Array("data:".utf16) else { return nil }
            let url = RichText.percentDecoded(units[5...])
            guard let comma = url.firstIndex(of: RichText.comma) else { return nil }
            let header = RichText.lowercased(RichText.trimmed(url[..<comma]))
            guard header.count >= 7, Array(header.suffix(7)) == Array(";base64".utf16) else { return nil }
            return RichText.mimeBase64(url[(comma + 1)...])
        }

        private func bounded(_ across: Double, _ down: Double) -> Extent {
            Extent(width: min(across, Css.maxLength), height: min(down, Css.maxLength))
        }
    }

    /// A span's formatting; colours are 0xAARRGGBB, nil for what is inherited from the label.
    public struct Style: Sendable, Hashable {
        public var bold: Bool
        public var italic: Bool
        public var underline: Bool
        public var strike: Bool
        public var color: UInt32?
        public var background: UInt32?
        /// In Mudlet's pixels.
        public var sizePx: Double
        public var family: String?
        /// The link's target, for a span in an `a` with an `href`.
        public var href: String?
        /// How far its baseline is raised, in heights of its font as drawn: in a `sup` a half up and in a `sub` a
        /// sixth down, Qt's `QTextCharFormat::superScriptBaseline()` and `subScriptBaseline()` (50 and 16.67 percent).
        public var raise: Double
        /// The image this span is, for an `img`; never an open element's, and part of `==` so no text joins it.
        public var image: Image?

        public init(
            bold: Bool = false, italic: Bool = false, underline: Bool = false, strike: Bool = false,
            color: UInt32? = nil,
            background: UInt32? = nil, sizePx: Double, family: String? = nil, href: String? = nil, raise: Double = 0,
            image: Image? = nil
        ) {
            self.bold = bold
            self.italic = italic
            self.underline = underline
            self.strike = strike
            self.color = color
            self.background = background
            self.sizePx = sizePx
            self.family = family
            self.href = href
            self.raise = raise
            self.image = image
        }

        /// The size it is drawn at, in Mudlet's pixels: Qt's `QTextEngine` draws sub- and superscripts at 2/3 of
        /// theirs.
        public var drawnSizePx: Double { raise == 0 ? sizePx : sizePx * 2 / 3 }
    }

    /// A link: its text and its target.
    public struct Link: Sendable, Hashable {
        public var text: String
        public var target: String

        public init(text: String, target: String) {
            self.text = text
            self.target = target
        }
    }

    /// The text without its formatting, a line for each block but one of only images, as a screen reader is given
    /// it.
    public var plain: String {
        blocks.map { $0.spans.map(\.readText).joined() }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Its images, in order; their text as drawn, Qt's object replacement character, `plain` leaves out.
    public var images: [Image] { blocks.flatMap { $0.spans.compactMap(\.style.image) } }

    /// The links, in order.
    public var links: [Link] {
        var out: [Link] = []
        for block in blocks {
            var href: String?
            var text = ""
            for span in block.spans + [Span(text: "", style: Style(sizePx: 0))] {
                if span.style.href != href {
                    if let href { out.append(Link(text: RichText.trimmed(text), target: href)) }
                    text = ""
                    href = span.style.href
                }
                text += span.readText
            }
        }
        return out
    }

    /// `html` with text `baseSizePx` Mudlet pixels high where it sets no size.
    public static func parse(_ html: String, baseSizePx: Double) -> RichText {
        var parser = Parser(html: Array(html.utf16), baseSizePx: baseSizePx)
        return parser.parse()
    }

    /// `text` with its character references, `&amp;`, `&#65;` and `&#x41;`, as the characters, as Qt's
    /// `QTextHtmlParser::parseEntity()` reads them: the names Qt knows, in their case, and numbers; one without its
    /// `;` only at `atEnd`, the end of the whole text; anything else as it is.
    public static func decodeEntities(_ text: String, atEnd: Bool = false) -> String {
        string(decodeEntities(Array(text.utf16), atEnd: atEnd))
    }
}

// MARK: - Entities

extension RichText {
    // HTML's font sizes 1 to 7 against the base size, 3, by Qt's factors (QTextFormatPrivate::resolveFont()); Qt's
    // headings h1 to h5 are 6, 5, 4, 3 and 2 of them
    fileprivate static let fontSizeScale: [Double] = [0.7, 0.8, 1, 1.2, 1.5, 2, 2.4]
    fileprivate static let blockTags: Set<String> = [
        "p", "div", "center", "h1", "h2", "h3", "h4", "h5", "h6", "li", "ul", "ol", "tr", "table", "blockquote",
        "pre", "hr", "dl", "dt", "dd", "body", "html",
    ]
    fileprivate static let voidTags: Set<String> = [
        "br", "hr", "img", "meta", "link", "input", "col", "area", "base", "wbr",
    ]
    fileprivate static let hiddenTags: Set<String> = ["head", "style", "script", "title"]

    // Between a row's cells, which Qt draws in a grid, so they read apart
    fileprivate static let cellGap = "    "

    // What Qt's text holds for an image
    fileprivate static let object = "\u{FFFC}"

    // Qt reads &#128; to &#159; as Windows-1252's characters
    private static let windows1252: [UInt16] = [
        0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D,
        0x017D, 0x008F, 0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A,
        0x0153, 0x009D, 0x017E, 0x0178,
    ]

    // The longest name between & and ; that Qt reads
    private static let maxEntity = 8

    // Qt's qRound(): half away from 0, and a size past an Int's one past what a label can draw
    fileprivate static func qRound(_ v: Double) -> Double {
        Double(int32Saturating(v >= 0 ? v + 0.5 : v - 0.5))
    }

    // Kotlin's and Java's conversion of a real number to a 32-bit integer, as Android's reads them: toward 0, the
    // nearest end past the range, and 0 for no number, where Swift's traps
    fileprivate static func int32Saturating(_ v: Double) -> Int32 {
        if v.isNaN { return 0 }
        if v >= Double(Int32.max) { return .max }
        if v <= Double(Int32.min) { return .min }
        return Int32(v.rounded(.towardZero))
    }

    fileprivate static func decodeEntities(_ text: [UInt16], atEnd: Bool) -> [UInt16] {
        guard text.contains(ampersand) else { return text }
        var out: [UInt16] = []
        out.reserveCapacity(text.count)
        var i = 0
        while i < text.count {
            let c = text[i]
            i += 1
            if c != ampersand {
                out.append(c)
                continue
            }
            var end = i
            while end < text.count, end - i < maxEntity, text[end] != semicolon, !isWhitespace(text[end]) { end += 1 }
            let closed = end < text.count && text[end] == semicolon
            if closed || (atEnd && end == text.count), let decoded = entity(text[i..<end]) {
                out += decoded
                i = closed ? end + 1 : end
            } else {
                out.append(c)
            }
        }
        return out
    }

    private static func entity(_ name: ArraySlice<UInt16>) -> [UInt16]? {
        if let named = htmlEntities[string(name)] { return [named] }
        guard name.count >= 2, name.first == hash else { return nil }
        let second = name[name.startIndex + 1]
        let hex = second == ascii("x") || second == ascii("X")
        guard let code = number(string(name.dropFirst(hex ? 2 : 1)), hex: hex) else { return nil }
        switch code {
        case 0x80...0x9F:
            return [windows1252[Int(code) - 0x80]]

        // As QChar::highSurrogate() and lowSurrogate() make them, even past U+10FFFF
        case 0x10000...:
            return [
                UInt16(truncatingIfNeeded: (code >> 10) + 0xD7C0), UInt16(truncatingIfNeeded: (code & 0x3FF) + 0xDC00),
            ]

        default:
            return [UInt16(truncatingIfNeeded: code)]
        }
    }

    // QString::toUInt(): a + before the digits, and for hex a 0x
    private static func number(_ text: String, hex: Bool) -> Int32? {
        var digits = Substring(text)
        if digits.hasPrefix("+") { digits = digits.dropFirst() }
        if hex, digits.lowercased().hasPrefix("0x") { digits = digits.dropFirst(2) }
        if digits.isEmpty || digits.hasPrefix("+") { return nil }
        let body = digits.hasPrefix("-") ? digits.dropFirst() : digits
        guard !body.isEmpty, body.allSatisfy({ $0.isASCII && ($0.isHexDigit && (hex || $0.isNumber)) }) else {
            return nil
        }
        guard let n = Int32(digits, radix: hex ? 16 : 10), n >= 0 else { return nil }
        return n
    }
}

// MARK: - The parser

extension RichText {
    // One element open around the text: its style for the text in it, its alignment if it is a block, whether it or
    // one around it is a heading or a `font size`, whose size Qt gives all in it, whether it is in a table's cell, and
    // whether it is a block that ends the line, as a block in a cell does not
    private struct Open {
        var tag: String
        var style: Style
        var align: HAlign?
        var sized: Bool
        var inCell: Bool
        var breaks: Bool
    }

    // What tagEnd() gives for a tag with a quoted value that has no closing quote
    private static let unclosed = -2

    private struct Parser {
        let html: [UInt16]
        let baseSizePx: Double
        var blocks: [Block] = []
        var spans: [Span] = []
        var open: [Open]
        var hidden = 0

        // The `pre` elements open, so a text's spaces are kept without a walk of `open`
        var pres = 0

        // Where in `open` each table, row and cell open is, innermost last
        var tables: [Int] = []

        // At a block's start, and after a space or a line break, a space is dropped
        var atSpace = true

        // The cells begun in the table row being written
        var cells = 0

        // Right after a `pre`'s start, where Qt drops a line break
        var preStart = false

        // After a paragraph's start or end in a table's cell, which keeps the row a line: a space before the next text
        var spaceBefore = false

        init(html: [UInt16], baseSizePx: Double) {
            self.html = html
            self.baseSizePx = baseSizePx
            open = [
                Open(tag: "", style: Style(sizePx: baseSizePx), align: nil, sized: false, inCell: false, breaks: false)
            ]
        }

        mutating func parse() -> RichText {
            var i = 0
            while i < html.count {
                guard let lt = html[i...].firstIndex(of: RichText.lessThan) else {
                    text(html[i...], atEnd: true)
                    break
                }
                text(html[i..<lt])
                i = tag(lt)
            }
            flush()
            return RichText(blocks: blocks)
        }

        private func starts(_ prefix: String, at index: Int) -> Bool {
            let p = Array(prefix.utf16)
            return index + p.count <= html.count && Array(html[index..<(index + p.count)]) == p
        }

        // The tag at `lt`; returns where the text after it starts
        private mutating func tag(_ lt: Int) -> Int {
            if starts("<!--", at: lt) {
                var i = lt + 4
                while i + 3 <= html.count {
                    if starts("-->", at: i) { return i + 3 }
                    i += 1
                }
                return html.count
            }
            let gt = tagEnd(lt)
            // A quoted value Qt reads to the end of the text, and the rest with it
            if gt == RichText.unclosed { return html.count }
            if gt < 0 {
                // Not a tag: its text as it is
                text(html[lt...])
                return html.count
            }
            let inner = RichText.trimmed(html[(lt + 1)..<gt])
            if inner.first == ascii("!") || inner.first == ascii("?") { return gt + 1 }
            let closing = inner.first == RichText.slash
            var body = closing ? inner.dropFirst() : inner[...]
            if body.last == RichText.slash { body = body.dropLast() }
            body = RichText.trimmed(body)[...]
            let name = RichText.string(body.prefix { !RichText.isWhitespace($0) }).lowercased()
            guard let first = name.utf16.first, RichText.isLetter(first) else {
                text(html[lt...gt])
                return gt + 1
            }
            if closing {
                close(name)
            } else {
                open(
                    name, attributes(Array(body.dropFirst(name.utf16.count))), selfClosing: inner.last == RichText.slash
                )
            }
            return gt + 1
        }

        // The > that ends the tag at `lt`, -1 for none, or `unclosed`: a > in a quoted value is the value's, as Qt
        // reads it
        private func tagEnd(_ lt: Int) -> Int {
            var afterEquals = false
            var i = lt + 1
            while i < html.count {
                let c = html[i]
                if c == RichText.greaterThan {
                    return i
                } else if afterEquals && (c == RichText.doubleQuote || c == RichText.singleQuote) {
                    guard let close = html[(i + 1)...].firstIndex(of: c) else { return RichText.unclosed }
                    i = close
                    afterEquals = false
                } else if c == RichText.equals {
                    afterEquals = true
                } else if !RichText.isWhitespace(c) {
                    afterEquals = false
                }
                i += 1
            }
            return -1
        }

        // Each attribute as Qt's QTextHtmlParser::parseWord() reads its value, in double quotes, in single quotes or
        // unquoted. A value in double quotes or unquoted has its entities decoded; one in single quotes Qt keeps as
        // written. Qt passes over an attribute given an empty value, so it changes nothing, nor one of the same name
        // before it
        private func attributes(_ text: [UInt16]) -> [String: String] {
            // Java's \s, which Android's pattern for them reads
            func isSpace(_ c: UInt16) -> Bool { c == 0x20 || (0x09...0x0D).contains(c) }
            func endsName(_ c: UInt16) -> Bool { isSpace(c) || c == RichText.equals || c == RichText.slash }
            var out: [String: String] = [:]
            var i = 0
            while i < text.count {
                if endsName(text[i]) {
                    i += 1
                    continue
                }
                let nameStart = i
                while i < text.count, !endsName(text[i]) { i += 1 }
                let name = RichText.string(text[nameStart..<i])
                var equals = false
                var written: ArraySlice<UInt16> = []
                var j = i
                while j < text.count, isSpace(text[j]) { j += 1 }
                if j < text.count, text[j] == RichText.equals {
                    equals = true
                    j += 1
                    while j < text.count, isSpace(text[j]) { j += 1 }
                    i = j
                    if j < text.count {
                        let c = text[j]
                        if c == RichText.doubleQuote || c == RichText.singleQuote,
                            let close = text[(j + 1)...].firstIndex(of: c)
                        {
                            written = text[j...close]
                            i = close + 1
                        } else {
                            var k = j
                            while k < text.count, !isSpace(text[k]),
                                ![RichText.lessThan, RichText.greaterThan, RichText.equals].contains(text[k])
                            {
                                k += 1
                            }
                            written = text[j..<k]
                            i = k
                        }
                    }
                }
                let quoted = written.count >= 2 ? written.dropFirst().dropLast() : []
                let value: String
                switch written.first {
                case RichText.doubleQuote: value = RichText.string(RichText.decodeEntities(Array(quoted), atEnd: false))
                case RichText.singleQuote: value = RichText.string(quoted)
                default: value = RichText.string(RichText.decodeEntities(Array(written), atEnd: false))
                }
                if !(equals && value.isEmpty) { out[name.lowercased()] = value }
            }
            return out
        }

        private mutating func open(_ name: String, _ attributes: [String: String], selfClosing: Bool) {
            if RichText.hiddenTags.contains(name) {
                if !selfClosing { hidden += 1 }
                return
            }
            if name == "br" {
                if hidden == 0 { append("\n", current.style) }
                atSpace = true
                return
            }
            let cell = name == "td" || name == "th"
            let grid = name == "tr" || name == "table"
            // A cell ends the cell open in its row, and a row the row open in its table, as Qt's
            // QTextHtmlParser::resolveParent() gives them a row and a table for their parent: looked for among the
            // tables, rows and cells open only, so many cells after many tags left open stay cheap
            if cell || name == "tr" {
                let at = tables.last { cell || (open[$0].tag != "td" && open[$0].tag != "th") }
                if let at {
                    let tag = open[at].tag
                    if cell ? (tag == "td" || tag == "th") : tag == "tr" { closeFrom(at) }
                }
            }
            let block = RichText.blockTags.contains(name)
            // A paragraph in a cell, as Qt's toHtml() writes every cell's, keeps its row a line, but a table in it
            let breaks = block && (!current.inCell || grid)
            if breaks { flush() }
            if block && !breaks { spaceBefore = true }
            if grid { cells = 0 }
            if cell {
                if cells > 0 && hidden == 0 { append(RichText.cellGap, current.style) }
                cells += 1
                atSpace = true
            }
            if name == "img" { return image(attributes) }
            if RichText.voidTags.contains(name) || selfClosing { return }
            let parent = current
            var style = parent.style
            var align = parent.align
            var adjusted: Double?
            switch name {
            case "b", "strong": style.bold = true

            case "i", "em": style.italic = true

            case "u": style.underline = true

            case "s", "strike", "del": style.strike = true

            // A heading is sized against the label's own font, as below
            case "th", "h1", "h2", "h3", "h4", "h5":
                style.bold = true
                if name != "th", let level = name.utf16.last {
                    adjusted = baseSizePx * RichText.fontSizeScale[Int(ascii("6")) - Int(level)]
                }

            case "sup": style.raise = 0.5

            case "sub": style.raise = -1.0 / 6

            case "pre":
                style.family = "monospace"
                preStart = true
                pres += 1

            // An empty href is no link, as in Qt
            case "a":
                if let href = attributes["href"], !href.isEmpty { style.href = href }

            case "center": align = .center

            case "font":
                if let color = attributes["color"] { style.color = Css.named(color) }
                if let face = attributes["face"] {
                    style.family = RichText.trimmed(
                        String(face.split(separator: ",", omittingEmptySubsequences: false).first ?? ""))
                }
                adjusted = attributes["size"].map(fontSize)

            default: break
            }
            if block, let value = attributes["align"], let a = hAlign(value) { align = a }
            if let css = attributes["style"] {
                for (property, value) in Css.parseDeclarations(css) {
                    style = styled(style, property, value)
                    if block && property == "text-align", let a = hAlign(value) { align = a }
                }
            }
            // Qt sizes a heading and a `font size` against the label's own font, and all in them, over a size a style
            // gives: their FontSizeAdjustment, h1 to h5's 3, 2, 1, 0 and -1, QTextFormatPrivate::resolveFont() applies
            // to the document's font, and over any size a format has; h6 Qt leaves as text
            if let size = adjusted ?? (parent.sized ? parent.style.sizePx : nil) { style.sizePx = size }
            if cell || grid { tables.append(open.count) }
            open.append(
                Open(
                    tag: name, style: style, align: align, sized: adjusted != nil || parent.sized,
                    inCell: cell || (parent.inCell && !grid), breaks: breaks))
        }

        private mutating func close(_ name: String) {
            if RichText.hiddenTags.contains(name) {
                hidden = max(hidden - 1, 0)
                return
            }
            // Closes the innermost element of that name, and any left open inside it
            guard let at = open.lastIndex(where: { $0.tag == name }), at > 0 else { return }
            // Qt drops a line break right before a `pre`'s end
            if name == "pre", let last = spans.last, last.text.utf16.last == RichText.newLine {
                spans.removeLast()
                if last.text.utf16.count > 1 {
                    spans.append(Span(text: RichText.string(last.text.utf16.dropLast()), style: last.style))
                }
            }
            // After a cell, as at its start, Qt drops the spaces before the next
            if name == "td" || name == "th" { atSpace = true }
            closeFrom(at)
        }

        // Closes the element open at `at` and any left open inside it
        private mutating func closeFrom(_ at: Int) {
            let closed = open[at...]
            if closed.contains(where: \.breaks) {
                flush()
            } else if closed.contains(where: { RichText.blockTags.contains($0.tag) }) {
                spaceBefore = true
            }
            while open.count > at { if open.removeLast().tag == "pre" { pres -= 1 } }
            while let last = tables.last, last >= at { tables.removeLast() }
        }

        private var current: Open { open[open.count - 1] }

        // An `img` with a `src`, as its own span; Qt takes `qrc:` for its resources and a `file:` URL for its file
        private mutating func image(_ attributes: [String: String]) {
            guard let src = attributes["src"], !src.isEmpty, hidden == 0 else { return }
            var path = src
            if src.hasPrefix("qrc:") {
                path = ":" + src.dropFirst(4)
            } else if src.hasPrefix("file://") {
                path = String(src.dropFirst(7))
            } else if src.hasPrefix("file:/") {
                path = String(src.dropFirst(5))
            }

            // A number alone, as Qt's QString::toDouble() reads one, else -2, as Qt keeps it: "8px", "50%" and "80f" are
            // none to Qt; and -1 is Qt's own for a side not given, as QTextHtmlImporter passes over it
            func length(_ key: String) -> Double? {
                guard let raw = attributes[key] else { return nil }
                let v = RichText.trimmed(raw)
                guard v.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) || "+-.eE".unicodeScalars.contains($0) }),
                    let n = Double(v)
                else { return -2 }
                return n == -1 ? nil : RichText.qRound(n)
            }
            let alt = attributes["alt"] ?? attributes["title"] ?? ""
            separate()
            var style = current.style
            style.image = Image(path: path, widthPx: length("width"), heightPx: length("height"), alt: alt)
            spans.append(Span(text: RichText.object, style: style))
            atSpace = false
            preStart = false
        }

        private mutating func text(_ raw: ArraySlice<UInt16>, atEnd: Bool = false) {
            if raw.isEmpty || hidden > 0 { return }
            let pre = pres > 0
            var text: [UInt16]
            if pre {
                // In a `pre`, spaces and line breaks as written, but the line break right after its start
                text = []
                text.reserveCapacity(raw.count)
                var i = raw.startIndex
                while i < raw.endIndex {
                    if raw[i] == RichText.carriageReturn, i + 1 < raw.endIndex, raw[i + 1] == RichText.newLine {
                        i += 1
                        continue
                    }
                    text.append(raw[i])
                    i += 1
                }
                if preStart, text.first == RichText.newLine { text.removeFirst() }
            } else {
                text = []
                text.reserveCapacity(raw.count)
                for c in raw {
                    let space = c == 0x20 || c == 0x09 || c == 0x0D || c == 0x0A || c == 0x0C
                    if !space {
                        text.append(c)
                    } else if text.last != 0x20 {
                        // A run of spaces and line breaks is one space
                        text.append(0x20)
                    }
                }
            }
            preStart = false
            if (atSpace || spaceBefore) && !pre { text = Array(text.drop { $0 == 0x20 }) }
            if text.isEmpty { return }
            let decoded = RichText.string(RichText.decodeEntities(text, atEnd: atEnd))
            separate()
            append(decoded, current.style)
            atSpace = !pre && decoded.utf16.last == 0x20
        }

        // The space a paragraph's start or end in a cell leaves before what follows it in the row
        private mutating func separate() {
            if spaceBefore, let last = spans.last?.text.utf16.last, !RichText.isWhitespace(last) {
                append(" ", current.style)
            }
            spaceBefore = false
        }

        private mutating func append(_ text: String, _ style: Style) {
            if let last = spans.last, last.style == style {
                spans[spans.count - 1] = Span(text: last.text + text, style: style)
            } else {
                spans.append(Span(text: text, style: style))
            }
        }

        // Ends the block being written, without its trailing spaces but in a `pre`
        private mutating func flush() {
            while let last = spans.last, pres == 0 {
                let trimmed = Array(last.text.utf16.reversed().drop { $0 == 0x20 }.reversed())
                if !trimmed.isEmpty {
                    spans[spans.count - 1] = Span(text: RichText.string(trimmed), style: last.style)
                    break
                }
                spans.removeLast()
            }
            if !spans.isEmpty { blocks.append(Block(align: current.align, spans: spans)) }
            spans.removeAll()
            atSpace = true
            spaceBefore = false
        }

        private func hAlign(_ value: String) -> HAlign? {
            switch RichText.trimmed(value).lowercased() {
            case "left": .left
            case "right": .right
            case "center", "middle": .center
            case "justify": .justify
            default: nil
            }
        }

        // HTML's size, 1 to 7, or from 3 as +1 or -2, as Qt's QTextHtmlParser reads it: a whole number or else 0, so
        // "12px" is 1's size, and from 3 only for a + or - written first
        private func fontSize(_ value: String) -> Double {
            let n = Int32(RichText.trimmed(value)) ?? 0
            let logical = value.hasPrefix("+") || value.hasPrefix("-") ? 3 &+ n : n
            return baseSizePx * RichText.fontSizeScale[Int(min(max(logical, 1), 7)) - 1]
        }

        private func styled(_ style: Style, _ property: String, _ value: String) -> Style {
            var style = style
            switch property {
            // Qt passes over a declaration with a `#` that is not a colour, draws text it reads no colour for black,
            // and leaves the background as it was
            case "color":
                if !Css.hasUnreadableHex(value) { style.color = Css.single(value).flatMap(Css.parse) ?? Css.invalid }

            case "background-color", "background":
                if let color = Css.single(value).flatMap(Css.parse) { style.background = color }

            case "font-size":
                if let size = Css.fontSize(value) { style.sizePx = size }

            case "font-weight":
                if let weight = Css.fontWeight(value) { style.bold = weight >= 600 }

            case "font-style":
                style.italic = ["italic", "oblique"].contains(RichText.trimmed(value).lowercased())

            case "font-family":
                let first = String(value.split(separator: ",", omittingEmptySubsequences: false).first ?? "")
                style.family = String(RichText.trimmed(first).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")))

            case "text-decoration":
                let v = value.lowercased()
                style.underline = v.contains("underline")
                style.strike = v.contains("line-through")

            default: break
            }
            return style
        }
    }
}

// MARK: - Text in UTF-16 units

extension RichText {
    fileprivate static let tab: UInt16 = 0x09
    fileprivate static let newLine: UInt16 = 0x0A
    fileprivate static let carriageReturn: UInt16 = 0x0D
    fileprivate static let doubleQuote = ascii("\"")
    fileprivate static let hash = ascii("#")
    fileprivate static let percent = ascii("%")
    fileprivate static let ampersand = ascii("&")
    fileprivate static let singleQuote = ascii("'")
    fileprivate static let comma = ascii(",")
    fileprivate static let slash = ascii("/")
    fileprivate static let semicolon = ascii(";")
    fileprivate static let lessThan = ascii("<")
    fileprivate static let equals = ascii("=")
    fileprivate static let greaterThan = ascii(">")

    fileprivate static func ascii(_ c: Unicode.Scalar) -> UInt16 { UInt16(c.value) }

    fileprivate static func string<C: Collection<UInt16>>(_ units: C) -> String {
        String(decoding: units, as: UTF16.self)
    }

    // Kotlin's Char.isWhitespace(), which Android's trims and tests: Java's whitespace and its space characters, the
    // no-break spaces among them
    fileprivate static func isWhitespace(_ c: UInt16) -> Bool {
        switch c {
        case 0x09...0x0D, 0x1C...0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: true
        default: false
        }
    }

    // Java's Character.isLetter() of one UTF-16 unit: none of a surrogate pair's halves is one
    fileprivate static func isLetter(_ c: UInt16) -> Bool {
        guard let scalar = Unicode.Scalar(c) else { return false }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
    }

    // Kotlin's String.trim()
    fileprivate static func trimmed<C: BidirectionalCollection<UInt16>>(_ units: C) -> [UInt16] {
        Array(units.drop(while: isWhitespace).reversed().drop(while: isWhitespace).reversed())
    }

    fileprivate static func trimmed(_ text: String) -> String { string(trimmed(text.utf16)) }

    fileprivate static func lowercased<C: Collection<UInt16>>(_ units: C) -> [UInt16] {
        units.map { (0x41...0x5A).contains($0) ? $0 + 0x20 : $0 }
    }

    // As QByteArray::fromPercentEncoding() decodes one, each a byte read as a Latin-1 character: not
    // URLComponents', which decodes UTF-8 and fails on a byte that is not
    fileprivate static func percentDecoded(_ units: ArraySlice<UInt16>) -> [UInt16] {
        func hexValue(_ c: UInt16) -> UInt16? {
            switch c {
            case 0x30...0x39: c - 0x30
            case 0x41...0x46: c - 0x41 + 10
            case 0x61...0x66: c - 0x61 + 10
            default: nil
            }
        }
        var out: [UInt16] = []
        var i = units.startIndex
        while i < units.endIndex {
            if units[i] == percent, i + 2 < units.endIndex, let high = hexValue(units[i + 1]),
                let low = hexValue(units[i + 2])
            {
                out.append(high << 4 | low)
                i += 3
            } else {
                out.append(units[i])
                i += 1
            }
        }
        return out
    }

    // Base64 as Java's MIME decoder reads it, which Android's does: past any character not of base64's alphabet,
    // without its padding or with it, but nil for a last unit of one character or padding out of place. Not
    // Data(base64Encoded:), which takes no base64 without its padding, as Qt does
    fileprivate static func mimeBase64(_ units: ArraySlice<UInt16>) -> Data? {
        func value(_ c: UInt16) -> UInt32? {
            switch c {
            case 0x41...0x5A: UInt32(c - 0x41)
            case 0x61...0x7A: UInt32(c - 0x61 + 26)
            case 0x30...0x39: UInt32(c - 0x30 + 52)
            case ascii("+"): 62
            case ascii("/"): 63
            default: nil
            }
        }
        var out = Data()
        var bits: UInt32 = 0
        var shift = 18
        var i = units.startIndex
        while i < units.endIndex {
            let c = units[i]
            i += 1
            if c == equals {
                if shift == 18 { return nil }
                if shift == 6 {
                    guard i < units.endIndex, units[i] == equals else { return nil }
                    i += 1
                }
                break
            }
            guard let v = value(c) else { continue }
            bits |= v << UInt32(shift)
            shift -= 6
            if shift < 0 {
                out.append(contentsOf: [
                    UInt8(truncatingIfNeeded: bits >> 16), UInt8(truncatingIfNeeded: bits >> 8),
                    UInt8(truncatingIfNeeded: bits),
                ])
                bits = 0
                shift = 18
            }
        }
        switch shift {
        case 6: out.append(UInt8(truncatingIfNeeded: bits >> 16))
        case 0: out.append(contentsOf: [UInt8(truncatingIfNeeded: bits >> 16), UInt8(truncatingIfNeeded: bits >> 8)])
        case 12: return nil
        default: break
        }
        while i < units.endIndex {
            if value(units[i]) != nil { return nil }
            i += 1
        }
        return out
    }
}

// MARK: - A style attribute's values

extension RichText {
    // Mirrors the readers of a style sheet's values in Android's LabelStyle.kt, LabelStyle's and CssColor's, as much
    // of them as a rich text's `style` and `<font color>` take
    enum Css {
        /// Qt's invalid colour, which it draws as black.
        static let invalid: UInt32 = 0xFF00_0000

        /// No length of a sheet's is longer than this, in Mudlet's pixels: past the side of any screen the app has.
        static let maxLength = 4096.0

        /// Mudlet's pixels per point, at the 96 dots per inch Qt takes.
        static let pxPerPt = 96.0 / 72.0

        // Qt's space, and no other: to Qt one of Unicode's other spaces is a character of a name
        private static func isSpace(_ c: UInt16) -> Bool { c == 0x20 || c == 0x09 || isLineEnd(c) }

        // What ends a line to Qt, and so a string with no closing quote
        private static func isLineEnd(_ c: UInt16) -> Bool { c == 0x0A || c == 0x0D || c == 0x0C }

        private static func isHexDigit(_ c: UInt16) -> Bool {
            (0x30...0x39).contains(c) || (0x41...0x46).contains(c) || (0x61...0x66).contains(c)
        }

        private static func isDigit(_ c: UInt16) -> Bool { (0x30...0x39).contains(c) }

        // Qt counts any character from U+0100 up as a name's, a letter or not
        private static func isNameChar(_ c: UInt16) -> Bool {
            (0x61...0x7A).contains(c) || (0x41...0x5A).contains(c) || isDigit(c) || c == ascii("_") || c == ascii("-")
                || c >= 0x100
        }

        // How many characters of `text` from `at` are one of a name's: 2 for an escape, 1 for another, else 0
        private static func nameUnit(_ text: [UInt16], _ at: Int) -> Int {
            if at >= text.count { return 0 }
            if text[at] == ascii("\\") { return escapeLength(text, at) }
            return isNameChar(text[at]) ? 1 : 0
        }

        // An escape is a `\` and any character but a line's end or, as those Qt has read already, a hex digit; Qt's
        // scanner reads nothing after any other `\`
        private static func escapeLength(_ text: [UInt16], _ at: Int) -> Int {
            guard at + 1 < text.count else { return 0 }
            let next = text[at + 1]
            return isLineEnd(next) || next == 0 || isHexDigit(next) ? 0 : 2
        }

        // Where the name that starts at `start` in `text` ends
        private static func nameEnd(_ text: [UInt16], _ start: Int) -> Int {
            var i = start
            while true {
                let unit = nameUnit(text, i)
                if unit == 0 { return i }
                i += unit
            }
        }

        /// Whether `value` has a `#` and a name that is not a colour outside its parentheses and quotes, which stops
        /// Qt reading the value, so that it passes over the whole declaration.
        static func hasUnreadableHex(_ value: String) -> Bool {
            let text = Array(value.utf16)
            var depth = 0
            var quote: UInt16?
            var i = 0
            while i < text.count {
                let c = text[i]
                if let q = quote {
                    if c == ascii("\\") {
                        i += 1
                    } else if c == q {
                        quote = nil
                    }
                } else if c == doubleQuote || c == singleQuote {
                    quote = c
                } else if c == ascii("(") {
                    depth += 1
                } else if c == ascii(")") {
                    depth -= 1
                } else if c == hash && depth == 0 {
                    let end = nameEnd(text, i + 1)
                    if end > i + 1 && parse(string(text[i..<end])) == nil { return true }
                    i = end - 1
                }
                i += 1
            }
            return false
        }

        /// `a: b; c: d`, as a style sheet's block or a rich text's `style` attribute has them.
        static func parseDeclarations(_ block: String) -> [(String, String)] {
            splitTopLevel(block, ascii(";")).compactMap { declaration in
                let units = Array(declaration.utf16)
                guard let colon = units.firstIndex(of: ascii(":")), colon > 0 else { return nil }
                let property = trimmed(units[..<colon])
                var value = trimmed(units[(colon + 1)...])
                let important = Array("!important".utf16)
                if value.count >= important.count, Array(value.suffix(important.count)) == important {
                    value = trimmed(value.dropLast(important.count))
                }
                if property.isEmpty || value.isEmpty { return nil }
                return (string(property).lowercased(), string(value))
            }
        }

        /// A length in Mudlet's pixels: `px` or none, or `pt` at Qt's 96 dots per inch, `maxLength` at most either
        /// way; nil for another unit, or for what is not a length.
        static func length(_ value: String) -> Double? {
            measure(value) { unit in
                switch unit {
                case "", "px": 1
                case "pt": pxPerPt
                default: nil
                }
            }
        }

        /// A `font-size` in Mudlet's pixels as Qt reads one, in a sheet or in a rich text's `style`: in `px`, rounded
        /// to a whole number as Qt 6.8 and later do (6.4.2 ignores one with a fraction), or in `pt` at Qt's 96 dots
        /// per inch. Nil for a number with no unit or another, also with a space before the unit, which Qt takes for
        /// no size, and for a size of 0 or less, which would hide the text: Qt keeps the size it had.
        static func fontSize(_ value: String) -> Double? {
            let size = trimmed(value).lowercased()
            // To Qt a space ends the number, which then has no unit
            if size.utf16.contains(where: RichText.isWhitespace) || !(size.hasSuffix("px") || size.hasSuffix("pt")) {
                return nil
            }
            guard let pixels = length(size) else { return nil }
            let px = size.hasSuffix("px") ? (pixels + 0.5).rounded(.down) : pixels
            return px > 0 ? px : nil
        }

        // The number `value` is, times what `pixels` gives for the unit after it; nil where either has none
        private static func measure(_ value: String, _ pixels: (String) -> Double?) -> Double? {
            let text = Array(trimmed(value).lowercased().utf16)
            // A number, -?(\d+(\.\d+)?|\.\d+), any spaces, then a unit of letters a to z
            var i = 0
            if i < text.count, text[i] == ascii("-") { i += 1 }
            let intStart = i
            while i < text.count, isDigit(text[i]) { i += 1 }
            let hasInt = i > intStart
            if i < text.count, text[i] == ascii("."), i + 1 < text.count, isDigit(text[i + 1]) {
                i += 1
                while i < text.count, isDigit(text[i]) { i += 1 }
            } else if !hasInt {
                return nil
            }
            let number = string(text[..<i])
            while i < text.count, text[i] == 0x20 || (0x09...0x0D).contains(text[i]) { i += 1 }
            let unitStart = i
            while i < text.count, (0x61...0x7A).contains(text[i]) { i += 1 }
            guard i == text.count, let n = Double(number), let scale = pixels(string(text[unitStart...])) else {
                return nil
            }
            // Not multiplied, as a number of hundreds of digits is infinite, and that times 0 is not a number
            return scale == 0 ? 0 : bounded(n * scale)
        }

        private static func bounded(_ n: Double) -> Double? { n.isNaN ? nil : min(max(n, -maxLength), maxLength) }

        /// A CSS `font-weight`: a keyword or a number from 100 to 900.
        static func fontWeight(_ value: String) -> Int? {
            switch trimmed(value).lowercased() {
            case "normal": return 400
            case "bold", "bolder": return 700
            case "lighter": return 300
            case let v:
                guard let n = Int32(v), (1...1000).contains(n) else { return nil }
                return Int(n)
            }
        }

        /// `value` where it is one value, as Qt's declarations of one colour take.
        static func single(_ value: String) -> String? {
            [ascii(" "), comma, slash].allSatisfy { splitTopLevel(value, $0).count == 1 } ? value : nil
        }

        /// `text` split at each `separator` outside parentheses and quotes, the parts trimmed and the empty ones
        /// dropped.
        static func splitTopLevel(_ text: String, _ separator: UInt16) -> [String] {
            topLevelParts(Array(text.utf16), separator).compactMap { part in
                let kept = Array(part.drop(while: isSpace).reversed().drop(while: isSpace).reversed())
                return kept.isEmpty ? nil : string(kept)
            }
        }

        // `text` split at each `separator` outside parentheses and quotes, each part as it is
        private static func topLevelParts(_ text: [UInt16], _ separator: UInt16) -> [ArraySlice<UInt16>] {
            var parts: [ArraySlice<UInt16>] = []
            var depth = 0
            var quote: UInt16?
            var start = 0
            for (i, c) in text.enumerated() {
                if let q = quote {
                    if c == q { quote = nil }
                } else if c == doubleQuote || c == singleQuote {
                    quote = c
                } else if c == ascii("(") {
                    depth += 1
                } else if c == ascii(")") {
                    depth = max(depth - 1, 0)
                } else if depth == 0 && (c == separator || (separator == 0x20 && isSpace(c))) {
                    parts.append(text[start..<i])
                    start = i + 1
                }
            }
            parts.append(text[start...])
            return parts
        }

        /// `value` as Qt's style sheets read a colour (`parseColorValue()`): a name or a string, `#rgb`, `#rrggbb`,
        /// `#aarrggbb` (Qt's order), or `rgb()`, `rgba()`, `hsl()`, `hsla()`, `hsv()` or `hsva()` of numbers and
        /// percentages, the alpha of 1 or less a fraction. A name Qt does not know, or a number out of range, makes
        /// Qt's `invalid` colour. Nil where Qt reads no colour at all: a word of its own such as `none` or `solid`, a
        /// function it does not know or with too few or too many numbers, and `palette()`, the desktop's colours,
        /// which the app does not have.
        static func parse(_ value: String) -> UInt32? {
            let v = trimmed(Array(value.utf16))
            if v.count >= 2, v[0] == doubleQuote || v[0] == singleQuote, v.last == v[0] {
                return named(string(v[1..<(v.count - 1)]))
            }
            if v.first == hash { return hex(v.dropFirst()) }
            if let open = v.firstIndex(of: ascii("(")) {
                return v.last == ascii(")") ? function(string(v[..<open]), v[(open + 1)..<(v.count - 1)]) : nil
            }
            let text = string(v)
            let lower = text.lowercased()
            if lower == "transparent" { return 0 }
            // Qt reads no colour off a number or a length, nor off a word of its own
            if keywords.contains(lower) || leadingNumber(v) { return nil }
            return named(text)
        }

        /// `value` as Qt's `QColor::fromString()` reads it, as `<font color>` does: a name or `#` and digits, else
        /// `invalid`.
        static func named(_ value: String) -> UInt32 {
            let units = Array(value.utf16)
            if units.first == hash { return hex(units.dropFirst()) ?? invalid }
            return names[value.lowercased().replacingOccurrences(of: " ", with: "")] ?? invalid
        }

        // ^[+-]?\.?[0-9]
        private static func leadingNumber(_ v: [UInt16]) -> Bool {
            var i = 0
            if i < v.count, v[i] == ascii("+") || v[i] == ascii("-") { i += 1 }
            if i < v.count, v[i] == ascii(".") { i += 1 }
            return i < v.count && isDigit(v[i])
        }

        private static func hex(_ digits: ArraySlice<UInt16>) -> UInt32? {
            guard digits.allSatisfy(isHexDigit), let n = Int64(string(digits), radix: 16) else { return nil }

            // Each channel's digits, widened to 16 bits as Qt keeps them and then taken to 8
            func channel(_ index: Int, _ width: Int) -> UInt32 {
                let bits = Int64(4 * width)
                let c = n >> (bits * Int64(2 - index)) & ((1 << bits) - 1)
                let wide: Int64 =
                    switch width {
                    case 1: c * 0x1111
                    case 3: (c << 4) | (c >> 8)
                    default: c
                    }
                return UInt32(eight(Int(wide)))
            }
            switch digits.count {
            case 3, 9, 12:
                let width = digits.count / 3
                return 0xFF00_0000 | channel(0, width) << 16 | channel(1, width) << 8 | channel(2, width)
            case 6: return 0xFF00_0000 | UInt32(n)
            case 8: return UInt32(n)
            default: return nil
            }
        }

        private static func function(_ name: String, _ arguments: ArraySlice<UInt16>) -> UInt32? {
            // Qt's names are case-sensitive here, and an `a` is the alpha's
            let kind = String(name.prefix(3))
            let units = Array(name.utf16)
            guard ["rgb", "hsl", "hsv"].contains(kind), units.count <= 4, units.count < 4 || units[3] == ascii("a")
            else { return nil }
            let alpha = units.count == 4
            // Qt's terms and the operators between them: it checks the terms at even places, and only how many there are
            let tokens = argumentTokens(arguments)
            guard tokens.count == (alpha ? 7 : 5) else { return nil }
            var numbers: [Double] = []
            for i in stride(from: 0, to: tokens.count, by: 2) {
                var token = tokens[i]
                let percent = token.last == percent
                if percent { token.removeLast() }
                guard isNumber(token), let number = Double(string(token)) else { return nil }
                numbers.append(percent ? number * ((kind == "rgb" || i != 0 ? 255.0 : 359.0) / 100.0) : number)
            }
            let a = rounded(numbers[0])
            let b = rounded(numbers[1])
            let c = rounded(numbers[2])
            var a8: Int32 = 255
            if numbers.count > 3 {
                let given = numbers[3]
                a8 = rounded(given) <= 1 ? int32Saturating(given * 255.0) : rounded(given)
            }
            guard (0...255).contains(a8) else { return invalid }
            let rgb: UInt32
            if kind == "rgb" {
                guard (0...255).contains(a), (0...255).contains(b), (0...255).contains(c) else { return invalid }
                rgb = UInt32(a) << 16 | UInt32(b) << 8 | UInt32(c)
            } else {
                guard (-1...359).contains(a), (0...255).contains(b), (0...255).contains(c) else { return invalid }
                rgb = hueToRgb(lightness: kind == "hsl", Int(a), Int(b), Int(c))
            }
            return UInt32(a8) << 24 | rgb
        }

        // [,/]|[^,/ \t\n\r\f]+
        private static func argumentTokens(_ text: ArraySlice<UInt16>) -> [[UInt16]] {
            var tokens: [[UInt16]] = []
            var current: [UInt16] = []
            for c in text {
                if c == comma || c == slash || c == 0x20 || c == 0x09 || isLineEnd(c) {
                    if !current.isEmpty { tokens.append(current) }
                    current = []
                    if c == comma || c == slash { tokens.append([c]) }
                } else {
                    current.append(c)
                }
            }
            if !current.isEmpty { tokens.append(current) }
            return tokens
        }

        // The whole of it [+-]?(?:[0-9]+|[0-9]*\.[0-9]+)
        private static func isNumber(_ t: [UInt16]) -> Bool {
            var i = 0
            if i < t.count, t[i] == ascii("+") || t[i] == ascii("-") { i += 1 }
            let rest = t[i...]
            guard !rest.isEmpty else { return false }
            if rest.allSatisfy(isDigit) { return true }
            guard let dot = rest.firstIndex(of: ascii(".")) else { return false }
            let fraction = rest[(dot + 1)...]
            return rest[..<dot].allSatisfy(isDigit) && !fraction.isEmpty && fraction.allSatisfy(isDigit)
        }

        // Qt's conversion of a variant's real number to an integer
        private static func rounded(_ x: Double) -> Int32 { int32Saturating((x + 0.5).rounded(.down)) }

        // A 16-bit channel taken to 8, as Qt's `qt_div_257()`
        private static func eight(_ x: Int) -> Int { (x + 128 - ((x + 128) >> 8)) >> 8 }

        // Qt's `QColor::toRgb()` from hue, saturation and value or lightness, which it keeps in 16 bits and works out
        // in Float, as here so each channel rounds as Qt's does
        private static func hueToRgb(lightness: Bool, _ hue: Int, _ saturation: Int, _ third: Int) -> UInt32 {
            let h16 = hue == -1 ? 0xFFFF : (hue % 360) * 100
            let s16 = saturation * 0x101
            let t16 = third * 0x101
            var channels = [0, 0, 0]
            if s16 == 0 || h16 == 0xFFFF {
                channels = [t16, t16, t16]
            } else if lightness {
                if t16 != 0 {
                    let h: Float = h16 == 36000 ? 0 : Float(h16) / 36000
                    let s = Float(s16) / 65535
                    let l = Float(t16) / 65535
                    let temp2 = l < 0.5 ? l * (1 + s) : l + s - l * s
                    let temp1 = 2 * l - temp2
                    var temp3: [Float] = [h + 1 / 3, h, h - 1 / 3]
                    for i in 0..<3 {
                        if temp3[i] < 0 {
                            temp3[i] += 1
                        } else if temp3[i] > 1 {
                            temp3[i] -= 1
                        }
                        let six = temp3[i] * 6
                        let x: Float
                        if six < 1 {
                            x = temp1 + (temp2 - temp1) * six
                        } else if temp3[i] * 2 < 1 {
                            x = temp2
                        } else if temp3[i] * 3 < 2 {
                            x = temp1 + (temp2 - temp1) * (2 / 3 - temp3[i]) * 6
                        } else {
                            x = temp1
                        }
                        channels[i] = round16(x)
                    }
                }
            } else {
                let h: Float = h16 == 36000 ? 0 : Float(h16) / 6000
                let s = Float(s16) / 65535
                let v = Float(t16) / 65535
                let i = Int(h)
                let f = h - Float(i)
                let p = v * (1 - s)
                let rgb: (Float, Float, Float)
                if i & 1 == 1 {
                    let q = v * (1 - s * f)
                    switch i {
                    case 1: rgb = (q, v, p)
                    case 3: rgb = (p, q, v)
                    default: rgb = (v, p, q)
                    }
                } else {
                    let t = v * (1 - s * (1 - f))
                    switch i {
                    case 0: rgb = (v, t, p)
                    case 2: rgb = (p, v, t)
                    default: rgb = (t, p, v)
                    }
                }
                channels = [round16(rgb.0), round16(rgb.1), round16(rgb.2)]
            }
            return UInt32(eight(channels[0]) << 16 | eight(channels[1]) << 8 | eight(channels[2]))
        }

        private static func round16(_ x: Float) -> Int { Int((x * 65535 + 0.5).rounded(.down)) }

        // Qt's own words for values, which are no colour's names
        private static let keywords = Set(
            ("active alternate-base always auto base bold bottom bright-text button button-text center circle dark dashed "
                + "decimal disabled disc dot-dash dot-dot-dash dotted double groove highlight highlighted-text inset italic "
                + "large left light line-through link link-visited lower-alpha lower-roman lowercase medium mid middle "
                + "midlight native none normal nowrap oblique off on outset overline pre pre-line pre-wrap ridge right "
                + "selected shadow small small-caps solid square sub super text top transparent underline upper-alpha "
                + "upper-roman uppercase wave window window-text x-large xx-large").split(separator: " ").map(
                    String.init))

        private static let names: [String: UInt32] = {
            var names: [String: UInt32] = ["transparent": 0]
            for entry in svgNames.split(separator: " ") {
                let parts = entry.split(separator: ":")
                if let rgb = UInt32(parts[1], radix: 16) { names[String(parts[0])] = 0xFF00_0000 | rgb }
            }
            return names
        }()

        // SVG 1.1's colour keywords, which Qt's QColor takes by name
        private static let svgNames =
            "aliceblue:f0f8ff antiquewhite:faebd7 aqua:00ffff aquamarine:7fffd4 azure:f0ffff beige:f5f5dc bisque:ffe4c4 "
            + "black:000000 blanchedalmond:ffebcd blue:0000ff blueviolet:8a2be2 brown:a52a2a burlywood:deb887 cadetblue:5f9ea0 "
            + "chartreuse:7fff00 chocolate:d2691e coral:ff7f50 cornflowerblue:6495ed cornsilk:fff8dc crimson:dc143c cyan:00ffff "
            + "darkblue:00008b darkcyan:008b8b darkgoldenrod:b8860b darkgray:a9a9a9 darkgreen:006400 darkgrey:a9a9a9 "
            + "darkkhaki:bdb76b darkmagenta:8b008b darkolivegreen:556b2f darkorange:ff8c00 darkorchid:9932cc darkred:8b0000 "
            + "darksalmon:e9967a darkseagreen:8fbc8f darkslateblue:483d8b darkslategray:2f4f4f darkslategrey:2f4f4f "
            + "darkturquoise:00ced1 darkviolet:9400d3 deeppink:ff1493 deepskyblue:00bfff dimgray:696969 dimgrey:696969 "
            + "dodgerblue:1e90ff firebrick:b22222 floralwhite:fffaf0 forestgreen:228b22 fuchsia:ff00ff gainsboro:dcdcdc "
            + "ghostwhite:f8f8ff gold:ffd700 goldenrod:daa520 gray:808080 grey:808080 green:008000 greenyellow:adff2f "
            + "honeydew:f0fff0 hotpink:ff69b4 indianred:cd5c5c indigo:4b0082 ivory:fffff0 khaki:f0e68c lavender:e6e6fa "
            + "lavenderblush:fff0f5 lawngreen:7cfc00 lemonchiffon:fffacd lightblue:add8e6 lightcoral:f08080 lightcyan:e0ffff "
            + "lightgoldenrodyellow:fafad2 lightgray:d3d3d3 lightgreen:90ee90 lightgrey:d3d3d3 lightpink:ffb6c1 "
            + "lightsalmon:ffa07a lightseagreen:20b2aa lightskyblue:87cefa lightslategray:778899 lightslategrey:778899 "
            + "lightsteelblue:b0c4de lightyellow:ffffe0 lime:00ff00 limegreen:32cd32 linen:faf0e6 magenta:ff00ff maroon:800000 "
            + "mediumaquamarine:66cdaa mediumblue:0000cd mediumorchid:ba55d3 mediumpurple:9370db mediumseagreen:3cb371 "
            + "mediumslateblue:7b68ee mediumspringgreen:00fa9a mediumturquoise:48d1cc mediumvioletred:c71585 "
            + "midnightblue:191970 mintcream:f5fffa mistyrose:ffe4e1 moccasin:ffe4b5 navajowhite:ffdead navy:000080 "
            + "oldlace:fdf5e6 olive:808000 olivedrab:6b8e23 orange:ffa500 orangered:ff4500 orchid:da70d6 palegoldenrod:eee8aa "
            + "palegreen:98fb98 paleturquoise:afeeee palevioletred:db7093 papayawhip:ffefd5 peachpuff:ffdab9 peru:cd853f "
            + "pink:ffc0cb plum:dda0dd powderblue:b0e0e6 purple:800080 red:ff0000 rosybrown:bc8f8f royalblue:4169e1 "
            + "saddlebrown:8b4513 salmon:fa8072 sandybrown:f4a460 seagreen:2e8b57 seashell:fff5ee sienna:a0522d silver:c0c0c0 "
            + "skyblue:87ceeb slateblue:6a5acd slategray:708090 slategrey:708090 snow:fffafa springgreen:00ff7f "
            + "steelblue:4682b4 tan:d2b48c teal:008080 thistle:d8bfd8 tomato:ff6347 turquoise:40e0d0 violet:ee82ee "
            + "wheat:f5deb3 white:ffffff whitesmoke:f5f5f5 yellow:ffff00 yellowgreen:9acd32"
    }
}

// MARK: - Named character references

extension RichText {
    // The named character references Qt's rich text reads (`QTextHtmlParser`): HTML 4's, with `AMP`, `GT`, `LT`,
    // `QUOT`, `apos` and `percnt`, and `and` and `or` as Qt has them, U+22A5 and U+22A6, not HTML's U+2227 and
    // U+2228. Read from Qt itself (`QTextDocument::setHtml()`), as a label's link must be read exactly as the engine
    // reads it
    private static let htmlEntities: [String: UInt16] = [
        "Aacute": 0x00C1, "aacute": 0x00E1, "Acirc": 0x00C2, "acirc": 0x00E2, "acute": 0x00B4, "AElig": 0x00C6,
        "aelig": 0x00E6, "Agrave": 0x00C0, "agrave": 0x00E0, "alefsym": 0x2135, "Alpha": 0x0391, "alpha": 0x03B1,
        "AMP": 0x0026, "amp": 0x0026, "and": 0x22A5, "ang": 0x2220, "apos": 0x0027, "Aring": 0x00C5, "aring": 0x00E5,
        "asymp": 0x2248, "Atilde": 0x00C3, "atilde": 0x00E3, "Auml": 0x00C4, "auml": 0x00E4, "bdquo": 0x201E,
        "Beta": 0x0392, "beta": 0x03B2, "brvbar": 0x00A6, "bull": 0x2022, "cap": 0x2229, "Ccedil": 0x00C7,
        "ccedil": 0x00E7, "cedil": 0x00B8, "cent": 0x00A2, "Chi": 0x03A7, "chi": 0x03C7, "circ": 0x02C6,
        "clubs": 0x2663, "cong": 0x2245, "copy": 0x00A9, "crarr": 0x21B5, "cup": 0x222A, "curren": 0x00A4,
        "Dagger": 0x2021, "dagger": 0x2020, "dArr": 0x21D3, "darr": 0x2193, "deg": 0x00B0, "Delta": 0x0394,
        "delta": 0x03B4, "diams": 0x2666, "divide": 0x00F7, "Eacute": 0x00C9, "eacute": 0x00E9, "Ecirc": 0x00CA,
        "ecirc": 0x00EA, "Egrave": 0x00C8, "egrave": 0x00E8, "empty": 0x2205, "emsp": 0x2003, "ensp": 0x2002,
        "Epsilon": 0x0395, "epsilon": 0x03B5, "equiv": 0x2261, "Eta": 0x0397, "eta": 0x03B7, "ETH": 0x00D0,
        "eth": 0x00F0, "Euml": 0x00CB, "euml": 0x00EB, "euro": 0x20AC, "exist": 0x2203, "fnof": 0x0192,
        "forall": 0x2200, "frac12": 0x00BD, "frac14": 0x00BC, "frac34": 0x00BE, "frasl": 0x2044, "Gamma": 0x0393,
        "gamma": 0x03B3, "ge": 0x2265, "GT": 0x003E, "gt": 0x003E, "hArr": 0x21D4, "harr": 0x2194, "hearts": 0x2665,
        "hellip": 0x2026, "Iacute": 0x00CD, "iacute": 0x00ED, "Icirc": 0x00CE, "icirc": 0x00EE, "iexcl": 0x00A1,
        "Igrave": 0x00CC, "igrave": 0x00EC, "image": 0x2111, "infin": 0x221E, "int": 0x222B, "Iota": 0x0399,
        "iota": 0x03B9, "iquest": 0x00BF, "isin": 0x2208, "Iuml": 0x00CF, "iuml": 0x00EF, "Kappa": 0x039A,
        "kappa": 0x03BA, "Lambda": 0x039B, "lambda": 0x03BB, "lang": 0x2329, "laquo": 0x00AB, "lArr": 0x21D0,
        "larr": 0x2190, "lceil": 0x2308, "ldquo": 0x201C, "le": 0x2264, "lfloor": 0x230A, "lowast": 0x2217,
        "loz": 0x25CA, "lrm": 0x200E, "lsaquo": 0x2039, "lsquo": 0x2018, "LT": 0x003C, "lt": 0x003C, "macr": 0x00AF,
        "mdash": 0x2014, "micro": 0x00B5, "middot": 0x00B7, "minus": 0x2212, "Mu": 0x039C, "mu": 0x03BC,
        "nabla": 0x2207, "nbsp": 0x00A0, "ndash": 0x2013, "ne": 0x2260, "ni": 0x220B, "not": 0x00AC, "notin": 0x2209,
        "nsub": 0x2284, "Ntilde": 0x00D1, "ntilde": 0x00F1, "Nu": 0x039D, "nu": 0x03BD, "Oacute": 0x00D3,
        "oacute": 0x00F3, "Ocirc": 0x00D4, "ocirc": 0x00F4, "OElig": 0x0152, "oelig": 0x0153, "Ograve": 0x00D2,
        "ograve": 0x00F2, "oline": 0x203E, "Omega": 0x03A9, "omega": 0x03C9, "Omicron": 0x039F, "omicron": 0x03BF,
        "oplus": 0x2295, "or": 0x22A6, "ordf": 0x00AA, "ordm": 0x00BA, "Oslash": 0x00D8, "oslash": 0x00F8,
        "Otilde": 0x00D5, "otilde": 0x00F5, "otimes": 0x2297, "Ouml": 0x00D6, "ouml": 0x00F6, "para": 0x00B6,
        "part": 0x2202, "percnt": 0x0025, "permil": 0x2030, "perp": 0x22A5, "Phi": 0x03A6, "phi": 0x03C6,
        "Pi": 0x03A0, "pi": 0x03C0, "piv": 0x03D6, "plusmn": 0x00B1, "pound": 0x00A3, "Prime": 0x2033,
        "prime": 0x2032, "prod": 0x220F, "prop": 0x221D, "Psi": 0x03A8, "psi": 0x03C8, "QUOT": 0x0022, "quot": 0x0022,
        "radic": 0x221A, "rang": 0x232A, "raquo": 0x00BB, "rArr": 0x21D2, "rarr": 0x2192, "rceil": 0x2309,
        "rdquo": 0x201D, "real": 0x211C, "reg": 0x00AE, "rfloor": 0x230B, "Rho": 0x03A1, "rho": 0x03C1, "rlm": 0x200F,
        "rsaquo": 0x203A, "rsquo": 0x2019, "sbquo": 0x201A, "Scaron": 0x0160, "scaron": 0x0161, "sdot": 0x22C5,
        "sect": 0x00A7, "shy": 0x00AD, "Sigma": 0x03A3, "sigma": 0x03C3, "sigmaf": 0x03C2, "sim": 0x223C,
        "spades": 0x2660, "sub": 0x2282, "sube": 0x2286, "sum": 0x2211, "sup": 0x2283, "sup1": 0x00B9, "sup2": 0x00B2,
        "sup3": 0x00B3, "supe": 0x2287, "szlig": 0x00DF, "Tau": 0x03A4, "tau": 0x03C4, "there4": 0x2234,
        "Theta": 0x0398, "theta": 0x03B8, "thetasym": 0x03D1, "thinsp": 0x2009, "THORN": 0x00DE, "thorn": 0x00FE,
        "tilde": 0x02DC, "times": 0x00D7, "trade": 0x2122, "Uacute": 0x00DA, "uacute": 0x00FA, "uArr": 0x21D1,
        "uarr": 0x2191, "Ucirc": 0x00DB, "ucirc": 0x00FB, "Ugrave": 0x00D9, "ugrave": 0x00F9, "uml": 0x00A8,
        "upsih": 0x03D2, "Upsilon": 0x03A5, "upsilon": 0x03C5, "Uuml": 0x00DC, "uuml": 0x00FC, "weierp": 0x2118,
        "Xi": 0x039E, "xi": 0x03BE, "Yacute": 0x00DD, "yacute": 0x00FD, "yen": 0x00A5, "Yuml": 0x0178, "yuml": 0x00FF,
        "Zeta": 0x0396, "zeta": 0x03B6, "zwj": 0x200D, "zwnj": 0x200C,
    ]
}
