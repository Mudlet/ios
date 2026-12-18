import Foundation

// The Qt style sheets Mudlet's labels, text boxes and command lines carry, as the app draws them: Android's
// protocol/LabelStyle.kt. The scanner works on Unicode scalars, not Characters, as Qt reads a sheet one code unit at a
// time and a Character joins a mark to what is before it.

/// How a label's text sits in it across: Qt's alignment flags, from `qproperty-alignment` or `align`
public enum HAlign: Sendable, Hashable {
    case left, center, right, justify
}

/// How a label's text sits in it down
public enum VAlign: Sendable, Hashable {
    case top, center, bottom
}

/// What fills a label's background: one colour, or a linear gradient across its box. Colours are 0xAARRGGBB.
public enum LabelFill: Sendable, Hashable {
    case solid(Int)
    case gradient(Gradient)

    /// From (`x1`, `y1`) to (`x2`, `y2`), in fractions of the box
    public struct Gradient: Sendable, Hashable {
        public var x1: Double
        public var y1: Double
        public var x2: Double
        public var y2: Double
        public var stops: [Stop]

        public init(x1: Double, y1: Double, x2: Double, y2: Double, stops: [Stop]) {
            self.x1 = x1
            self.y1 = y1
            self.x2 = x2
            self.y2 = y2
            self.stops = stops
        }
    }

    /// A gradient's colour at a position from 0 to 1
    public struct Stop: Sendable, Hashable {
        public var position: Double
        public var argb: Int

        public init(position: Double, argb: Int) {
            self.position = position
            self.argb = argb
        }
    }
}

/// Four lengths in Mudlet's pixels, as CSS gives `padding` and `margin`
public struct Edges: Sendable, Hashable {
    public var top: Double
    public var right: Double
    public var bottom: Double
    public var left: Double

    public init(top: Double, right: Double, bottom: Double, left: Double) {
        self.top = top
        self.right = right
        self.bottom = bottom
        self.left = left
    }

    public static let zero = Edges(top: 0, right: 0, bottom: 0, left: 0)
}

/// What the app draws of a label's style sheet: the subset of Qt's style sheets for a `QLabel` that Geyser and scripts
/// write, made by `parse`. Lengths are in Mudlet's pixels, colours 0xAARRGGBB; nil is what the sheet did not set.
public struct LabelStyle: Sendable, Hashable {
    public var background: LabelFill?
    public var color: Int?
    public var borderWidth: Double
    /// Qt draws a border only with a style; any but `none` is drawn solid
    public var borderStyled: Bool
    /// Nil where the sheet names none, which the app draws in the text's colour and Qt black (docs/divergences.md).
    /// One named that Qt reads no colour off, such as `none`, it draws in the sheet's `color`, and without one not at
    /// all, as `of` reads it.
    public var borderColor: Int?
    public var borderRadius: Double
    public var padding: Edges
    public var margin: Edges
    public var fontSizePx: Double?
    /// From 100 to 900; 400 is normal, 700 bold
    public var fontWeight: Int?
    public var italic: Bool?
    public var fontFamily: String?
    public var hAlign: HAlign?
    public var vAlign: VAlign?
    /// The file `border-image` stretches over the box
    public var borderImage: String?
    /// The file `background-image` tiles the box with, at its own size
    public var backgroundImage: String?
    /// Whether the border's top edge still has the style Qt calls native, the widget's own: no sheet gave it another
    public var nativeBorder: Bool
    /// Whether the sheet sets a radius, of 0 too, and not one below it
    public var rounded: Bool
    /// Whether the sheet has an `image`, which the app does not draw
    public var image: Bool

    public init(
        background: LabelFill? = nil, color: Int? = nil, borderWidth: Double = 0, borderStyled: Bool = false,
        borderColor: Int? = nil, borderRadius: Double = 0, padding: Edges = .zero, margin: Edges = .zero,
        fontSizePx: Double? = nil, fontWeight: Int? = nil, italic: Bool? = nil, fontFamily: String? = nil,
        hAlign: HAlign? = nil, vAlign: VAlign? = nil, borderImage: String? = nil, backgroundImage: String? = nil,
        nativeBorder: Bool = true, rounded: Bool = false, image: Bool = false
    ) {
        self.background = background
        self.color = color
        self.borderWidth = borderWidth
        self.borderStyled = borderStyled
        self.borderColor = borderColor
        self.borderRadius = borderRadius
        self.padding = padding
        self.margin = margin
        self.fontSizePx = fontSizePx
        self.fontWeight = fontWeight
        self.italic = italic
        self.fontFamily = fontFamily
        self.hAlign = hAlign
        self.vAlign = vAlign
        self.borderImage = borderImage
        self.backgroundImage = backgroundImage
        self.nativeBorder = nativeBorder
        self.rounded = rounded
        self.image = image
    }

    /// One declaration of a sheet: its lower-case property and its value
    public struct Declaration: Sendable, Hashable {
        public var property: String
        public var value: String

        public init(_ property: String, _ value: String) {
            self.property = property
            self.value = value
        }
    }

    /// The width of the border drawn: none without a style, nor where the widget keeps its `nativeFrame`, which Qt
    /// leaves no room for and draws no other edge of without a background (docs/divergences.md)
    public var drawnBorderWidth: Double { borderStyled && !nativeFrame ? borderWidth : 0 }

    /// Whether the widget keeps its native frame, as Qt's `hasNativeBorder()` has it with a radius: no style for the
    /// border's top edge but `native`, no radius, and no `border-image`. A button draws its desktop frame then, and a
    /// label or a bar, which have none, draw no border.
    public var nativeFrame: Bool { nativeBorder && !rounded && borderImage == nil }

    /// Whether the sheet draws the label's box itself, as Qt counts it for a `QLabel` (its `hasDrawable()`): with a
    /// background, an image, or a border that is not the native frame. The desktop fills a label with the colour
    /// `setBackgroundColor()` gave it only where its sheet does not.
    public var drawsBox: Bool { background != nil || backgroundImage != nil || image || !nativeFrame }

    /// This sheet with its `background` and `color` as a pair, for a widget that draws them over the opaque `under`:
    /// where it sets only one, the other is white or black, whichever contrasts more with it, not the widget's own,
    /// which could be as dark or as light. A background is judged as drawn, at its alpha over `under`. A colour of
    /// alpha 0 (`transparent`), background or text, draws nothing, so it counts as not set, in every case: text over
    /// a transparent background gets the background its colour would get alone, as on the desktop what shows through
    /// is whatever is under the widget, for which `under` only stands in; a background with transparent text gets the
    /// text that contrasts with it; and transparent text with no background is left out, for the widget's own colour.
    /// The desktop draws such text as nothing; here it is not hidden, so that a line keeps what is typed in it seen.
    public func paired(under: Int) -> LabelStyle {
        func contrasting(_ rgb: Int) -> Int { Self.whiteOn(Float(Self.luminance(rgb))) ? 0xFFFF_FFFF : 0xFF00_0000 }
        let text = color.flatMap { $0 >> 24 != 0 ? $0 : nil }
        let fill = background.map(Self.colour(of:)).flatMap { $0 >> 24 != 0 ? $0 : nil }
        var style = self
        if let text, fill == nil {
            style.background = .solid(contrasting(text))
        } else if text == nil, let fill {
            style.color = contrasting(Self.blend(under: under, over: fill, alpha: Float(fill >> 24) / 255))
        } else {
            style.color = text
        }
        return style
    }

    /// Whether the scroll thumb, or text, on a colour of this relative luminance is white rather than black: the one
    /// that contrasts more, white when they tie, as the desktop's `TConsole::updateScrollBarStyle()` picks. The two
    /// contrast equally at 0.1791, where 1.05 / (l + 0.05) is (l + 0.05) / 0.05. Android's ScrollThumb.whiteOn.
    private static func whiteOn(_ luminance: Float) -> Bool { luminance <= 0.1791 }

    // WCAG's relative luminance of a 0xRRGGBB colour: Android's MapBehindText.luminance
    private static func luminance(_ rgb: Int) -> Double {
        func linear(_ channel: Int) -> Double {
            let c = Double(channel) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb >> 16 & 0xFF) + 0.7152 * linear(rgb >> 8 & 0xFF) + 0.0722 * linear(rgb & 0xFF)
    }

    // `over` drawn at `alpha` on `under`, channel by channel in sRGB: Android's MapBehindText.blend, in its Float
    private static func blend(under: Int, over: Int, alpha: Float) -> Int {
        var rgb = 0
        for shift in [16, 8, 0] {
            let channel = Float(under >> shift & 0xFF) * (1 - alpha) + Float(over >> shift & 0xFF) * alpha
            rgb |= min(max(roundToInt(channel), 0), 0xFF) << shift
        }
        return rgb
    }
}

// MARK: - Reading a sheet

extension LabelStyle {
    /// The label's own `sheet`: its bare declarations and those of the rules that name a `TLabel` by one of its
    /// classes or by `*`, each over those Qt ranks under it (`declarations`). A rule with any other selector, a state
    /// or a sub-control is skipped, as is a declaration the app does not draw. With `selectors` `textBoxSelectors` or
    /// `commandLineSelectors`, a text box's or a command line's sheet, the same way.
    public static func parse(_ sheet: String, selectors: Set<String> = labelSelectors) -> LabelStyle {
        of(declarations(sheet, selectors: selectors))
    }

    /// `declarations`, each over those before it, over `start`. A border colour they name that Qt reads no colour off
    /// is drawn in the `color` the result ends with, and `start`'s border colour is taken as it is, so the declarations
    /// Qt cascades together, a bar's and its button's, go in one call, not one call's result as another's `start`.
    public static func of(_ declarations: [Declaration], start: LabelStyle = LabelStyle()) -> LabelStyle {
        // Whether the border's colour was last named as one Qt reads no colour off. Qt then draws it in the `color`
        // the sheet ends with, which may come after it
        var unread = false
        var style = start
        for declaration in declarations {
            style = with(style, declaration.property, declaration.value)
            switch declaration.property {
            case "border-color": unread = style.borderColor == nil
            case "border": unread = style.borderColor == nil && borderParts(scalars(declaration.value)).colour != nil
            default: break
            }
        }
        if unread { style.borderColor = style.color ?? 0 }
        return style
    }

