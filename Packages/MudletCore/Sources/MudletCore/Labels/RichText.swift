/// A label's text as the app draws it: Qt's rich text, of which parse reads the tags Geyser and scripts write, `b`, `i`,
/// `u`, `s`, `font`, `span` and any tag's `style`, `br`, `p`, `div`, `center` and `a`, and also `h1` to `h5`, `sub`,
/// `sup`, `img`, `pre` and a table's rows (`tr`), each a line with its cells (`td`, `th`) apart. Any other tag keeps its
/// text without its formatting; one that holds no text to show (`head`, `style`, `script`, `title`) is dropped with it.
public struct RichText: Sendable, Hashable {
    public var blocks: [Block]

    public init(blocks: [Block]) {
        self.blocks = blocks
    }

    /// A paragraph: align across the label, nil for the label's own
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

        public init(_ text: String, _ style: Style) {
            self.text = text
            self.style = style
        }

        /// Its text as a screen reader is given it: none for an image, as Mudlet's `TLabelModel` reads a label
        public var readText: String {
            style.image == nil ? text : ""
        }
    }

    /// An `img`: the engine's file at path, or the image a `data:` URL holds, its `width` and `height` in Mudlet's
    /// pixels where they are given, a number alone as Qt reads them, rounded to a whole pixel as `QTextImageHandler`
    /// rounds it, and -2 for one that is no number, as Qt keeps it (but -1, Qt's own for a side not given, is nil), and
    /// its `alt` or else its `title`, for a screen reader. Its span's text is Qt's object replacement character.
    public struct Image: Sendable, Hashable {
        public var path: String
        public var widthPx: Float?
        public var heightPx: Float?
        public var alt: String

        public init(_ path: String, _ widthPx: Float?, _ heightPx: Float?, alt: String = "") {
            self.path = path
            self.widthPx = widthPx
            self.heightPx = heightPx
            self.alt = alt
        }

        /// Its size in Mudlet's pixels, as Qt's `QTextImageHandler` sizes it, of an image w by h pixels, or nil while
        /// it has not loaded: both attributes as given, one with the other kept in proportion and rounded, neither the
        /// image's own size; and along a side whose size is negative the image's own, as `QPainter::drawPixmap()`
        /// draws a negative width or height, which draws nothing for a side of 0, so a size of 0, given or rounded to,
        /// hides it but keeps its room along the other side, as Qt's layout does. Nil to draw nothing: an image that
        /// does not load takes room only where both are given and neither is negative. Each side LabelStyle.maxLength
        /// at most, so a script's size is never one the app cannot lay out.
        public func size(_ w: Int?, _ h: Int?) -> (Float, Float)? {
            if let widthPx, let heightPx, widthPx >= 0, heightPx >= 0 { return bounded(widthPx, heightPx) }
            guard let w, let h, w > 0, h > 0 else { return nil }
            let across = widthPx ?? heightPx.map { qRound(Double($0) * (Double(w) / Double(h))) } ?? Float(w)
            let down = heightPx ?? widthPx.map { qRound(Double($0) * (Double(h) / Double(w))) } ?? Float(h)
            if across == 0 || down == 0 { return bounded(max(across, 0), max(down, 0)) }
            return bounded(across < 0 ? Float(w) : across, down < 0 ? Float(h) : down)
        }

        /// The bytes of the image a `data:` URL in base64 at path holds, as Qt's `qDecodeDataUrl()` reads them, its
        /// percent-escapes decoded first and then past what is not base64; nil for any other path, as for one that is
        /// not base64, which the app does not read.
        public func data() -> [UInt8]? {
            let units = LabelText.units(path)
            guard LabelText.startsWith(units, "data:", ignoreCase: true) else { return nil }
            // As QByteArray::fromPercentEncoding() decodes one: not as a form's, which reads a +, base64's, as a space
            func hex(_ c: UInt16) -> Int { c < 0x80 ? LabelText.digit(c, radix: 16) : -1 }
            var url = Units()
            var i = 5
            while i < units.count {
                if units[i] == u("%"), i + 2 < units.count, hex(units[i + 1]) >= 0, hex(units[i + 2]) >= 0 {
                    url.append(UInt16(hex(units[i + 1]) * 16 + hex(units[i + 2])))
                    i += 3
                } else {
                    url.append(units[i])
                    i += 1
                }
            }
            let comma = LabelText.indexOf(url, u(","))
            guard comma >= 0, LabelText.endsWith(LabelText.trim(Array(url[..<comma])), ";base64", ignoreCase: true) else { return nil }
            return Self.mimeDecoded(Array(url[(comma + 1)...]))
        }

        // Java's MIME base64 decoder, which passes over what is not base64 but not a wrong ending
        private static func mimeDecoded(_ text: Units) -> [UInt8]? {
            func value(_ unit: UInt16) -> Int {
                switch unit {
                case u("A")...u("Z"): Int(unit - u("A"))
                case u("a")...u("z"): Int(unit - u("a")) + 26
                case u("0")...u("9"): Int(unit - u("0")) + 52
                case u("+"): 62
                case u("/"): 63
                case u("="): -2
                default: -1
                }
            }
            var out: [UInt8] = []
            var bits = 0
            var shift = 18
            var i = 0
            while i < text.count {
                let v = value(text[i])
                i += 1
                if v == -2 {
                    if shift == 18 { return nil }
                    if shift == 6 {
                        if i == text.count || text[i] != u("=") { return nil }
                        i += 1
                    }
                    break
                }
                if v < 0 { continue }
                bits |= v << shift
                shift -= 6
                if shift < 0 {
                    out += [UInt8(bits >> 16 & 0xFF), UInt8(bits >> 8 & 0xFF), UInt8(bits & 0xFF)]
                    shift = 18
                    bits = 0
                }
            }
            switch shift {
            case 6: out.append(UInt8(bits >> 16 & 0xFF))
            case 0: out += [UInt8(bits >> 16 & 0xFF), UInt8(bits >> 8 & 0xFF)]
            case 12: return nil
            default: break
            }
            while i < text.count {
                if value(text[i]) >= 0 { return nil }
                i += 1
            }
            return out
        }

        private func bounded(_ across: Float, _ down: Float) -> (Float, Float) {
            (min(across, LabelStyle.maxLength), min(down, LabelStyle.maxLength))
        }
    }

    /// A span's formatting; colours are 0xAARRGGBB, nil for what is inherited from the label
    public struct Style: Sendable, Hashable {
        public var bold: Bool
        public var italic: Bool
        public var underline: Bool
        public var strike: Bool
        public var color: Int?
        public var background: Int?
        /// In Mudlet's pixels
        public var sizePx: Float
        public var family: String?
        /// The link's target, for a span in an `a` with an `href`
        public var href: String?
        /// How far its baseline is raised, in heights of its font as drawn: in a `sup` a half up and in a `sub` a sixth
        /// down, Qt's `QTextCharFormat::superScriptBaseline()` and `subScriptBaseline()` (50 and 16.67 percent)
        public var raise: Float
        /// The image this span is, for an `img`; never an open element's, and part of its equality so no text joins it
        public var image: Image?

        public init(
            bold: Bool = false, italic: Bool = false, underline: Bool = false, strike: Bool = false, color: Int? = nil,
            background: Int? = nil, sizePx: Float, family: String? = nil, href: String? = nil, raise: Float = 0,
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

        /// The size it is drawn at, in Mudlet's pixels: Qt's `QTextEngine` draws sub- and superscripts at 2/3 of theirs
        public var drawnSizePx: Float {
            raise == 0 ? sizePx : sizePx * 2 / 3
        }
    }

    /// A link: its text and its target
    public struct Link: Sendable, Hashable {
        public var text: String
        public var href: String

        public init(_ text: String, _ href: String) {
            self.text = text
            self.href = href
        }
    }

    /// The text without its formatting, a line for each block but one of only images, as a screen reader is given it
    public var plain: String {
        blocks.map { block in block.spans.map(\.readText).joined() }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Its images, in order; their text as drawn, Qt's object replacement character, plain leaves out
    public var images: [Image] {
        blocks.flatMap { block in block.spans.compactMap(\.style.image) }
    }

    /// The links, in order, each its text and its target
    public var links: [Link] {
        var out: [Link] = []
        for block in blocks {
            var href: String?
            var text = ""
            for span in block.spans + [Span("", Style(sizePx: 0))] {
                if span.style.href != href {
                    if let href { out.append(Link(String(units: LabelText.trim(LabelText.units(text))), href)) }
                    text = ""
                    href = span.style.href
                }
                text += span.readText
            }
        }
        return out
    }

    /// html with text baseSizePx Mudlet pixels high where it sets no size
    public static func parse(_ html: String, baseSizePx: Float) -> RichText {
        Parser(LabelText.units(html), baseSizePx).parse()
    }

    // HTML's font sizes 1 to 7 against the base size, 3, by Qt's factors (QTextFormatPrivate::resolveFont()); Qt's
    // headings h1 to h5 are 6, 5, 4, 3 and 2 of them
    static let fontSizeScale: [Float] = [0.7, 0.8, 1, 1.2, 1.5, 2, 2.4]
    static let blockTags: Set<String> = [
        "p", "div", "center", "h1", "h2", "h3", "h4", "h5", "h6", "li", "ul", "ol", "tr", "table", "blockquote",
        "pre", "hr", "dl", "dt", "dd", "body", "html",
    ]
    static let voidTags: Set<String> = ["br", "hr", "img", "meta", "link", "input", "col", "area", "base", "wbr"]
    static let hiddenTags: Set<String> = ["head", "style", "script", "title"]

    // Between a row's cells, which Qt draws in a grid, so they read apart
    static let cellGap = "    "

    // What Qt's text holds for an image
    static let object = "\u{FFFC}"

    // Qt reads &#128; to &#159; as Windows-1252's characters
    static let windows1252: [UInt16] = [
        0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D,
        0x017D, 0x008F, 0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A,
        0x0153, 0x009D, 0x017E, 0x0178,
    ]

    // Qt's qRound(): half away from 0, and a size past an Int's one past what a label can draw
    static func qRound(_ v: Double) -> Float {
        Float(LabelText.toInt32(v >= 0 ? v + 0.5 : v - 0.5))
    }

    // The longest name between & and ; that Qt reads
    static let maxEntity = 8

    /// text with its character references, `&amp;`, `&#65;` and `&#x41;`, as the characters, as Qt's
    /// `QTextHtmlParser::parseEntity()` reads them: the names Qt has, in their case, and numbers; one without its `;`
    /// only at atEnd, the end of the whole text; anything else as it is.
    public static func decodeEntities(_ text: String, atEnd: Bool = false) -> String {
        String(units: decodeEntities(LabelText.units(text), atEnd: atEnd))
    }

    static func decodeEntities(_ text: Units, atEnd: Bool = false) -> Units {
        if !text.contains(u("&")) { return text }
        var out = Units()
        var i = 0
        while i < text.count {
            let c = text[i]
            i += 1
            if c != u("&") {
                out.append(c)
                continue
            }
            var end = i
            while end < text.count && end - i < maxEntity && text[end] != u(";") && !LabelText.isWhitespace(text[end]) { end += 1 }
            let closed = end < text.count && text[end] == u(";")
            let decoded = closed || (atEnd && end == text.count) ? entity(Array(text[i..<end])) : nil
            if let decoded {
                out += decoded
                i = closed ? end + 1 : end
            } else {
                out.append(c)
            }
        }
        return out
    }

    private static func entity(_ name: Units) -> Units? {
        // Only an ASCII name can be one of Qt's, which Swift's == would otherwise match by canonical equivalence
        if name.allSatisfy({ $0 < 0x80 }), let c = htmlEntities[String(units: name)] { return [c] }
        if name.count < 2 || name[0] != u("#") { return nil }
        let hex = name[1] == u("x") || name[1] == u("X")
        guard let code = number(Array(name[(hex ? 2 : 1)...]), hex: hex) else { return nil }
        if (0x80...0x9F).contains(code) { return [windows1252[code - 0x80]] }
        // As QChar::highSurrogate() and lowSurrogate() make them, even past U+10FFFF
        if code >= 0x10000 {
            return [UInt16(truncatingIfNeeded: (code >> 10) + 0xD7C0), UInt16(truncatingIfNeeded: (code & 0x3FF) + 0xDC00)]
        }
        return [UInt16(truncatingIfNeeded: code)]
    }

    // QString::toUInt(): a + before the digits, and for hex a 0x
    private static func number(_ text: Units, hex: Bool) -> Int? {
        var digits = LabelText.removePrefix(text, "+")
        if hex && LabelText.startsWith(digits, "0x", ignoreCase: true) { digits = Array(digits[2...]) }
        if digits.isEmpty || digits.first == u("+") { return nil }
        return LabelText.toInt(digits, radix: hex ? 16 : 10).flatMap { $0 >= 0 ? $0 : nil }
    }
}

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

    private final class Parser {
        private let html: Units
        private let baseSizePx: Float
        private var blocks: [Block] = []
        private var spans: [Span] = []
        private var open: [Open]
        private var hidden = 0

        // The `pre` elements open, so a text's spaces are kept without a walk of open
        private var pres = 0

        // How many of each tag are open, so a closing tag with none open does not walk open
        private var openTags: [String: Int] = [:]

        // Where in open each table, row and cell open is, innermost last
        private var tables: [Int] = []

        // At a block's start, and after a space or a line break, a space is dropped
        private var atSpace = true

        // The cells begun in the table row being written
        private var cells = 0

        // Right after a `pre`'s start, where Qt drops a line break
        private var preStart = false

        // After a paragraph's start or end in a table's cell, which keeps the row a line: a space before the next text
        private var spaceBefore = false

        // What tagEnd() gives for a tag with a quoted value that has no closing quote
        private static let unclosed = -2

        init(_ html: Units, _ baseSizePx: Float) {
            self.html = html
            self.baseSizePx = baseSizePx
            open = [Open(tag: "", style: Style(sizePx: baseSizePx), align: nil, sized: false, inCell: false, breaks: false)]
        }

        func parse() -> RichText {
            var i = 0
            while i < html.count {
                let lt = LabelText.indexOf(html, u("<"), from: i)
                if lt < 0 {
                    text(Array(html[i...]), atEnd: true)
                    break
                }
                text(Array(html[i..<lt]))
                i = tag(lt)
            }
            flush()
            return RichText(blocks: blocks)
        }

        // The tag at lt; returns where the text after it starts
        private func tag(_ lt: Int) -> Int {
            if LabelText.startsWith(html, "<!--", at: lt) {
                let end = LabelText.indexOf(html, "-->", from: lt + 4)
                return end < 0 ? html.count : end + 3
            }
            let gt = tagEnd(lt)
            // A quoted value Qt reads to the end of the text, and the rest with it
            if gt == Self.unclosed { return html.count }
            if gt < 0 {
                // Not a tag: its text as it is
                text(Array(html[lt...]))
                return html.count
            }
            let inner = LabelText.trim(Array(html[(lt + 1)..<gt]))
            if inner.first == u("!") || inner.first == u("?") { return gt + 1 }
            let closing = inner.first == u("/")
            let body = LabelText.trim(LabelText.removeSuffix(LabelText.removePrefix(inner, "/"), "/"))
            let name = LabelText.lowercase(Array(body.prefix { !LabelText.isWhitespace($0) }))
            if name.isEmpty || !LabelText.isLetter(name[0]) {
                text(Array(html[lt...gt]))
                return gt + 1
            }
            let tag = String(units: name)
            if closing {
                close(tag)
            } else {
                // A name its lower case makes longer, as U+0130's is, would otherwise reach past the tag's text
                open(tag, attributes(Array(body[min(name.count, body.count)...])), selfClosing: inner.last == u("/"))
            }
            return gt + 1
        }

        // The > that ends the tag at lt, -1 for none, or unclosed: a > in a quoted value is the value's, as Qt reads it
        private func tagEnd(_ lt: Int) -> Int {
            var afterEquals = false
            var i = lt + 1
            while i < html.count {
                let c = html[i]
                if c == u(">") {
                    return i
                } else if afterEquals && (c == u("\"") || c == u("'")) {
                    i = LabelText.indexOf(html, c, from: i + 1)
                    if i < 0 { return Self.unclosed }
                    afterEquals = false
                } else if c == u("=") {
                    afterEquals = true
                } else if !LabelText.isWhitespace(c) {
                    afterEquals = false
                }
                i += 1
            }
            return -1
        }

        // A value in double quotes or unquoted has its entities decoded; one in single quotes Qt keeps as written. Qt
        // passes over an attribute given an empty value, so it changes nothing, nor one of the same name before it.
        // Each is read as Qt's QTextHtmlParser::parseWord() reads a value, in double quotes, in single quotes or
        // unquoted: `([^\s=/]+)(?:\s*(=)\s*("[^"]*"|'[^']*'|[^\s<>=]+)?)?`, each match in turn
        private func attributes(_ text: Units) -> [String: String] {
            func space(_ c: UInt16) -> Bool { c == u(" ") || (0x09...0x0D).contains(c) }
            func inName(_ c: UInt16) -> Bool { !space(c) && c != u("=") && c != u("/") }
            func skipSpace(_ from: Int) -> Int {
                var i = from
                while i < text.count && space(text[i]) { i += 1 }
                return i
            }
            var attributes: [String: String] = [:]
            var i = 0
            while i < text.count {
                if !inName(text[i]) {
                    i += 1
                    continue
                }
                let nameStart = i
                while i < text.count && inName(text[i]) { i += 1 }
                let name = Array(text[nameStart..<i])
                var equals = false
                var written = Units()
                let afterName = skipSpace(i)
                if afterName < text.count && text[afterName] == u("=") {
                    equals = true
                    i = skipSpace(afterName + 1)
                    let quoted = i < text.count && (text[i] == u("\"") || text[i] == u("'"))
                    let close = quoted ? LabelText.indexOf(text, text[i], from: i + 1) : -1
                    if close >= 0 {
                        written = Array(text[i...close])
                        i = close + 1
                    } else {
                        let start = i
                        while i < text.count && !space(text[i]) && text[i] != u("<") && text[i] != u(">") && text[i] != u("=") { i += 1 }
                        written = Array(text[start..<i])
                    }
                }
                let value: Units = switch written.first {
                case u("\""): decodeEntities(Array(written.dropFirst().dropLast()))
                case u("'"): Array(written.dropFirst().dropLast())
                default: decodeEntities(written)
                }
                if !(equals && value.isEmpty) { attributes[String(units: LabelText.lowercase(name))] = String(units: value) }
            }
            return attributes
        }

        private func open(_ name: String, _ attributes: [String: String], selfClosing: Bool) {
            if hiddenTags.contains(name) {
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
            if cell || name == "tr", let at = tables.last(where: { cell || (open[$0].tag != "td" && open[$0].tag != "th") }) {
                let tag = open[at].tag
                if cell ? tag == "td" || tag == "th" : tag == "tr" { closeFrom(at) }
            }
            let block = blockTags.contains(name)
            // A paragraph in a cell, as Qt's toHtml() writes every cell's, keeps its row a line, but a table in it
            let breaks = block && (!current.inCell || grid)
            if breaks { flush() }
            if block && !breaks { spaceBefore = true }
            if grid { cells = 0 }
            if cell {
                if cells > 0 && hidden == 0 { append(cellGap, current.style) }
                cells += 1
                atSpace = true
            }
            if name == "img" { return image(attributes) }
            if voidTags.contains(name) || selfClosing { return }
            let parent = current
            var style = parent.style
            var align = parent.align
            var adjusted: Float?
            switch name {
            case "b", "strong": style.bold = true
            case "i", "em": style.italic = true
            case "u": style.underline = true
            case "s", "strike", "del": style.strike = true
            // A heading is sized against the label's own font, as below
            case "th", "h1", "h2", "h3", "h4", "h5":
                style.bold = true
                if name != "th" { adjusted = baseSizePx * fontSizeScale[Int(u("6")) - Int(Array(name.utf16)[1])] }
            case "sup": style.raise = 0.5
            case "sub": style.raise = -1 / 6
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
                    style.family = String(units: LabelText.trim(LabelText.split(LabelText.units(face), u(",")).first ?? []))
                }
                adjusted = attributes["size"].map(fontSize)
            default: break
            }
            if block, let value = attributes["align"], let h = hAlign(value) { align = h }
            if let css = attributes["style"] {
                for declaration in LabelStyle.parseDeclarations(css) {
                    style = styled(style, declaration.property, LabelText.units(declaration.value))
                    if block && declaration.property == "text-align", let h = hAlign(declaration.value) { align = h }
                }
            }
            // Qt sizes a heading and a `font size` against the label's own font, and all in them, over a size a style
            // gives: their FontSizeAdjustment, h1 to h5's 3, 2, 1, 0 and -1, QTextFormatPrivate::resolveFont() applies
            // to the document's font, and over any size a format has; h6 Qt leaves as text
            if let size = adjusted ?? (parent.sized ? parent.style.sizePx : nil) { style.sizePx = size }
            if cell || grid { tables.append(open.count) }
            openTags[name, default: 0] += 1
            open.append(Open(tag: name, style: style, align: align, sized: adjusted != nil || parent.sized, inCell: cell || (parent.inCell && !grid), breaks: breaks))
        }

        private func close(_ name: String) {
            if hiddenTags.contains(name) {
                hidden = max(hidden - 1, 0)
                return
            }
            // Closes the innermost element of that name, and any left open inside it
            guard openTags[name, default: 0] > 0, let at = open.lastIndex(where: { $0.tag == name }) else { return }
            // Qt drops a line break right before a `pre`'s end
            if name == "pre", let last = spans.last, last.text.utf16.last == u("\n") {
                spans.removeLast()
                if last.text.utf16.count > 1 { spans.append(Span(String(units: last.text.utf16.dropLast()), last.style)) }
            }
            // After a cell, as at its start, Qt drops the spaces before the next
            if name == "td" || name == "th" { atSpace = true }
            closeFrom(at)
        }

        // Closes the element open at at and any left open inside it
        private func closeFrom(_ at: Int) {
            // Not by a slice of open kept to the end, which would make each removal below copy the rest of open
            if open[at...].contains(where: \.breaks) {
                flush()
            } else if open[at...].contains(where: { blockTags.contains($0.tag) }) {
                spaceBefore = true
            }
            for element in open[at...] {
                openTags[element.tag, default: 0] -= 1
                if element.tag == "pre" { pres -= 1 }
            }
            open.removeSubrange(at...)
            while let last = tables.last, last >= at { tables.removeLast() }
        }

        private var current: Open {
            open[open.count - 1]
        }

        // An `img` with a `src`, as its own span; Qt takes `qrc:` for its resources and a `file:` URL for its file
        private func image(_ attributes: [String: String]) {
            guard let src = attributes["src"], !src.isEmpty, hidden == 0 else { return }
            let units = LabelText.units(src)
            let path = if LabelText.startsWith(units, "qrc:") {
                ":" + String(units: units[4...])
            } else if LabelText.startsWith(units, "file://") {
                String(units: units[7...])
            } else if LabelText.startsWith(units, "file:/") {
                String(units: units[5...])
            } else {
                src
            }

            // A number alone, as Qt's QString::toDouble() reads one, else -2, as Qt keeps it: "8px", "50%" and "80f" are
            // none to Qt; and -1 is Qt's own for a side not given, as QTextHtmlImporter passes over it
            func length(_ key: String) -> Float? {
                guard let value = attributes[key] else { return nil }
                let v = LabelText.trim(LabelText.units(value))
                let numeric = v.allSatisfy { LabelText.isDigit($0) || [u("+"), u("-"), u("."), u("e"), u("E")].contains($0) }
                guard numeric, let n = LabelText.toDouble(v) else { return -2 }
                return n == -1 ? nil : qRound(n)
            }
            let alt = attributes["alt"] ?? attributes["title"] ?? ""
            separate()
            var style = current.style
            style.image = Image(path, length("width"), length("height"), alt: alt)
            spans.append(Span(object, style))
            atSpace = false
            preStart = false
        }

        private func text(_ raw: Units, atEnd: Bool = false) {
            if raw.isEmpty || hidden > 0 { return }
            let pre = pres > 0
            // In a `pre`, spaces and line breaks as written, but the line break right after its start
            var text: Units
            if pre {
                text = Self.crlfJoined(raw)
                if preStart && text.first == u("\n") { text.removeFirst() }
            } else {
                text = Self.whitespaceCollapsed(raw)
            }
            preStart = false
            if (atSpace || spaceBefore) && !pre { text = LabelText.trimStart(text) { $0 == u(" ") } }
            if text.isEmpty { return }
            text = decodeEntities(text, atEnd: atEnd)
            separate()
            append(String(units: text), current.style)
            atSpace = !pre && text.last == u(" ")
        }

        // `\r\n` as `\n`
        private static func crlfJoined(_ s: Units) -> Units {
            var out = Units()
            out.reserveCapacity(s.count)
            var i = 0
            while i < s.count {
                if s[i] == u("\r") && i + 1 < s.count && s[i + 1] == u("\n") {
                    out.append(u("\n"))
                    i += 2
                } else {
                    out.append(s[i])
                    i += 1
                }
            }
            return out
        }

        // Each run of HTML's spaces, `[ \t\r\n\f]+`, as one space
        private static func whitespaceCollapsed(_ s: Units) -> Units {
            var out = Units()
            out.reserveCapacity(s.count)
            var inRun = false
            for c in s {
                if c == u(" ") || c == u("\t") || c == u("\r") || c == u("\n") || c == 0x0C {
                    if !inRun { out.append(u(" ")) }
                    inRun = true
                } else {
                    out.append(c)
                    inRun = false
                }
            }
            return out
        }

        // The space a paragraph's start or end in a cell leaves before what follows it in the row
        private func separate() {
            if spaceBefore, let last = spans.last?.text.utf16.last, !LabelText.isWhitespace(last) { append(" ", current.style) }
            spaceBefore = false
        }

        private func append(_ text: String, _ style: Style) {
            // In place: a new span of the two would copy the text so far each time
            if spans.last?.style == style {
                spans[spans.count - 1].text += text
            } else {
                spans.append(Span(text, style))
            }
        }

        // Ends the block being written, without its trailing spaces but in a `pre`
        private func flush() {
            while let last = spans.last, pres == 0 {
                let trimmed = LabelText.trimEnd(LabelText.units(last.text)) { $0 == u(" ") }
                if !trimmed.isEmpty {
                    spans[spans.count - 1] = Span(String(units: trimmed), last.style)
                    break
                }
                spans.removeLast()
            }
            if !spans.isEmpty { blocks.append(Block(align: current.align, spans: spans)) }
            spans = []
            atSpace = true
            spaceBefore = false
        }

        private func hAlign(_ value: String) -> HAlign? {
            switch String(units: LabelText.lowercase(LabelText.trim(LabelText.units(value)))) {
            case "left": .left
            case "right": .right
            case "center", "middle": .center
            case "justify": .justify
            default: nil
            }
        }

        // HTML's size, 1 to 7, or from 3 as +1 or -2, as Qt's QTextHtmlParser reads it: a whole number or else 0, so
        // "12px" is 1's size, and from 3 only for a + or - written first
        private func fontSize(_ value: String) -> Float {
            let units = LabelText.units(value)
            let n = Int32(LabelText.toInt(LabelText.trim(units)) ?? 0)
            // In Int's 32 bits, as Kotlin adds them
            let logical = units.first == u("+") || units.first == u("-") ? 3 &+ n : n
            return baseSizePx * fontSizeScale[Int(min(max(logical, 1), 7)) - 1]
        }

        private func styled(_ style: Style, _ property: String, _ value: Units) -> Style {
            var style = style
            switch property {
            // Qt passes over a declaration with a `#` that is not a colour, draws text it reads no colour for black,
            // and leaves the background as it was
            case "color":
                if !LabelStyle.hasUnreadableHex(value) { style.color = LabelStyle.single(value).flatMap { CssColor.parse($0) } ?? CssColor.invalid }
            case "background-color", "background":
                if let colour = LabelStyle.single(value).flatMap({ CssColor.parse($0) }) { style.background = colour }
            case "font-size":
                if let size = LabelStyle.fontSize(value) { style.sizePx = size }
            case "font-weight":
                if let weight = LabelStyle.fontWeight(value) { style.bold = weight >= 600 }
            case "font-style":
                style.italic = ["italic", "oblique"].contains(String(units: LabelText.lowercase(LabelText.trim(value))))
            case "font-family":
                let first = LabelText.split(value, u(",")).first ?? []
                style.family = String(units: LabelText.trim(LabelText.trim(first), { $0 == u("\"") || $0 == u("'") }))
            case "text-decoration":
                let lower = LabelText.lowercase(value)
                style.underline = LabelText.contains(lower, "underline")
                style.strike = LabelText.contains(lower, "line-through")
            default: break
            }
            return style
        }
    }
}
