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
            Extent(width: min(across, LabelStyle.maxLength), height: min(down, LabelStyle.maxLength))
        }
    }

    /// A span's formatting; colours are 0xAARRGGBB, nil for what is inherited from the label.
    public struct Style: Sendable, Hashable {
        public var bold: Bool
        public var italic: Bool
        public var underline: Bool
        public var strike: Bool
        public var color: Int?
        public var background: Int?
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
            color: Int? = nil,
            background: Int? = nil, sizePx: Double, family: String? = nil, href: String? = nil, raise: Double = 0,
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
                if let color = attributes["color"] { style.color = CssColor.named(color) }
                if let face = attributes["face"] {
                    style.family = RichText.trimmed(
                        String(face.split(separator: ",", omittingEmptySubsequences: false).first ?? ""))
                }
                adjusted = attributes["size"].map(fontSize)

            default: break
            }
            if block, let value = attributes["align"], let a = hAlign(value) { align = a }
            if let css = attributes["style"] {
                for declaration in LabelStyle.parseDeclarations(css) {
                    style = styled(style, declaration.property, declaration.value)
                    if block && declaration.property == "text-align", let a = hAlign(declaration.value) { align = a }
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
                    let n = decimalDouble(v)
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
                if !LabelStyle.hasUnreadableHex(value) {
                    style.color = LabelStyle.single(value).flatMap(CssColor.parse) ?? CssColor.invalid
                }

            case "background-color", "background":
                if let color = LabelStyle.single(value).flatMap(CssColor.parse) { style.background = color }

            case "font-size":
                if let size = LabelStyle.fontSize(value) { style.sizePx = size }

            case "font-weight":
                if let weight = LabelStyle.fontWeight(value) { style.bold = weight >= 600 }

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