    /// Whether `value` has a `#` and a name that is not a colour outside its parentheses and quotes, which stops Qt
    /// reading the value, so that it passes over the whole declaration
    static func hasUnreadableHex(_ value: String) -> Bool { hasUnreadableHex(scalars(value)) }

    private static func hasUnreadableHex(_ value: Scalars) -> Bool {
        var depth = 0
        var quote: Unicode.Scalar?
        var i = 0
        while i < value.count {
            let c = value[i]
            if let q = quote {
                if c == "\\" {
                    i += 1
                } else if c == q {
                    quote = nil
                }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == "(" {
                depth += 1
            } else if c == ")" {
                depth -= 1
            } else if c == "#" && depth == 0 {
                let end = nameEnd(value, i + 1)
                if end > i + 1 && CssColor.parse(string(value, i, end)) == nil { return true }
                i = end - 1
            }
            i += 1
        }
        return false
    }

    /// The declarations of `sheet` that apply to a label, or `selectors`' widget, each its lower-case property and its
    /// value, in the order Qt ranks them, so each overrides those before it: a rule with more pseudo-states and classes
    /// (`.QPushButton`) after one with fewer, then one naming a type after one for `*`, and in order where they tie. A
    /// rule with pseudo-states applies where the widget is in each one named (`:checked`) and not in each one negated
    /// (`:!checked`), by `states`, the states it is or is not in by name; one naming a state not in `states` is
    /// skipped.
    ///
    /// The sheet is read as Qt reads a widget's: as rules, up to the first thing in it that is not one, and where there
    /// is such a thing, once more as the block of a `*` rule, which is how bare declarations apply. So a sheet of rules
    /// loses what follows them, and one that starts with bare declarations its rules.
    public static func declarations(
        _ sheet: String, selectors: Set<String> = labelSelectors, states: [String: Bool] = [:]
    ) -> [Declaration] {
        var rules: [Rule] = []
        // Scanned apart, as an unclosed comment keeps the last character of what is scanned: here the closing brace
        let read = readRules(scanned(scalars(sheet)), &rules) || readRules(scanned(scalars("* {\(sheet)}")), &rules)
        // Rules Qt could read neither way it never puts in order, and of two that rank the same the first then wins
        let ordered = read ? rules : Array(rules.reversed())
        let ranked = ordered.enumerated().compactMap { index, rule in
            rule.selectors.compactMap { specificity($0, selectors, states) }.max().map {
                (rank: $0, index: index, rule: rule)
            }
        }
        // Sorted by rank and then by place, as two of the same rank keep their order and Swift's sort is not promised to
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.flatMap(\.rule.declarations)
    }

    private struct Rule {
        var selectors: [String]
        var declarations: [Declaration]
    }

    /// `text` as Qt's parser gets it from its scanner, which reads nothing after a character outside a string that
    /// starts none of its tokens, such as a `?`, an `&` or an accented letter of Latin-1, as an unquoted file name may
    /// have: so the rule it is in is lost, and the rules after it. A comment is read as a space, and one with no end
    /// takes all but the text's last character. Before that, as Qt's `Scanner::preprocess()`, a `\` and up to 6 hex
    /// digits after it, of a number that fits 16 bits, are the character they number, so `\3b` is a `;`; any other
    /// escape stays as it is, a character of the name or string it is in.
    private static func scanned(_ sheet: Scalars) -> Scalars {
        let text = hexEscapesReplaced(sheet)
        var out = Scalars()
        out.reserveCapacity(text.count)
        var i = 0
        while i < text.count {
            let c = text[i]
            // Most of a sheet, and none of what follows, taken first as a long sheet has many
            if isNameChar(c) {
                out.append(c)
                i += 1
                continue
            }
            let stops: Bool
            if c == "\"" || c == "'" {
                let end = stringEnd(text, i)
                // What ends it short, a NUL or an escape of nothing, the scanner then stops at
                out.append(contentsOf: text[i..<end])
                i = end
                continue
            } else if c == "/" && text.has("/*", at: i) {
                let close = text.findText("*/", from: i + 2)
                out.append(" ")
                i = close.map { $0 + 2 } ?? max(i + 2, text.count - 1)
                continue
            } else if c == "\\" {
                stops = escapeLength(text, i) == 0
            } else if c.value < 0x20 {
                stops = !isSpace(c)
            } else if c == "<" {
                // A `<` starts only HTML's comment mark
                stops = !text.has("<!--", at: i)
            } else if (0x7F...0xFF).contains(c.value) || c == "$" || c == "&" || c == "?" || c == "^" || c == "`" {
                stops = true
            } else if c == "%" {
                // A percentage is a number's, which no name runs into; a `#` starts a colour or an object's name, an
                // `@` a keyword
                var start = i
                while start > 0 && (isDigit(text[start - 1]) || text[start - 1] == ".") { start -= 1 }
                // A `-` before the number is its sign, or one of a name's after a name's character
                let name =
                    start > 0 && isNameChar(text[start - 1])
                    && (text[start - 1] != "-" || (start > 1 && isNameChar(text[start - 2])))
                stops = start == i || name
            } else if c == "#" {
                stops = nameUnit(text, i + 1) == 0
            } else if c == "@" {
                stops = !startsName(text, i + 1)
            } else {
                stops = false
            }
            if stops { break }
            out.append(c)
            if c == "\\" {
                out.append(text[i + 1])
                i += 1
            }
            i += 1
        }
        return out
    }

    // Qt's `Scanner::preprocess()`: a `\` and up to 6 hex digits after it, of a number that fits 16 bits, are replaced
    // with that character, which is not read as the start of another escape. A surrogate, which a Swift string cannot
    // hold alone, becomes U+FFFD, a name's character as the surrogate is
    private static func hexEscapesReplaced(_ text: Scalars) -> Scalars {
        if !text.contains("\\") { return text }
        var out = Scalars()
        out.reserveCapacity(text.count)
        var i = 0
        while i < text.count {
            if text[i] != "\\" {
                out.append(text[i])
                i += 1
                continue
            }
            var end = i + 1
            // Qt counts a seventh digit, which then stays
            while end < text.count && end - i <= 7 && isHexDigit(text[end]) { end += 1 }
            let digits = min(end - i - 1, 6)
            let code =
                digits > 0
                ? Int(string(text, i + 1, i + 1 + digits), radix: 16).flatMap { $0 <= 0xFFFF ? $0 : nil } : nil
            if let code {
                out.append(Unicode.Scalar(UInt32(code)) ?? "\u{FFFD}")
                i += 1 + digits
            } else {
                out.append("\\")
                i += 1
            }
        }
        return out
    }

    /// Adds the rules `text` starts with to `rules`, as Qt's parser reads them; false where it stops at what is not one
    private static func readRules(_ text: Scalars, _ rules: inout [Rule]) -> Bool {
        guard var i = skipPrelude(text) else { return false }
        while true {
            i = skipGap(text, i)
            if i >= text.count { break }
            if text[i] == "@" {
                guard let end = skipAtRule(text, i) else { return false }
                i = end
                continue
            }
            guard let open = text.find("{", from: i), let group = selectorGroup(text, i, open),
                let block = readBlock(text, open + 1)
            else { return false }
            rules.append(Rule(selectors: group.map(unescaped), declarations: block.0))
            i = skipSpace(text, block.1)
        }
        return true
    }

    // The selectors from `from` to `to` in `text`, split at their commas; nil where Qt reads no selector there
    private static func selectorGroup(_ text: Scalars, _ from: Int, _ to: Int) -> [Scalars]? {
        let group = split(Array(text[from..<to]), [","]).map { trim($0, isSpace) }
        return group.allSatisfy(isSelector) ? group : nil
    }

    /// Where the charset and the imports at the start of `text` end, as Qt's `Parser::parse()` reads them; nil where
    /// Qt stops at one. The charset counts only as the very first thing, and neither changes what is drawn.
    private static func skipPrelude(_ text: Scalars) -> Int? {
        var i = 0
        if text.first == "@" && keyword(text, 0, nameEnd(text, 1), endsWith: "charset") {
            guard let end = matchCharset(text, nameEnd(text, 1)) else { return nil }
            i = end
        }
        i = skipGap(text, i)
        while i < text.count && text[i] == "@" && keyword(text, i, nameEnd(text, i + 1), endsWith: "import") {
            guard let end = matchImport(text, nameEnd(text, i + 1)) else { return nil }
            i = skipGap(text, end)
        }
        return i
    }

    // Whether the name of the keyword that starts at `at` in `text` ends with `suffix`, whatever its case. Compared in
    // place where the name is ASCII and has no escape, as a sheet of many keywords would otherwise take long
    private static func keyword(_ text: Scalars, _ at: Int, _ end: Int, endsWith suffix: StaticString) -> Bool {
        var k = at + 1
        while k < end {
            if text[k].value >= 0x80 || text[k] == "\\" {
                return scalars(unescaped(Array(text[(at + 1)..<end])).lowercased()).hasSuffix(suffix)
            }
            k += 1
        }
        let n = suffix.utf8CodeUnitCount
        if end - at - 1 < n { return false }
        for k in 0..<n {
            var v = text[end - n + k].value
            if v >= 0x41 && v <= 0x5A { v += 0x20 }
            if v != UInt32(suffix.utf8Start[k]) { return false }
        }
        return true
    }

    /// Where the rule of a keyword that starts at `at` in `text` ends, as Qt skips one: a block of rules for media, a
    /// page's block of declarations, and any other keyword up to the end of its block; nil where Qt stops at it. Qt
    /// tells media and a page by how the keyword ends, and matches no widget by what is in them.
    private static func skipAtRule(_ text: Scalars, _ at: Int) -> Int? {
        let end = nameEnd(text, at + 1)
        // Looked for only where the keyword has a block, as a sheet of many other keywords would take its square
        if keyword(text, at, end, endsWith: "media") {
            guard let open = text.find("{", from: end), isMedia(Array(text[end..<open])) else { return nil }
            var i = skipSpace(text, open + 1)
            while i < text.count && text[i] != "}" {
                guard let brace = text.find("{", from: i), selectorGroup(text, i, brace) != nil,
                    let block = readBlock(text, brace + 1)
                else { return nil }
                i = skipSpace(text, block.1)
            }
            return i < text.count ? skipSpace(text, i + 1) : nil
        }
        if keyword(text, at, end, endsWith: "page") {
            guard let open = text.find("{", from: end), isPage(Array(text[end..<open])),
                let block = readBlock(text, open + 1, strict: true)
            else { return nil }
            return skipSpace(text, block.1)
        }
        let (closed, after) = until(text, at, "}")
        return closed ? skipSpace(text, after) : nil
    }

    /// The declarations of the block that starts at `start` in `text`, after its brace, and where the block ends, as
    /// Qt's `Parser::parseRuleset()` reads one; nil where Qt drops the rule and all after it. A declaration is a name, a
    /// colon and a value, and after it comes a `;` or the closing brace; where what comes is neither, Qt drops the
    /// rule. What starts with a name and is not a declaration is skipped up to the next `;` outside braces, brackets
    /// and parentheses, and where the block has none, it ends there, with what it had. A `strict` block, a page's,
    /// skips nothing: Qt drops it and all after it instead.
    private static func readBlock(_ text: Scalars, _ start: Int, strict: Bool = false) -> ([Declaration], Int)? {
        var declarations: [Declaration] = []
        // Found once, as each declaration skipped asks for it, so a block of many takes as long as it is long
        var blockEnd: (closed: Bool, after: Int)?
        var i = start
        while true {
            i = skipSpace(text, i)
            // A name with a `(` after it is a function's, which Qt does not take for a declaration's
            if startsName(text, i) && text.at(nameEnd(text, i)) != "(" {
                let end = readDeclaration(text, i, &declarations)
                if end < 0 {
                    if strict { return nil }
                    // Qt counts the braces from the one just before what it skips, so right after the block's own brace
                    // no `;` in the block ends the skipping. One past the block's end would end the block all the
                    // same, so the search stops there, and a sheet of many such blocks is read in one pass
                    let block = blockEnd ?? until(text, start, "}", braces: 1)
                    blockEnd = block
                    let (semicolon, afterIt) = until(
                        text, i, ";", braces: text[i - 1] == "{" ? 1 : 0, to: block.after)
                    if !semicolon || afterIt >= block.after { return block.closed ? (declarations, block.after) : nil }
                    i = afterIt - 1
                } else {
                    i = end
                }
            }
            if i < text.count && text[i] == ";" { i += 1 } else { break }
        }
        return i < text.count && text[i] == "}" ? (declarations, i + 1) : nil
    }

    /// Adds the declaration that starts at `start` in `text` to `declarations` and gives where it ends, or -1 for what
    /// Qt does not read as one: no colon after the name, or no value. The value ends where Qt's does, at what is no
    /// part of one: a `;`, a brace, a colon, and so on.
    private static func readDeclaration(_ text: Scalars, _ start: Int, _ declarations: inout [Declaration]) -> Int {
        var i = nameEnd(text, start)
        let property = unescaped(Array(text[start..<i])).lowercased()
        i = skipSpace(text, i)
        if i >= text.count || text[i] != ":" { return -1 }
        let valueStart = skipSpace(text, i + 1)
        i = valueStart
        scan: while i < text.count {
            let c = text[i]
            if c == "\"" || c == "'" {
                // A string with no closing quote on its line is no part of a value
                let end = stringEnd(text, i)
                if end - i < 2 || text[end - 1] != c { break scan }
                i = end
            } else if c == "#" {
                // A colour, or nothing Qt reads
                let end = nameEnd(text, i + 1)
                if !hexLengths.contains(end - i - 1) || text[(i + 1)..<end].contains(where: { !isHexDigit($0) }) {
                    return -1
                }
                i = end
            } else if (c == "+" || (c == "-" && (i == valueStart || !isNameChar(text[i - 1])) && !startsName(text, i)))
                && !(i + 1 < text.count && (isDigit(text[i + 1]) || text[i + 1] == "."))
            {
                // A sign is a number's, and a `-` starts a name too where no name goes on through it
                return -1
            } else if c == "\\" {
                // An escaped character is one of a name's, whatever it is
                i = min(i + 2, text.count)
            } else if c == "(" && i > valueStart && isNameChar(text[i - 1]) {
                // A function's arguments, to its closing parenthesis
                let (closed, after) = until(text, i + 1, ")", parentheses: 1)
                if !closed { return -1 }
                i = after
            } else if valueEnds.contains(c) || (c == "." && !(i + 1 < text.count && isDigit(text[i + 1]))) {
                break scan
            } else {
                i += 1
            }
        }
        let value = trim(Array(text[valueStart..<i]), isSpace)
        if value.isEmpty || value[0] == "," || value[0] == "/" { return -1 }
        if i < text.count && text[i] == "!" {
            let word = skipSpace(text, i + 1)
            if text.has("important", at: word, ignoringCase: true) { i = skipSpace(text, word + "important".count) }
        }
        declarations.append(Declaration(property, unescaped(value)))
        return i
    }

    /// Whether there is a `target` from `from` on in `text` that is outside braces, brackets and parentheses, counted
    /// from `braces` and `parentheses` open ones, and the place after it; else where the search stopped, which is at
    /// one closed that was not open, or at `to`. As Qt's `Parser::until()`.
    private static func until(
        _ text: Scalars, _ from: Int, _ target: Unicode.Scalar, braces: Int = 0, parentheses: Int = 0, to: Int? = nil
    ) -> (Bool, Int) {
        let to = to ?? text.count
        var brace = braces
        var bracket = 0
        var parenthesis = parentheses
        var i = from
        while i < to {
            let c = text[i]
            i += 1
            switch c {
            case "{": brace += 1
            case "}": brace -= 1
            case "[": bracket += 1
            case "]": bracket -= 1
            case "(": parenthesis += 1
            case ")": parenthesis -= 1
            case "\"", "'": i = stringEnd(text, i - 1)
            case "\\": i += 1
            default: break
            }
            if c == target && brace <= 0 && bracket <= 0 && parenthesis <= 0 { return (true, i) }
            if brace < 0 || bracket < 0 || parenthesis < 0 { return (false, i - 1) }
        }
        return (false, i)
    }

    /// Where the string that starts at `start` in `text` ends: after its closing quote, or where Qt's string with no
    /// closing quote ends, at the end of its line or at what Qt reads nothing after, a NUL or a `\` at the end of the
    /// text. A `\` and the character after it, a line's end too, are a character of the string.
    private static func stringEnd(_ text: Scalars, _ start: Int) -> Int {
        var i = start + 1
        while i < text.count && text[i] != text[start] && !isLineEnd(text[i]) && text[i] != "\0" {
            if text[i] == "\\" {
                if i + 1 >= text.count || text[i + 1] == "\0" { return i }
                i += 1
            }
            i += 1
        }
        return i < text.count && text[i] == text[start] ? i + 1 : i
    }

    private static func skipSpace(_ text: Scalars, _ from: Int) -> Int {
        var i = from
        while i < text.count && isSpace(text[i]) { i += 1 }
        return i
    }

    // Past the spaces and HTML's comment marks, `<!--` and `-->`, which Qt passes over between rules
    private static func skipGap(_ text: Scalars, _ from: Int) -> Int {
        var i = from
        while true {
            i = skipSpace(text, i)
            if text.has("<!--", at: i) {
                i += 4
            } else if text.has("-->", at: i) {
                i += 3
            } else {
                return i
            }
        }
    }

    // Qt's space, and no other: to Qt one of Unicode's other spaces is a character of a name
    // These compare the scalars' values, which a build without optimisation compares inline
    private static func isSpace(_ c: Unicode.Scalar) -> Bool {
        let v = c.value
        return v == 0x20 || v == 0x09 || v == 0x0A || v == 0x0D || v == 0x0C
    }

    // What ends a line to Qt, and so a string with no closing quote
    private static func isLineEnd(_ c: Unicode.Scalar) -> Bool {
        let v = c.value
        return v == 0x0A || v == 0x0D || v == 0x0C
    }

    private static func isDigit(_ c: Unicode.Scalar) -> Bool { c.value >= 0x30 && c.value <= 0x39 }

    private static func isHexDigit(_ c: Unicode.Scalar) -> Bool {
        let v = c.value | 0x20
        return isDigit(c) || (v >= 0x61 && v <= 0x66)
    }

    // Qt counts any character from U+0100 up as a name's, a letter or not
    private static func isNameChar(_ c: Unicode.Scalar) -> Bool {
        let v = c.value
        let lower = v | 0x20
        return (lower >= 0x61 && lower <= 0x7A) || (v >= 0x30 && v <= 0x39) || v == 0x5F || v == 0x2D || v >= 0x100
    }

    /// How many characters of `text` from `at` are one of a name's: 2 for an escape, 1 for another, else 0
    private static func nameUnit(_ text: Scalars, _ at: Int) -> Int {
        if at >= text.count { return 0 }
        if text[at] == "\\" { return escapeLength(text, at) }
        return isNameChar(text[at]) ? 1 : 0
    }

    // An escape is a `\` and any character but a line's end or, as those Qt has read already, a hex digit; Qt's
    // scanner reads nothing after any other `\`
    private static func escapeLength(_ text: Scalars, _ at: Int) -> Int {
        guard let next = text.at(at + 1) else { return 0 }
        return isLineEnd(next) || next == "\0" || isHexDigit(next) ? 0 : 2
    }

    // Where the name that starts at `start` in `text` ends
    private static func nameEnd(_ text: Scalars, _ start: Int) -> Int {
        var i = start
        while true {
            let unit = nameUnit(text, i)
            if unit == 0 { return i }
            i += unit
        }
    }

    // A name starts with a letter, a `_`, an escape or a character from U+0100 up, after a `-` or not
    private static func startsName(_ text: Scalars, _ at: Int) -> Bool {
        let i = at < text.count && text[at] == "-" ? at + 1 : at
        return nameUnit(text, i) > 0 && text[i] != "-" && !isDigit(text[i])
    }

    // `text` with each escape's `\` taken away, as Qt reads a name, a string or a value
    private static func unescaped(_ text: Scalars) -> String {
        if !text.contains("\\") { return string(text) }
        var out = String.UnicodeScalarView()
        var i = 0
        while i < text.count {
            if text[i] == "\\" && i + 1 < text.count { i += 1 }
            out.append(text[i])
            i += 1
        }
        return String(out)
    }

    /// How `selector` ranks among the rules that apply to a widget of `selectors` in `states`, as Qt counts it: ten
    /// for each pseudo-state or class (`.QPushButton`), one for a type; nil where it does not apply to it
    private static func specificity(_ selector: String, _ selectors: Set<String>, _ states: [String: Bool]) -> Int? {
        let s = scalars(selector)
        if s.containsText("::") { return nil }
        // Not trimmed: a space before a colon is Qt's descendant, and an escaped one a name's
        let parts = split(s, [":"]).map(string)
        let pseudo = parts.dropFirst()
        // `:checked` alone is `*:checked`
        let type: String
        if parts[0].isEmpty {
            if pseudo.isEmpty { return nil }
            type = "*"
        } else {
            type = parts[0]
        }
        if !selectors.contains(type) { return nil }
        for state in pseudo {
            let negated = state.unicodeScalars.first == "!"
            guard let inState = states[(negated ? String(state.unicodeScalars.dropFirst()) : state).lowercased()],
                inState != negated
            else { return nil }
        }
        let typeRank = type == "*" ? 0 : type.unicodeScalars.first == "." ? 10 : 1
        return pseudo.count * 10 + typeRank
    }

    /// `a: b; c: d`, as a style sheet's block or a rich text's `style` attribute has them
    public static func parseDeclarations(_ block: String) -> [Declaration] {
        splitTopLevel(scalars(block), ";").compactMap { declaration in
            guard let colon = declaration.firstIndex(of: ":"), colon > 0 else { return nil }
            let property = string(trimWhitespace(Array(declaration[..<colon]))).lowercased()
            var value = trimWhitespace(Array(declaration[(colon + 1)...]))
            if value.hasSuffix("!important") { value.removeLast(10) }
            value = trimWhitespace(value)
            return property.isEmpty || value.isEmpty ? nil : Declaration(property, string(value))
        }
    }

    /// A length in Mudlet's pixels: `px` or none, or `pt` at Qt's 96 dots per inch, `maxLength` at most either way;
    /// nil for another unit, or for what is not a length
    public static func length(_ value: String) -> Double? {
        measure(value) { unit in
            switch unit {
            case "", "px": 1
            case "pt": pxPerPt
            default: nil
            }
        }
    }

    /// A `font-size` in Mudlet's pixels as Qt reads one, in a sheet or in a rich text's `style`: in `px`, rounded to a
    /// whole number as Qt 6.8 and later do (6.4.2 ignores one with a fraction), or in `pt` at Qt's 96 dots per inch.
    /// Nil for a number with no unit or another, also with a space before the unit, which Qt takes for no size, and for
    /// a size of 0 or less, which would hide the text: Qt keeps the size it had.
    public static func fontSize(_ value: String) -> Double? {
        let size = trimWhitespace(scalars(value.lowercased()))
        // To Qt a space ends the number, which then has no unit
        if size.contains(where: isWhitespace) || !(size.hasSuffix("px") || size.hasSuffix("pt")) { return nil }
        guard let pixels = length(string(size)) else { return nil }
        let px = size.hasSuffix("px") ? Double(roundToInt(pixels)) : pixels
        return px > 0 ? px : nil
    }

    /// A length of a box's, its padding, margin, border or radius, in Mudlet's pixels as Qt reads one: `px` or none,
    /// and 0 in a unit Qt does not know there, `pt` among them, which so takes away what was set before it. Nil for
    /// what is not a number, and for `em` and `ex`, which are the measures of a font the app does not have.
    private static func boxLength(_ value: String) -> Double? {
        measure(value) { unit in
            switch unit {
            case "", "px": 1
            case "em", "ex": nil
            default: 0
            }
        }
    }

    /// The number `value` is, times what `pixels` gives for the unit after it; nil where either has none
    private static func measure(_ value: String, _ pixels: (String) -> Double?) -> Double? {
        guard let (number, unit) = matchLength(scalars(string(trimWhitespace(scalars(value))).lowercased())),
            let n = decimalDouble(number), let scale = pixels(unit)
        else { return nil }
        // Not multiplied, as a number of hundreds of digits is infinite, and that times 0 is not a number
        return scale == 0 ? 0 : bounded(n * scale)
    }

    /// `n` as a number of a sheet's the app can draw with: nil for one that is not a number, and `maxLength` at most
    /// either way. Every length and gradient coordinate the parser reads comes through here, as a size, a corner or a
    /// gradient that is infinite or not a number cannot be drawn.
    private static func bounded(_ n: Double?) -> Double? {
        guard let n, !n.isNaN else { return nil }
        return min(max(n, -maxLength), maxLength)
    }

    /// A CSS `font-weight`: a keyword or a number from 100 to 900
    public static func fontWeight(_ value: String) -> Int? {
        let v = string(trimWhitespace(scalars(value))).lowercased()
        switch v {
        case "normal": return 400
        case "bold", "bolder": return 700
        case "lighter": return 300
        default: return kotlinInt(v).flatMap { (1...1000).contains($0) ? $0 : nil }
        }
    }

    private static func alignment(_ value: String) -> (HAlign?, VAlign?) {
        var h: HAlign?
        var v: VAlign?
        for part in split(scalars(value), ["|", " ", ","]) {
            var flag = trim(trimWhitespace(part)) { $0 == "'" || $0 == "\"" }
            if flag.has("Qt::", at: 0) { flag.removeFirst(4) }
            switch string(flag) {
            case "AlignLeft", "AlignLeading": h = .left
            case "AlignRight", "AlignTrailing": h = .right
            case "AlignHCenter": h = .center
            case "AlignJustify": h = .justify
            case "AlignTop": v = .top
            case "AlignBottom": v = .bottom
            case "AlignVCenter": v = .center
            case "AlignCenter":
                h = .center
                v = .center
            default: break
            }
        }
        return (h, v)
    }

    private static func edges(_ value: String) -> Edges? {
        var parts: [Double] = []
        for part in splitTopLevel(scalars(value), " ") {
            guard let length = boxLength(string(part)) else { return nil }
            parts.append(length)
        }
        switch parts.count {
        case 1: return Edges(top: parts[0], right: parts[0], bottom: parts[0], left: parts[0])
        case 2: return Edges(top: parts[0], right: parts[1], bottom: parts[0], left: parts[1])
        case 3: return Edges(top: parts[0], right: parts[1], bottom: parts[2], left: parts[1])
        case 4: return Edges(top: parts[0], right: parts[1], bottom: parts[2], left: parts[3])
        default: return nil
        }
    }

    private struct BorderParts {
        var width: String?
        var style: String?
        var colour: String?
    }

    // The `border` shorthand `value`'s width, style and colour, as Qt reads them: in that order, each where it may be,
    // and what follows the colour not at all
    private static func borderParts(_ value: Scalars) -> BorderParts {
        let parts = splitTopLevel(value, " ").map(string)
        var i = 0
        var result = BorderParts()
        if i < parts.count && matchLength(scalars(parts[i].lowercased())) != nil {
            result.width = parts[i]
            i += 1
        }
        if i < parts.count && (borderStyles.contains(parts[i].lowercased()) || equalsIgnoringCase(parts[i], "native")) {
            result.style = parts[i]
            i += 1
        }
        result.colour = i < parts.count ? parts[i] : nil
        return result
    }

    private static func url(_ value: String) -> String? {
        let text = scalars(value)
        var start = 0
        // `url\(([^)]*)\)` without regard to ASCII case
        while start + 4 <= text.count {
            if text.has("url(", at: start, ignoringASCIICase: true) {
                guard let close = text.find(")", from: start + 4) else { return nil }
                return string(trim(trimWhitespace(Array(text[(start + 4)..<close]))) { $0 == "\"" || $0 == "'" })
            }
            start += 1
        }
        return nil
    }

    private static func with(_ style: LabelStyle, _ property: String, _ value: String) -> LabelStyle {
        var s = style
        let text = scalars(value)
        switch property {
        case "background":
            // The shorthand sets what it does not name back to none, as Qt's does, and reads its words in turn: a
            // file, `none` for no file (so one named after it stays), a repeat or another word of Qt's own pass, and
            // anything else is the colour, or none where Qt reads none off it
            s.background = nil
            s.backgroundImage = nil
            for part in splitTopLevel(text, " ").map(string) {
                if scalars(part).has("url(", at: 0, ignoringCase: true) {
                    s.backgroundImage = url(part)
                } else if equalsIgnoringCase(part, "none") {
                    s.backgroundImage = nil
                } else if equalsIgnoringCase(part, "transparent") {
                    s.background = .solid(0)
                } else if !isRepeatOrKeyword(part) {
                    s.background = fill(part)
                }
            }

        // Each takes one value, and one Qt reads no colour off sets it back to none
        case "background-color": s.background = single(value).flatMap(fill)

        case "color": s.color = single(value).flatMap(CssColor.parse)

        // The shorthand sets what it does not name back to none, as Qt's does
        case "border":
            let parts = borderParts(text)
            s.borderWidth = parts.width.flatMap(boxLength) ?? 0
            s.borderStyled = parts.style.map { !["none", "native"].contains($0.lowercased()) } ?? false
            s.borderColor = parts.colour.flatMap(borderColour)
            s.nativeBorder = parts.style.map { equalsIgnoringCase($0, "native") } ?? false

        case "border-width":
            if let width = boxLength(firstWord(text)) { s.borderWidth = width }

        // Qt reads the top edge's style off the first, which is native only by that name
        case "border-style":
            let lower = value.lowercased()
            if borderStyles.contains(lower) { s.borderStyled = lower != "none" }
            s.nativeBorder = splitTopLevel(text, " ").first.map { equalsIgnoringCase(string($0), "native") } ?? false

        // Not drawn, but each takes the native border away as `border` and `border-style` do
        case "border-top": s.nativeBorder = borderParts(text).style.map { equalsIgnoringCase($0, "native") } ?? false

        case "border-top-style": s.nativeBorder = equalsIgnoringCase(string(trimWhitespace(text)), "native")

        case "border-color": s.borderColor = borderColour(firstWord(text))

        // Qt draws a negative radius as none, and a shape's corner may not be negative
        case "border-radius":
            if let radius = boxLength(firstWord(text)) { s.borderRadius = max(radius, 0) }
            s.rounded = text.first != "-"

        // Not drawn, but a corner's radius makes the border the sheet's as `border-radius` does
        case "border-top-left-radius", "border-top-right-radius", "border-bottom-left-radius",
            "border-bottom-right-radius":
            s.rounded = s.rounded || text.first != "-"

        case "padding": if let e = edges(value) { s.padding = e }

        case "margin": if let e = edges(value) { s.margin = e }

        case "font-size": if let size = fontSize(value) { s.fontSizePx = size }

        case "font-weight": if let weight = fontWeight(value) { s.fontWeight = weight }

        case "font-style": s.italic = ["italic", "oblique"].contains(string(trimWhitespace(text)).lowercased())

        case "font-family":
            let first = split(text, [","])[0]
            s.fontFamily = string(trim(trimWhitespace(first)) { $0 == "\"" || $0 == "'" })

        case "qproperty-alignment":
            let (h, v) = alignment(value)
            s.hAlign = h ?? s.hAlign
            s.vAlign = v ?? s.vAlign

        case "border-image": s.borderImage = url(value)

        case "image": s.image = true

        // Qt takes only a `url()` here, so `none` leaves the image a rule before it set
        case "background-image": if let file = url(value) { s.backgroundImage = file }

        default: break
        }
        return s
    }

    private static func isRepeatOrKeyword(_ word: String) -> Bool {
        repeats.contains(string(removeSurrounding(removeSurrounding(scalars(word), "\""), "'")).lowercased())
            || CssColor.isKeyword(word)
    }

    // The first of `text`'s words, as the properties that take one per edge read the top's
    private static func firstWord(_ text: Scalars) -> String { splitTopLevel(text, " ").first.map(string) ?? "" }

    // Qt reads a gradient only by its very name, and a function of another name is no colour
    private static func fill(_ value: String) -> LabelFill? {
        let text = scalars(value)
        let name = text.firstIndex(of: "(").map { string(Array(text[..<$0])).lowercased() } ?? ""
        switch name {
        // Qt fills with the first colour where the gradient has one or its two points are the same, which a gradient
        // drawn from them would not: it needs two colours, and with no length it has none to spread them over
        case "qlineargradient":
            return gradient(text).map {
                $0.stops.count == 1 || length($0) == 0 ? .solid($0.stops[0].argb) : .gradient($0)
            }
        // Drawn as the colour of its first stop
        case "qradialgradient", "qconicalgradient":
            return gradient(text).map { .solid($0.stops[0].argb) }
        default:
            return CssColor.parse(value).map { .solid($0) }
        }
    }

    // A border's colour, a gradient too, which Qt fills each edge with across the edge's own box. The app draws one
    // colour, so a linear gradient is the one it has at the middle of its box, where every edge has the same
    private static func borderColour(_ value: String) -> Int? { fill(value).map(colour(of:)) }

    private static func colour(of fill: LabelFill) -> Int {
        switch fill {
        case .gradient(let gradient): middle(gradient)
        case .solid(let argb): argb
        }
    }

    // As Qt's gradient spreads: past the line between its points it keeps their colours, and between two stops it
    // blends their colours by their alpha
    private static func middle(_ g: LabelFill.Gradient) -> Int {
        let at = ((0.5 - g.x1) * (g.x2 - g.x1) + (0.5 - g.y1) * (g.y2 - g.y1)) / length(g)
        guard let before = g.stops.last(where: { $0.position <= at }) else { return g.stops[0].argb }
        guard let after = g.stops.first(where: { $0.position > at }) else { return g.stops[g.stops.count - 1].argb }
        let f = (at - before.position) / (after.position - before.position)
        func alpha(_ c: Int) -> Double { Double(c >> 24) / 255 }
        let a = alpha(before.argb) * (1 - f) + alpha(after.argb) * f
        if a == 0 { return 0 }
        func channel(_ shift: Int) -> Int {
            func weighted(_ c: Int) -> Double { Double(c >> shift & 0xFF) * alpha(c) }
            let value = (weighted(before.argb) * (1 - f) + weighted(after.argb) * f) / a
            return min(max(roundToInt(value), 0), 255) << shift
        }
        return roundToInt(a * 255) << 24 | channel(16) | channel(8) | channel(0)
    }

    // `value` where it is one value, as Qt's declarations of one colour take
    static func single(_ value: String) -> String? {
        let text = scalars(value)
        return ([" ", ",", "/"] as [Unicode.Scalar]).allSatisfy({ splitTopLevel(text, $0).count == 1 }) ? value : nil
    }

    private static func length(_ g: LabelFill.Gradient) -> Double {
        (g.x2 - g.x1) * (g.x2 - g.x1) + (g.y2 - g.y1) * (g.y2 - g.y1)
    }

    // A gradient's points and its stops, in order, as Qt keeps them: a position that is not a number is 0, but a
    // percentage is its number, one past 0 to 1 is left out, and a stop at a position one before it had takes its
    // place; with none left Qt draws black to white. Nil where Qt reads no arguments, or a stop is not a position and
    // a colour, or has a `#` that is not a colour, which takes away Qt's whole gradient
    private static func gradient(_ value: Scalars) -> LabelFill.Gradient? {
        let inner: Scalars
        if let open = value.firstIndex(of: "("), let close = value.lastIndex(of: ")"), close > open {
            inner = Array(value[(open + 1)..<close])
        } else {
            inner = []
        }
        guard let arguments = gradientArguments(inner) else { return nil }
        var stops: [Double: Int] = [:]
        for (name, values) in arguments where name == "stop" {
            let (place, colour) = (values[0], values[1])
            if hasUnreadableHex(colour) { return nil }
            var number = place
            if number.last == "%" { number.removeLast() }
            let position = kotlinFloat(number) ?? 0
            // Qt draws a stop it reads no colour off with its invalid one; and -0 is 0
            if (0...1).contains(position) { stops[position + 0] = CssColor.parse(string(colour)) ?? CssColor.invalid }
        }
        if stops.isEmpty { stops = [0: 0xFF00_0000, 1: 0xFFFF_FFFF] }
        var points: [String: Scalars] = [:]
        for (name, values) in arguments { points[name] = values[0] }
        func coordinate(_ name: String) -> Double { bounded(points[name].flatMap(kotlinFloat)) ?? 0 }
        return LabelFill.Gradient(
            x1: coordinate("x1"), y1: coordinate("y1"), x2: coordinate("x2"), y2: coordinate("y2"),
            stops: stops.sorted { $0.key < $1.key }.map { LabelFill.Stop(position: $0.key, argb: $0.value) })
    }

    // Each of a gradient's arguments, its name and its value, a stop's two words. As Qt reads them, the comma after
    // one may be left out, and the last may end with one with the `)` right after it; nil where an argument has no
    // name, a word is not one of Qt's terms, or there is only space before a comma or between the last and the `)`,
    // which takes away Qt's whole gradient
    private static func gradientArguments(_ inner: Scalars) -> [(String, [Scalars])]? {
        var parts = topLevelParts(Array(inner.drop(while: isSpace)), ",")
        if parts[parts.count - 1].isEmpty { parts.removeLast() }
        if parts.contains(where: { $0.allSatisfy(isSpace) }) { return nil }
        var arguments: [(String, [Scalars])] = []
        for part in parts {
            var words = splitTopLevel(part, " ")
            while !words.isEmpty {
                let word = words.removeFirst()
                let colon = word.firstIndex(of: ":")
                let name = colon.map { Array(word[..<$0]) } ?? word
                let value: Scalars?
                if let colon {
                    value = Array(word[(colon + 1)...])
                } else {
                    let next = words.isEmpty ? nil : words.removeFirst()
                    value = next.flatMap { $0.first == ":" ? Array($0.dropFirst()) : nil }
                }
                guard startsName(name, 0), nameEnd(name, 0) == name.count, let value else { return nil }
                if !value.isEmpty { words.insert(value, at: 0) }
                let stop = equalsIgnoringCase(string(name), "stop")
                let values = (0..<(stop ? 2 : 1)).map { _ in words.isEmpty ? Scalars() : words.removeFirst() }
                if !values.allSatisfy({ isValue($0, stop) }) { return nil }
                arguments.append((string(name).lowercased(), values))
            }
        }
        return arguments
    }

    // Whether Qt reads `word` as an argument's value: one of its terms and nothing after it, as a stop's two words
    // must be. Another argument's value may also be none, or a sign and what follows it, which Qt passes over
    private static func isValue(_ word: Scalars, _ stop: Bool) -> Bool {
        let end = termEnd(word)
        return end == word.count || (!stop && end == nil && (word.isEmpty || word[0] == "+" || word[0] == "-"))
    }

    // Where the one of Qt's terms that `word` starts with ends: a name, or a function's name and its parentheses, a
    // string, a `#` and a name, or a number, a percentage or a length, after a sign or not; nil where it starts with
    // none, as with a `;`, `.` or `>`
    private static func termEnd(_ word: Scalars) -> Int? {
        if word.first == "\"" || word.first == "'" { return matchString(word, 0) }
        if word.first == "#" {
            let end = nameEnd(word, 1)
            return end > 1 ? end : nil
        }
        if startsName(word, 0) {
            let end = nameEnd(word, 0)
            if word.at(end) != "(" { return end }
            let (closed, at) = until(word, end + 1, ")", parentheses: 1)
            return closed ? at : nil
        }
        guard let end = matchNumber(word, 0) else { return nil }
        if word.at(end) == "%" { return end + 1 }
        if startsName(word, end) { return nameEnd(word, end) }
        return end
    }

    /// `text` split at each `separator` outside parentheses and quotes, the parts trimmed and the empty ones dropped
    public static func splitTopLevel(_ text: String, _ separator: Character) -> [String] {
        guard let scalar = separator.unicodeScalars.first, separator.unicodeScalars.count == 1 else { return [text] }
        return splitTopLevel(scalars(text), scalar).map(string)
    }

    private static func splitTopLevel(_ text: Scalars, _ separator: Unicode.Scalar) -> [Scalars] {
        topLevelParts(text, separator).map { trim($0, isSpace) }.filter { !$0.isEmpty }
    }

    // `text` split at each `separator` outside parentheses and quotes, each part as it is
    private static func topLevelParts(_ text: Scalars, _ separator: Unicode.Scalar) -> [Scalars] {
        var parts: [Scalars] = []
        var depth = 0
        var quote: Unicode.Scalar?
        var start = 0
        for (i, c) in text.enumerated() {
            if let q = quote {
                if c == q { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == "(" {
                depth += 1
            } else if c == ")" {
                depth = max(depth - 1, 0)
            } else if depth == 0 && (c == separator || (separator == " " && isSpace(c))) {
                parts.append(Array(text[start..<i]))
                start = i + 1
            }
        }
        parts.append(Array(text[start...]))
        return parts
    }

    /// Mudlet's pixels per point, at the 96 dots per inch Qt takes
    public static let pxPerPt = 96.0 / 72.0

    /// No length of a sheet's is longer than this, in Mudlet's pixels: past the side of any screen the app has
    public static let maxLength = 4096.0

    /// The rules of a label's sheet that apply to it. Mudlet's `TLabel` is a `QLabel` with its own `Q_OBJECT`, so Qt's
    /// selectors match it by each class it inherits, and by `.TLabel`, the class it is.
    public static let labelSelectors: Set<String> = [
        "TLabel", ".TLabel", "QLabel", "QFrame", "QWidget", "QObject", "*",
    ]

    /// The rules of a text box's sheet that apply to it: Mudlet's `TTextBox` is a `QPlainTextEdit` as its `TLabel` is a
    /// `QLabel`
    public static let textBoxSelectors: Set<String> = [
        "TTextBox", ".TTextBox", "QPlainTextEdit", "QAbstractScrollArea", "QFrame", "QWidget", "QObject", "*",
    ]

    /// The rules of a command line's sheet that apply to it: Mudlet's `TCommandLine` is a `QPlainTextEdit` too
    public static let commandLineSelectors: Set<String> = [
        "TCommandLine", ".TCommandLine", "QPlainTextEdit", "QAbstractScrollArea", "QFrame", "QWidget", "QObject", "*",
    ]

    // Qt's repeats, which its `background` shorthand passes over
    private static let repeats: Set<String> = ["no-repeat", "repeat-x", "repeat-xy", "repeat-y"]
    private static let borderStyles: Set<String> = [
        "none", "solid", "dashed", "dotted", "double", "groove", "ridge", "inset", "outset", "dot-dash", "dot-dot-dash",
    ]

    // What ends a declaration's value to Qt, besides the `;` and the brace that may follow it, and a `.` that starts
    // no number
    private static let valueEnds = Set(";{}:!*=[]>~|@()".unicodeScalars)

    // The digits of a colour Qt reads after a `#`
    private static let hexLengths: Set<Int> = [3, 6, 8, 9, 12]
}

// MARK: - The patterns Qt's scanner reads, matched by hand

// Android matches these with java.util.regex. Each is matched here as that regex matches, without backtracking where
// it cannot change the result, so that a long sheet takes as long as it is long.
extension LabelStyle {
    // `[ \t\n\r\f]*`
    private static func skipWS(_ t: Scalars, _ from: Int) -> Int {
        var i = from
        while i < t.count && isSpace(t[i]) { i += 1 }
        return i
    }

    private static func isWord(_ c: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(c) || ("A"..."Z").contains(c) || isDigit(c) || c == "_"
    }

    private static func startsIdent(_ c: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(c) || ("A"..."Z").contains(c) || c == "_" || c == "-"
    }

    // `[A-Za-z_-][\w-]*`
    private static func matchIdent(_ t: Scalars, _ from: Int) -> Int? {
        guard let c = t.at(from), startsIdent(c) else { return nil }
        var i = from + 1
        while i < t.count && (isWord(t[i]) || t[i] == "-") { i += 1 }
        return i
    }

    // `IDENT(?:WS,WS IDENT)*+`
    private static func matchMediaList(_ t: Scalars, _ from: Int) -> Int? {
        guard var i = matchIdent(t, from) else { return nil }
        while true {
            let comma = skipWS(t, i)
            guard t.at(comma) == ",", let next = matchIdent(t, skipWS(t, comma + 1)) else { return i }
            i = next
        }
    }

    // The media a rule of media names: `WS MEDIA_LIST WS`, all of it
    private static func isMedia(_ t: Scalars) -> Bool {
        guard let end = matchMediaList(t, skipWS(t, 0)) else { return false }
        return skipWS(t, end) == t.count
    }

    // A page's pseudo-page: `WS(?::IDENT)?WS`, all of it
    private static func isPage(_ t: Scalars) -> Bool {
        var i = skipWS(t, 0)
        if t.at(i) == ":", let end = matchIdent(t, i + 1) { i = end }
        return skipWS(t, i) == t.count
    }

    // A string, in either quotes, whose escapes take any character but a NUL
    private static func matchString(_ t: Scalars, _ from: Int) -> Int? {
        guard let quote = t.at(from), quote == "\"" || quote == "'" else { return nil }
        var i = from + 1
        while i < t.count {
            let c = t[i]
            if c == quote { return i + 1 }
            if c == "\\" {
                guard i + 1 < t.count, t[i + 1] != "\0" else { return nil }
                i += 2
            } else if isLineEnd(c) || c == "\0" {
                return nil
            } else {
                i += 1
            }
        }
        return nil
    }

    // A string and the `;` straight after it
    private static func matchCharset(_ t: Scalars, _ from: Int) -> Int? {
        guard let end = matchString(t, skipWS(t, from)), t.at(end) == ";" else { return nil }
        return end + 1
    }

    // A string or a url, then any media, then a `;`
    private static func matchImport(_ t: Scalars, _ from: Int) -> Int? {
        var i = skipWS(t, from)
        if let end = matchString(t, i) {
            i = end
        } else if t.has("url(", at: i) {
            i = skipWS(t, i + 4)
            if let end = matchString(t, i) {
                i = end
            } else {
                while i < t.count && !(t[i] == ")" || t[i] == "\"" || t[i] == "'" || isSpace(t[i])) { i += 1 }
            }
            i = skipWS(t, i)
            guard t.at(i) == ")" else { return nil }
            i += 1
        } else {
            return nil
        }
        i = skipWS(t, i)
        if let media = matchMediaList(t, i) {
            let semicolon = skipWS(t, media)
            if t.at(semicolon) == ";" { return semicolon + 1 }
        }
        let semicolon = skipWS(t, i)
        return t.at(semicolon) == ";" ? semicolon + 1 : nil
    }

    // What Qt can read as a selector, as far as telling one from a declaration takes: no `;`, brace, string or keyword
    // outside brackets, and a name after each colon, which a declaration's value after a space is not
    private static func isSelector(_ s: Scalars) -> Bool {
        var i = 0
        parts: while i < s.count {
            let c = s[i]
            if c == "\\" && s.at(i + 1) == "@" {
                i += 2
            } else if !selectorStops.contains(c) {
                i += 1
            } else if c == "*" && !(i > 0 && (isWord(s[i - 1]) || s[i - 1] == "-"))
                && !(i + 1 < s.count && (isWord(s[i + 1]) || s[i + 1] == "-"))
            {
                i += 1
            } else if c == "[" {
                var j = i + 1
                while j < s.count && s[j] != "[" && s[j] != "]" { j += 1 }
                guard j < s.count && s[j] == "]" else { break parts }
                i = j + 1
            } else if c == ":" {
                // `::?!?(?=[A-Za-z_-])`, the longer first
                for colons in s.at(i + 1) == ":" ? [2, 1] : [1] {
                    for bang in s.at(i + colons) == "!" ? [1, 0] : [0] {
                        if let next = s.at(i + colons + bang), startsIdent(next) {
                            i += colons + bang
                            continue parts
                        }
                    }
                }
                break parts
            } else {
                break parts
            }
        }
        return !s.isEmpty && i == s.count
    }

    private static let selectorStops = Set(";:{}()[]*\"'@".unicodeScalars)

    // `(-?(?:[0-9]++(?:\.[0-9]++)?|\.[0-9]++))\s*([a-z]*)`, all of it: the number and the unit. Each of the number's
    // digits only one part can take, as a long run of them is otherwise tried split every way
    private static func matchLength(_ t: Scalars) -> (String, String)? {
        var i = t.first == "-" ? 1 : 0
        func digits() -> Bool {
            let start = i
            while i < t.count && isDigit(t[i]) { i += 1 }
            return i > start
        }
        if digits() {
            if t.at(i) == ".", let next = t.at(i + 1), isDigit(next) {
                i += 1
                _ = digits()
            }
        } else if t.at(i) == ".", let next = t.at(i + 1), isDigit(next) {
            i += 1
            _ = digits()
        } else {
            return nil
        }
        let number = string(Array(t[..<i]))
        // Java's `\s`
        while i < t.count && (isSpace(t[i]) || t[i] == "\u{0B}") { i += 1 }
        let unitStart = i
        while i < t.count && ("a"..."z").contains(t[i]) { i += 1 }
        return i == t.count ? (number, string(Array(t[unitStart...]))) : nil
    }

    // `[+-]?(?:[0-9]++(?:\.[0-9]++)?|\.[0-9]++)` where it starts at `from`; where it ends
    private static func matchNumber(_ t: Scalars, _ from: Int) -> Int? {
        var i = from
        if t.at(i) == "+" || t.at(i) == "-" { i += 1 }
        func digits() -> Bool {
            let start = i
            while i < t.count && isDigit(t[i]) { i += 1 }
            return i > start
        }
        if digits() {
            if t.at(i) == ".", let next = t.at(i + 1), isDigit(next) {
                i += 1
                _ = digits()
            }
            return i
        }
        if t.at(i) == ".", let next = t.at(i + 1), isDigit(next) {
            i += 1
            _ = digits()
            return i
        }
        return nil
    }
}

/// The colours Qt's style sheets and rich text take, as 0xAARRGGBB
public enum CssColor {
    /// Qt's invalid colour, which it draws as black
    public static let invalid = 0xFF00_0000

    /// `value` as Qt's style sheets read a colour (`parseColorValue()`): a name or a string, `#rgb`, `#rrggbb`,
    /// `#aarrggbb` (Qt's order), or `rgb()`, `rgba()`, `hsl()`, `hsla()`, `hsv()` or `hsva()` of numbers and
    /// percentages, the alpha of 1 or less a fraction. A name Qt does not know, or a number out of range, makes Qt's
    /// `invalid` colour. Nil where Qt reads no colour at all: a word of its own such as `none` or `solid`, a function
    /// it does not know or with too few or too many numbers, and `palette()`, the desktop's colours, which the app
    /// does not have.
    public static func parse(_ value: String) -> Int? {
        let v = trimWhitespace(scalars(value))
        if v.count >= 2 && (v[0] == "\"" || v[0] == "'") && v[v.count - 1] == v[0] {
            return named(string(Array(v[1..<(v.count - 1)])))
        }
        if v.first == "#" { return hex(Array(v.dropFirst())) }
        if let open = v.firstIndex(of: "(") {
            return v.last == ")" ? function(Array(v[..<open]), Array(v[(open + 1)..<(v.count - 1)])) : nil
        }
        let text = string(v)
        if equalsIgnoringCase(text, "transparent") { return 0 }
        // Qt reads no colour off a number or a length, nor off a word of its own
        if keywords.contains(text.lowercased()) || hasLeadingNumber(v) { return nil }
        return named(text)
    }

    /// `value` as Qt's `QColor::fromString()` reads it, as `<font color>` does: a name or `#` and digits, else
    /// `invalid`
    public static func named(_ value: String) -> Int {
        let text = scalars(value)
        if text.first == "#" { return hex(Array(text.dropFirst())) ?? invalid }
        return names[String(String.UnicodeScalarView(scalars(value.lowercased()).filter { $0 != " " }))] ?? invalid
    }

    private static func hex(_ digits: Scalars) -> Int? {
        var n = 0
        for c in digits {
            guard let digit = javaDigit(c, radix: 16) else { return nil }
            // Kotlin's toLongOrNull gives none for a number past a Long
            if n > (Int.max - digit) / 16 { return nil }
            n = n * 16 + digit
        }
        if digits.isEmpty { return nil }

        // Each channel's digits, widened to 16 bits as Qt keeps them and then taken to 8
        func channel(_ index: Int, _ width: Int) -> Int {
            let bits = 4 * width
            let c = n >> (bits * (2 - index)) & ((1 << bits) - 1)
            let wide =
                switch width {
                case 1: c * 0x1111
                case 3: (c << 4) | (c >> 8)
                default: c
                }
            return eight(wide)
        }
        switch digits.count {
        case 3, 9, 12:
            let width = digits.count / 3
            return 0xFF00_0000 | channel(0, width) << 16 | channel(1, width) << 8 | channel(2, width)
        case 6: return 0xFF00_0000 | n
        case 8: return n
        default: return nil
        }
    }

    private static func function(_ name: Scalars, _ arguments: Scalars) -> Int? {
        // Qt's names are case-sensitive here, and an `a` is the alpha's
        let kind = string(Array(name.prefix(3)))
        if !["rgb", "hsl", "hsv"].contains(kind) || name.count > 4 || (name.count == 4 && name[3] != "a") {
            return nil
        }
        let alpha = name.count == 4
        // Qt's terms and the operators between them: it checks the terms at even places, and only how many there are
        let tokens = argumentTokens(arguments)
        if tokens.count != (alpha ? 7 : 5) { return nil }
        var numbers: [Double] = []
        for i in stride(from: 0, to: tokens.count, by: 2) {
            var token = tokens[i]
            let percent = token.last == "%"
            if percent { token.removeLast() }
            guard isNumber(token), let number = decimalDouble(string(token)) else { return nil }
            numbers.append(percent ? number * ((kind == "rgb" || i != 0 ? 255.0 : 359.0) / 100.0) : number)
        }
        let (a, b, c) = (rounded(numbers[0]), rounded(numbers[1]), rounded(numbers[2]))
        let a8 =
            numbers.count > 3 ? (rounded(numbers[3]) <= 1 ? kotlinToInt(numbers[3] * 255.0) : rounded(numbers[3])) : 255
        if !(0...255).contains(a8) { return invalid }
        let rgb: Int
        if kind == "rgb" {
            guard (0...255).contains(a) && (0...255).contains(b) && (0...255).contains(c) else { return invalid }
            rgb = a << 16 | b << 8 | c
        } else {
            guard (-1...359).contains(a) && (0...255).contains(b) && (0...255).contains(c) else { return invalid }
            rgb = hueToRgb(lightness: kind == "hsl", hue: a, saturation: b, third: c)
        }
        return a8 << 24 | rgb
    }

    // `[,/]|[^,/ \t\n\r\f]+`, each match
    private static func argumentTokens(_ text: Scalars) -> [Scalars] {
        var tokens: [Scalars] = []
        var i = 0
        func breaks(_ c: Unicode.Scalar) -> Bool {
            c == "," || c == "/" || c == " " || c == "\t" || c == "\n" || c == "\r" || c == "\u{0C}"
        }
        while i < text.count {
            let c = text[i]
            if c == "," || c == "/" {
                tokens.append([c])
                i += 1
            } else if breaks(c) {
                i += 1
            } else {
                let start = i
                while i < text.count && !breaks(text[i]) { i += 1 }
                tokens.append(Array(text[start..<i]))
            }
        }
        return tokens
    }

    // `[+-]?(?:[0-9]+|[0-9]*\.[0-9]+)`, all of it
    private static func isNumber(_ t: Scalars) -> Bool {
        var rest = t[...]
        if rest.first == "+" || rest.first == "-" { rest = rest.dropFirst() }
        let digit: (Unicode.Scalar) -> Bool = { ("0"..."9").contains($0) }
        if !rest.isEmpty && rest.allSatisfy(digit) { return true }
        guard let dot = rest.firstIndex(of: ".") else { return false }
        let after = rest[(dot + 1)...]
        return rest[..<dot].allSatisfy(digit) && !after.isEmpty && after.allSatisfy(digit)
    }

    // `^[+-]?\.?[0-9]`
    private static func hasLeadingNumber(_ t: Scalars) -> Bool {
        var i = 0
        if t.at(i) == "+" || t.at(i) == "-" { i += 1 }
        if t.at(i) == "." { i += 1 }
        return t.at(i).map { ("0"..."9").contains($0) } ?? false
    }

    // Qt's conversion of a variant's real number to an integer
    private static func rounded(_ x: Double) -> Int { kotlinToInt((x + 0.5).rounded(.down)) }

    // A 16-bit channel taken to 8, as Qt's `qt_div_257()`
    private static func eight(_ x: Int) -> Int { (x + 128 - ((x + 128) >> 8)) >> 8 }

    // Qt's `QColor::toRgb()` from hue, saturation and value or lightness, which it keeps in 16 bits, in Float as Qt
    private static func hueToRgb(lightness: Bool, hue: Int, saturation: Int, third: Int) -> Int {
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
                    let x: Float =
                        if six < 1 {
                            temp1 + (temp2 - temp1) * six
                        } else if temp3[i] * 2 < 1 {
                            temp2
                        } else if temp3[i] * 3 < 2 {
                            temp1 + (temp2 - temp1) * (2 / 3 - temp3[i]) * 6
                        } else {
                            temp1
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
            let (r, g, b): (Float, Float, Float)
            if i & 1 == 1 {
                let q = v * (1 - s * f)
                switch i {
                case 1: (r, g, b) = (q, v, p)
                case 3: (r, g, b) = (p, q, v)
                default: (r, g, b) = (v, p, q)
                }
            } else {
                let t = v * (1 - s * (1 - f))
                switch i {
                case 0: (r, g, b) = (v, t, p)
                case 2: (r, g, b) = (p, v, t)
                default: (r, g, b) = (t, p, v)
                }
            }
            channels = [round16(r), round16(g), round16(b)]
        }
        return eight(channels[0]) << 16 | eight(channels[1]) << 8 | eight(channels[2])
    }

    private static func round16(_ x: Float) -> Int { Int((x * 65535 + 0.5).rounded(.down)) }

    // Qt's own words for values, which are no colour's names
    private static let keywords = Set(
        ("active alternate-base always auto base bold bottom bright-text button button-text center circle dark dashed "
            + "decimal disabled disc dot-dash dot-dot-dash dotted double groove highlight highlighted-text inset italic "
            + "large left light line-through link link-visited lower-alpha lower-roman lowercase medium mid middle "
            + "midlight native none normal nowrap oblique off on outset overline pre pre-line pre-wrap ridge right "
            + "selected shadow small small-caps solid square sub super text top transparent underline upper-alpha "
            + "upper-roman uppercase wave window window-text x-large xx-large")
            .split(separator: " ").map(String.init))

    /// Whether `value` is a word of Qt's own, which its `background` shorthand passes over
    public static func isKeyword(_ value: String) -> Bool { keywords.contains(value.lowercased()) }

    private static let names: [String: Int] = {
        var names: [String: Int] = ["transparent": 0]
        for entry in svgNames.split(separator: " ") {
            let pair = entry.split(separator: ":")
            if let rgb = Int(pair[1], radix: 16) { names[String(pair[0])] = 0xFF00_0000 | rgb }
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

// MARK: - Kotlin's string and number rules, which Android's parser leans on

private typealias Scalars = [Unicode.Scalar]

private func scalars(_ text: String) -> Scalars { Array(text.unicodeScalars) }

private func string(_ text: Scalars) -> String { String(String.UnicodeScalarView(text)) }

private func string(_ text: Scalars, _ from: Int, _ to: Int) -> String { string(Array(text[from..<to])) }

private func trim(_ text: Scalars, _ drop: (Unicode.Scalar) -> Bool) -> Scalars {
    guard let first = text.firstIndex(where: { !drop($0) }), let last = text.lastIndex(where: { !drop($0) }) else {
        return []
    }
    return Array(text[first...last])
}

// Kotlin's `Char.isWhitespace()`, which its `trim()` drops: Java's whitespace and its space characters
private func isWhitespace(_ c: Unicode.Scalar) -> Bool {
    switch c.properties.generalCategory {
    case .spaceSeparator, .lineSeparator, .paragraphSeparator: return true
    default: return (0x09...0x0D).contains(c.value) || (0x1C...0x1F).contains(c.value)
    }
}

private func trimWhitespace(_ text: Scalars) -> Scalars { trim(text, isWhitespace) }

private func split(_ text: Scalars, _ separators: Set<Unicode.Scalar>) -> [Scalars] {
    var parts: [Scalars] = []
    var start = 0
    for (i, c) in text.enumerated() where separators.contains(c) {
        parts.append(Array(text[start..<i]))
        start = i + 1
    }
    parts.append(Array(text[start...]))
    return parts
}

private func removeSurrounding(_ text: Scalars, _ delimiter: Unicode.Scalar) -> Scalars {
    text.count >= 2 && text.first == delimiter && text.last == delimiter ? Array(text.dropFirst().dropLast()) : text
}

// Java's `equalsIgnoreCase()`, character by character through upper and lower case, as Kotlin's `equals(ignoreCase)`
private func equalsIgnoringCase(_ a: String, _ b: String) -> Bool {
    let x = scalars(a)
    let y = scalars(b)
    return x.count == y.count && zip(x, y).allSatisfy(sameIgnoringCase)
}

private func sameIgnoringCase(_ a: Unicode.Scalar, _ b: Unicode.Scalar) -> Bool {
    func upper(_ c: Unicode.Scalar) -> Unicode.Scalar { single(c.properties.uppercaseMapping) ?? c }
    func lower(_ c: Unicode.Scalar) -> Unicode.Scalar { single(c.properties.lowercaseMapping) ?? c }
    func single(_ s: String) -> Unicode.Scalar? { s.unicodeScalars.count == 1 ? s.unicodeScalars.first : nil }
    return a == b || upper(a) == upper(b) || lower(upper(a)) == lower(upper(b))
}

// Java's `Character.digit()`, which Kotlin's `toIntOrNull()` and `toLongOrNull()` read digits with: any of Unicode's
// decimal digits, and Latin letters, fullwidth too, past 9
private func javaDigit(_ c: Unicode.Scalar, radix: Int) -> Int? {
    let v = Int(c.value)
    let digit: Int? =
        switch v {
        case 0x30...0x39: v - 0x30
        case 0x41...0x5A: v - 0x41 + 10
        case 0x61...0x7A: v - 0x61 + 10
        case 0xFF21...0xFF3A: v - 0xFF21 + 10
        case 0xFF41...0xFF5A: v - 0xFF41 + 10
        default:
            v <= 0xFFFF && c.properties.generalCategory == .decimalNumber
                ? c.properties.numericValue.map { Int($0) } : nil
        }
    return digit.flatMap { $0 < radix ? $0 : nil }
}

// Kotlin's `String.toIntOrNull()`: a sign and Java's digits, within a 32-bit Int
private func kotlinInt(_ text: String) -> Int? {
    var digits = scalars(text)[...]
    var negative = false
    if digits.count > 1, let sign = digits.first, sign == "+" || sign == "-" {
        negative = sign == "-"
        digits = digits.dropFirst()
    }
    if digits.isEmpty { return nil }
    var n = 0
    for c in digits {
        guard let digit = javaDigit(c, radix: 10) else { return nil }
        n = n * 10 + digit
        if n > Int(Int32.max) + 1 { return nil }
    }
    n = negative ? -n : n
    return Int(Int32.min)...Int(Int32.max) ~= n ? n : nil
}

// Kotlin's `String.toFloatOrNull()`, as Java's `Float.valueOf()` reads a number: a sign, `NaN`, `Infinity`, or
// digits with a point, an exponent, a hex form and a `f` or `d` after them, with what Java counts as space around;
// read as a Double, the app's number
private func kotlinFloat(_ text: Scalars) -> Double? {
    let t = trim(text) { $0.value <= 0x20 }
    var i = 0
    var sign = ""
    if t.first == "+" || t.first == "-" {
        sign = t[0] == "-" ? "-" : ""
        i = 1
    }
    let rest = string(Array(t[i...]))
    if rest == "NaN" { return .nan }
    if rest == "Infinity" { return sign == "-" ? -.infinity : .infinity }
    var body = Array(t[i...])
    if let last = body.last, "fFdD".unicodeScalars.contains(last) { body.removeLast() }
    func isDigit(_ c: Unicode.Scalar) -> Bool { ("0"..."9").contains(c) }
    func isHex(_ c: Unicode.Scalar) -> Bool { isDigit(c) || ("a"..."f").contains(c) || ("A"..."F").contains(c) }
    var j = 0
    if body.count > 2 && body[0] == "0" && (body[1] == "x" || body[1] == "X") {
        // `0x` hex digits, with a point or not, then a binary exponent, which Java needs
        j = 2
        var mantissa = 0
        while j < body.count && isHex(body[j]) { (j, mantissa) = (j + 1, mantissa + 1) }
        if j < body.count && body[j] == "." {
            j += 1
            while j < body.count && isHex(body[j]) { (j, mantissa) = (j + 1, mantissa + 1) }
        }
        guard mantissa > 0, j < body.count, body[j] == "p" || body[j] == "P" else { return nil }
        j += 1
    } else {
        var mantissa = 0
        while j < body.count && isDigit(body[j]) { (j, mantissa) = (j + 1, mantissa + 1) }
        if j < body.count && body[j] == "." {
            j += 1
            while j < body.count && isDigit(body[j]) { (j, mantissa) = (j + 1, mantissa + 1) }
        }
        guard mantissa > 0 else { return nil }
        if j == body.count { return decimalDouble(sign + string(body)) }
        guard body[j] == "e" || body[j] == "E" else { return nil }
        j += 1
    }
    if j < body.count && (body[j] == "+" || body[j] == "-") { j += 1 }
    let exponent = j
    while j < body.count && isDigit(body[j]) { j += 1 }
    guard j > exponent, j == body.count else { return nil }
    return decimalDouble(sign + string(body))
}

// Kotlin's `Double.toInt()`: towards zero, NaN to 0, and the ends of a 32-bit Int past them
private func kotlinToInt(_ x: Double) -> Int {
    if x.isNaN { return 0 }
    return Int(min(max(x, Double(Int32.min)), Double(Int32.max)).rounded(.towardZero))
}

// Kotlin's `roundToInt()`: to the nearest, a half up
private func roundToInt(_ x: Double) -> Int {
    let down = x.rounded(.down)
    return kotlinToInt(x - down >= 0.5 ? down + 1 : down)
}

private func roundToInt(_ x: Float) -> Int { roundToInt(Double(x)) }

extension Array where Element == Unicode.Scalar {
    fileprivate func at(_ i: Int) -> Unicode.Scalar? { i >= 0 && i < count ? self[i] : nil }

    // The literals it is matched against are ASCII, read as bytes, as a long sheet asks for many of them
    fileprivate func has(_ prefix: StaticString, at i: Int, ignoringCase: Bool = false, ignoringASCIICase: Bool = false)
        -> Bool
    {
        let n = prefix.utf8CodeUnitCount
        if i < 0 || i + n > count { return false }
        let bytes = prefix.utf8Start
        for k in 0..<n {
            let c = Unicode.Scalar(bytes[k])
            let d = self[i + k]
            if c == d { continue }
            if ignoringCase && sameIgnoringCase(c, d) { continue }
            if ignoringASCIICase && d.isASCII && c.properties.lowercaseMapping == d.properties.lowercaseMapping {
                continue
            }
            return false
        }
        return true
    }

    // Whether `infix` is anywhere in it
    fileprivate func containsText(_ infix: StaticString) -> Bool {
        findText(infix, from: 0) != nil
    }

    fileprivate func hasSuffix(_ suffix: StaticString) -> Bool {
        let p = suffix.utf8CodeUnitCount
        return p <= count && has(suffix, at: count - p)
    }

    fileprivate func find(_ c: Unicode.Scalar, from: Int) -> Int? {
        var i = Swift.max(from, 0)
        while i < count {
            if self[i] == c { return i }
            i += 1
        }
        return nil
    }

    fileprivate func findText(_ s: StaticString, from: Int) -> Int? {
        let p = s.utf8CodeUnitCount
        var i = Swift.max(from, 0)
        while i + p <= count {
            if has(s, at: i) { return i }
            i += 1
        }
        return nil
    }
}

/// text, a decimal number as Kotlin's toDouble() reads one, as a Double. Swift 6.4's Double(String) gives nil for a
/// text of tens of thousands of digits, where Kotlin reads its value, so such a number is read again from its first 40
/// significant digits and its exponent: past them a Double holds nothing more.
func decimalDouble(_ text: String) -> Double? {
    if let value = Double(text) { return value }
    var rest = Substring(text)
    var sign = ""
    if let first = rest.first, first == "+" || first == "-" {
        sign = String(first)
        rest = rest.dropFirst()
    }
    let isDigit: (Character) -> Bool = { $0.isASCII && $0.isNumber }
    let whole = rest.prefix(while: isDigit)
    rest = rest.dropFirst(whole.count)
    var fraction = Substring()
    if rest.first == "." {
        rest = rest.dropFirst()
        fraction = rest.prefix(while: isDigit)
        rest = rest.dropFirst(fraction.count)
    }
    guard !whole.isEmpty || !fraction.isEmpty else { return nil }
    var exponent = 0
    if let e = rest.first, e == "e" || e == "E" {
        rest = rest.dropFirst()
        var negative = false
        if let s = rest.first, s == "+" || s == "-" {
            negative = s == "-"
            rest = rest.dropFirst()
        }
        let digits = rest.prefix(while: isDigit)
        guard !digits.isEmpty else { return nil }
        rest = rest.dropFirst(digits.count)
        // Far past where a Double is 0 or infinite, so a longer exponent changes nothing
        exponent = Int(digits.suffix(9)) ?? 0
        if digits.dropLast(9).contains(where: { $0 != "0" }) { exponent = 999_999_999 }
        if negative { exponent = -exponent }
    }
    guard rest.isEmpty else { return nil }
    let significant = (whole + fraction).drop { $0 == "0" }
    if significant.isEmpty { return Double(sign + "0") }
    let kept = significant.prefix(40)
    let scale = exponent - fraction.count + (significant.count - kept.count)
    return Double(sign + kept + "e" + String(min(max(scale, -999_999), 999_999)))
}
