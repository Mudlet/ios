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

    /// From (x1, y1) to (x2, y2), in fractions of the box; stops are positions from 0 to 1 and their colours
    public struct Gradient: Sendable, Hashable {
        public var x1: Float
        public var y1: Float
        public var x2: Float
        public var y2: Float
        public var stops: [Stop]

        public init(_ x1: Float, _ y1: Float, _ x2: Float, _ y2: Float, stops: [Stop]) {
            self.x1 = x1
            self.y1 = y1
            self.x2 = x2
            self.y2 = y2
            self.stops = stops
        }
    }

    public struct Stop: Sendable, Hashable {
        public var position: Float
        public var argb: Int

        public init(_ position: Float, _ argb: Int) {
            self.position = position
            self.argb = argb
        }
    }
}

/// Four lengths in Mudlet's pixels, as CSS gives `padding` and `margin`
public struct Edges: Sendable, Hashable {
    public static let zero = Edges(0, 0, 0, 0)

    public var top: Float
    public var right: Float
    public var bottom: Float
    public var left: Float

    public init(_ top: Float, _ right: Float, _ bottom: Float, _ left: Float) {
        self.top = top
        self.right = right
        self.bottom = bottom
        self.left = left
    }
}

/// What the app draws of a label's style sheet: the subset of Qt's style sheets for a `QLabel` that Geyser and scripts
/// write, made by parse. Lengths are in Mudlet's pixels, colours 0xAARRGGBB; nil is what the sheet did not set.
public struct LabelStyle: Sendable, Hashable {
    public var background: LabelFill?
    public var color: Int?
    public var borderWidth: Float
    /// Qt draws a border only with a style; any but `none` is drawn solid
    public var borderStyled: Bool
    /// Nil where the sheet names none, which Android draws in the text's colour and Qt black (Android's
    /// docs/divergences.md). One named that Qt reads no colour off, such as `none`, it draws in the sheet's color, and
    /// without one not at all, as of reads it.
    public var borderColor: Int?
    public var borderRadius: Float
    public var padding: Edges
    public var margin: Edges
    public var fontSizePx: Float?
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
        background: LabelFill? = nil, color: Int? = nil, borderWidth: Float = 0, borderStyled: Bool = false,
        borderColor: Int? = nil, borderRadius: Float = 0, padding: Edges = .zero, margin: Edges = .zero,
        fontSizePx: Float? = nil, fontWeight: Int? = nil, italic: Bool? = nil, fontFamily: String? = nil,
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

    /// The width of the border drawn: none without a style, nor where the widget keeps its nativeFrame, which Qt
    /// leaves no room for and draws no other edge of without a background (Android's docs/divergences.md)
    public var drawnBorderWidth: Float {
        borderStyled && !nativeFrame ? borderWidth : 0
    }

    /// Whether the widget keeps its native frame, as Qt's `hasNativeBorder()` has it with a radius: no style for the
    /// border's top edge but `native`, no radius, and no `border-image`. A button draws its desktop frame then, and a
    /// label or a bar, which have none, draw no border.
    public var nativeFrame: Bool {
        nativeBorder && !rounded && borderImage == nil
    }

    /// Whether the sheet draws the label's box itself, as Qt counts it for a `QLabel` (its `hasDrawable()`): with a
    /// background, an image, or a border that is not the native frame. The desktop fills a label with the colour
    /// `setBackgroundColor()` gave it only where its sheet does not.
    public var drawsBox: Bool {
        background != nil || backgroundImage != nil || image || !nativeFrame
    }

    /// This sheet with its background and color as a pair, for a widget that draws them over the opaque under: where
    /// it sets only one, the other is white or black, whichever contrasts more with it, not the widget's own, which
    /// could be as dark or as light. A background is judged as drawn, at its alpha over under. A colour of alpha 0
    /// (`transparent`), background or text, draws nothing, so it counts as not set, in every case: text over a
    /// transparent background gets the background its colour would get alone, as on the desktop what shows through is
    /// whatever is under the widget, for which under only stands in; a background with transparent text gets the text
    /// that contrasts with it; and transparent text with no background is left out, for the widget's own colour. The
    /// desktop draws such text as nothing; here it is not hidden, so that a line keeps what is typed in it seen.
    public func paired(under: Int) -> LabelStyle {
        // White where it contrasts at least as much as black, as the desktop's `TConsole::updateScrollBarStyle()`
        // picks its scroll bar's thumb: the two contrast equally at 0.1791
        func contrasting(_ rgb: Int) -> Int {
            Float(MapBehindText.luminance(rgb)) <= 0.1791 ? 0xFFFF_FFFF : 0xFF00_0000
        }
        let text = color.flatMap { $0 >> 24 & 0xFF != 0 ? $0 : nil }
        let fill = background.map(Self.colour).flatMap { $0 >> 24 & 0xFF != 0 ? $0 : nil }
        var style = self
        if let text, fill == nil {
            style.background = .solid(contrasting(text))
        } else if text == nil, let fill {
            style.color = contrasting(MapBehindText.blend(under: under, over: fill, alpha: Float(fill >> 24 & 0xFF) / 255))
        } else {
            style.color = text
        }
        return style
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

    /// Mudlet's pixels per point, at the 96 dots per inch Qt takes
    public static let pxPerPt: Float = 96 / 72

    /// No length of a sheet's is longer than this, in Mudlet's pixels: past the side of any screen the app has
    public static let maxLength: Float = 4096

    // Mudlet's `TLabel` is a `QLabel` with its own `Q_OBJECT`, so Qt's selectors match it by each class it inherits,
    // and by `.TLabel`, the class it is
    @usableFromInline static let labelSelectors: Set<String> = ["TLabel", ".TLabel", "QLabel", "QFrame", "QWidget", "QObject", "*"]

    /// The rules of a text box's sheet that apply to it: Mudlet's `TTextBox` is a `QPlainTextEdit` as its `TLabel` is a
    /// `QLabel`
    public static let textBoxSelectors: Set<String> = [
        "TTextBox", ".TTextBox", "QPlainTextEdit", "QAbstractScrollArea", "QFrame", "QWidget", "QObject", "*",
    ]

    /// The rules of a command line's sheet that apply to it: Mudlet's `TCommandLine` is a `QPlainTextEdit` too
    public static let commandLineSelectors: Set<String> = [
        "TCommandLine", ".TCommandLine", "QPlainTextEdit", "QAbstractScrollArea", "QFrame", "QWidget", "QObject", "*",
    ]

    /// The label's own sheet: its bare declarations and those of the rules that name a `TLabel` by one of its classes
    /// or by `*`, each over those Qt ranks under it (declarations). A rule with any other selector, a state or a
    /// sub-control is skipped, as is a declaration the app does not draw. With selectors textBoxSelectors or
    /// commandLineSelectors, a text box's or a command line's sheet, the same way.
    public static func parse(_ sheet: String, selectors: Set<String> = labelSelectors) -> LabelStyle {
        of(declarations(sheet, selectors: selectors))
    }

    /// declarations, each over those before it, over start. A border colour they name that Qt reads no colour off is
    /// drawn in the color the result ends with, and start's border colour is taken as it is, so the declarations Qt
    /// cascades together, a bar's and its button's, go in one call, not one call's result as another's start.
    public static func of(_ declarations: [Declaration], start: LabelStyle = LabelStyle()) -> LabelStyle {
        // Whether the border's colour was last named as one Qt reads no colour off. Qt then draws it in the `color`
        // the sheet ends with, which may come after it
        var unread = false
        var style = start
        for declaration in declarations {
            let value = KotlinText.units(declaration.value)
            style = style.with(declaration.property, value)
            switch declaration.property {
            case "border-color": unread = style.borderColor == nil
            case "border": unread = style.borderColor == nil && borderParts(value).colour != nil
            default: break
            }
        }
        if unread { style.borderColor = style.color ?? 0 }
        return style
    }

    /// Whether value has a `#` and a name that is not a colour outside its parentheses and quotes, which stops Qt
    /// reading the value, so that it passes over the whole declaration
    static func hasUnreadableHex(_ value: Units) -> Bool {
        var depth = 0
        var quote: UInt16?
        var i = 0
        while i < value.count {
            let c = value[i]
            if let q = quote {
                if c == u("\\") {
                    i += 1
                } else if c == q {
                    quote = nil
                }
            } else if c == u("\"") || c == u("'") {
                quote = c
            } else if c == u("(") {
                depth += 1
            } else if c == u(")") {
                depth -= 1
            } else if c == u("#") && depth == 0 {
                let end = nameEnd(value, i + 1)
                if end > i + 1 && CssColor.parse(Array(value[i..<end])) == nil { return true }
                i = end - 1
            }
            i += 1
        }
        return false
    }

    /// The declarations of sheet that apply to a label, or selectors' widget, in the order Qt ranks them, so each
    /// overrides those before it: a rule with more pseudo-states and classes (`.QPushButton`) after one with fewer,
    /// then one naming a type after one for `*`, and in order where they tie. A rule with pseudo-states applies where
    /// the widget is in each one named (`:checked`) and not in each one negated (`:!checked`), by states, the states
    /// it is or is not in by name; one naming a state not in states is skipped.
    ///
    /// The sheet is read as Qt reads a widget's: as rules, up to the first thing in it that is not one, and where there
    /// is such a thing, once more as the block of a `*` rule, which is how bare declarations apply. So a sheet of rules
    /// loses what follows them, and one that starts with bare declarations its rules.
    public static func declarations(_ sheet: String, selectors: Set<String> = labelSelectors, states: [String: Bool] = [:]) -> [Declaration] {
        var rules: [Rule] = []
        let units = KotlinText.units(sheet)
        // Scanned apart, as an unclosed comment keeps the last character of what is scanned: here the closing brace
        let read = readRules(scanned(units), &rules) || readRules(scanned(KotlinText.units("* {") + units + [u("}")]), &rules)
        // Rules Qt could read neither way it never puts in order, and of two that rank the same the first then wins
        let ordered = read ? rules : rules.reversed()
        let ranked: [(rank: Int, declarations: [Declaration])] = ordered.compactMap { rule in
            rule.selectors.compactMap { specificity($0, selectors, states) }.max().map { ($0, rule.declarations) }
        }
        // Stable, as Kotlin's sortedBy is
        return ranked.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.flatMap(\.element.declarations)
    }

    struct Rule {
        var selectors: [String]
        var declarations: [Declaration]
    }

    /// `a: b; c: d`, as a style sheet's block or a rich text's `style` attribute has them
    public static func parseDeclarations(_ block: String) -> [Declaration] {
        splitTopLevel(KotlinText.units(block), u(";")).compactMap { declaration in
            let colon = KotlinText.indexOf(declaration, u(":"))
            if colon <= 0 { return nil }
            let property = KotlinText.lowercase(KotlinText.trim(Array(declaration[..<colon])))
            let value = KotlinText.trim(KotlinText.removeSuffix(KotlinText.trim(Array(declaration[(colon + 1)...])), "!important"))
            return property.isEmpty || value.isEmpty ? nil : Declaration(String(units: property), String(units: value))
        }
    }

    /// A length in Mudlet's pixels: `px` or none, or `pt` at Qt's 96 dots per inch, maxLength at most either way; nil
    /// for another unit, or for what is not a length
    public static func length(_ value: String) -> Float? {
        length(KotlinText.units(value))
    }

    static func length(_ value: Units) -> Float? {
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
    /// Nil for a number with no unit or another, also with a space before the unit, which Qt takes for no size, and
    /// for a size of 0 or less, which would hide the text: Qt keeps the size it had.
    public static func fontSize(_ value: String) -> Float? {
        fontSize(KotlinText.units(value))
    }

    static func fontSize(_ value: Units) -> Float? {
        let size = KotlinText.lowercase(KotlinText.trim(value))
        // To Qt a space ends the number, which then has no unit
        if size.contains(where: KotlinText.isWhitespace) || !(KotlinText.endsWith(size, "px") || KotlinText.endsWith(size, "pt")) { return nil }
        guard let pixels = length(size) else { return nil }
        let px = KotlinText.endsWith(size, "px") ? Float(KotlinText.round(pixels)) : pixels
        return px > 0 ? px : nil
    }

    /// A CSS `font-weight`: a keyword or a number from 100 to 900
    public static func fontWeight(_ value: String) -> Int? {
        fontWeight(KotlinText.units(value))
    }

    static func fontWeight(_ value: Units) -> Int? {
        let v = KotlinText.lowercase(KotlinText.trim(value))
        switch String(units: v) {
        case "normal": return 400
        case "bold", "bolder": return 700
        case "lighter": return 300
        default: return KotlinText.toInt(v).flatMap { (1...1000).contains($0) ? $0 : nil }
        }
    }

    /// text split at each separator outside parentheses and quotes, the parts trimmed and the empty ones dropped
    public static func splitTopLevel(_ text: String, _ separator: Character) -> [String] {
        splitTopLevel(KotlinText.units(text), UInt16(separator.utf16.first!)).map { String(units: $0) }
    }

    static func splitTopLevel(_ text: Units, _ separator: UInt16) -> [Units] {
        topLevelParts(text, separator).map { KotlinText.trim($0, isSpace) }.filter { !$0.isEmpty }
    }

    // value where it is one value, as Qt's declarations of one colour take
    static func single(_ value: Units) -> Units? {
        [u(" "), u(","), u("/")].allSatisfy { splitTopLevel(value, $0).count == 1 } ? value : nil
    }
}

// The scanner and parser, as Qt's `QCss::Scanner` and `QCss::Parser` read a sheet
extension LabelStyle {
    /// text as Qt's parser gets it from its scanner, which reads nothing after a character outside a string that
    /// starts none of its tokens, such as a `?`, an `&` or an accented letter of Latin-1, as an unquoted file name may
    /// have: so the rule it is in is lost, and the rules after it. A comment is read as a space, and one with no end
    /// takes all but the text's last character. Before that, as Qt's `Scanner::preprocess()`, a `\` and up to 6 hex
    /// digits after it, of a number that fits 16 bits, are the character they number, so `\3b` is a `;`; any other
    /// escape stays as it is, a character of the name or string it is in.
    private static func scanned(_ sheet: Units) -> Units {
        let text = hexEscapesReplaced(sheet)
        var out = Units()
        out.reserveCapacity(text.count)
        var i = 0
        while i < text.count {
            let c = text[i]
            // Most of a sheet: what neither stops the scanner nor starts a string, a comment, an escape or a number
            if c >= 0x100 || (c < 0x80 && passes[Int(c)]) {
                out.append(c)
                i += 1
                continue
            }
            let stops: Bool
            if c == u("\"") || c == u("'") {
                let end = stringEnd(text, i)
                // What ends it short, a NUL or an escape of nothing, the scanner then stops at
                out += text[i..<end]
                i = end
                continue
            } else if c == u("/") && KotlinText.startsWith(text, "/*", at: i) {
                let close = KotlinText.indexOf(text, "*/", from: i + 2)
                out.append(u(" "))
                i = close >= 0 ? close + 2 : max(i + 2, text.count - 1)
                continue
            } else if c == u("\\") {
                stops = escapeLength(text, i) == 0
            } else if c < u(" ") {
                stops = !isSpace(c)
            } else if c == u("<") {
                // A `<` starts only HTML's comment mark
                stops = !KotlinText.startsWith(text, "<!--", at: i)
            } else if (0x7F...0xFF).contains(c) || c == u("$") || c == u("&") || c == u("?") || c == u("^") || c == u("`") {
                stops = true
            } else if c == u("%") {
                // A percentage is a number's, which no name runs into; a `#` starts a colour or an object's name, an
                // `@` a keyword
                var start = i
                while start > 0 && (KotlinText.isAsciiDigit(text[start - 1]) || text[start - 1] == u(".")) { start -= 1 }
                // A `-` before the number is its sign, or one of a name's after a name's character
                let name = start > 0 && isNameChar(text[start - 1]) && (text[start - 1] != u("-") || (start > 1 && isNameChar(text[start - 2])))
                stops = start == i || name
            } else if c == u("#") {
                stops = nameUnit(text, i + 1) == 0
            } else if c == u("@") {
                stops = !startsName(text, i + 1)
            } else {
                stops = false
            }
            if stops { break }
            if nameUnit(text, i) == 2 {
                out += [c, text[i + 1]]
                i += 2
            } else {
                out.append(c)
                i += 1
            }
        }
        return out
    }

    // Qt's `Scanner::preprocess()`: a `\` and up to 6 hex digits after it, of a number that fits 16 bits, are replaced
    // with that character, which is not read as the start of another escape
    private static func hexEscapesReplaced(_ text: Units) -> Units {
        if !text.contains(u("\\")) { return text }
        var out = Units()
        out.reserveCapacity(text.count)
        var i = 0
        while i < text.count {
            if text[i] != u("\\") {
                out.append(text[i])
                i += 1
                continue
            }
            var end = i + 1
            // Qt counts a seventh digit, which then stays
            while end < text.count && end - i <= 7 && isHexDigit(text[end]) { end += 1 }
            let digits = min(end - i - 1, 6)
            let code = digits == 0 ? nil : Int(String(units: text[(i + 1)..<(i + 1 + digits)]), radix: 16).flatMap { $0 <= 0xFFFF ? $0 : nil }
            if let code {
                out.append(UInt16(code))
                i += 1 + digits
            } else {
                out.append(u("\\"))
                i += 1
            }
        }
        return out
    }

    /// Adds the rules text starts with to rules, as Qt's parser reads them; false where it stops at what is not one
    private static func readRules(_ text: Units, _ rules: inout [Rule]) -> Bool {
        guard var i = skipPrelude(text) else { return false }
        while true {
            i = skipGap(text, i)
            if i >= text.count { break }
            if text[i] == u("@") {
                guard let end = skipAtRule(text, i) else { return false }
                i = end
                continue
            }
            let open = KotlinText.indexOf(text, u("{"), from: i)
            if open < 0 { return false }
            guard let group = selectorGroup(text, i, open), let (declarations, end) = readBlock(text, open + 1) else { return false }
            rules.append(Rule(selectors: group.map { String(units: unescaped($0)) }, declarations: declarations))
            i = skipSpace(text, end)
        }
        return true
    }

    // The selectors from from to to in text, split at their commas; nil where Qt reads no selector there
    private static func selectorGroup(_ text: Units, _ from: Int, _ to: Int) -> [Units]? {
        let group = KotlinText.split(Array(text[from..<to]), u(",")).map { KotlinText.trim($0, isSpace) }
        return group.allSatisfy(isSelector) ? group : nil
    }

    /// Where the charset and the imports at the start of text end, as Qt's `Parser::parse()` reads them; nil where Qt
    /// stops at one. The charset counts only as the very first thing, and neither changes what is drawn.
    private static func skipPrelude(_ text: Units) -> Int? {
        var i = 0
        if text.first == u("@") && keywordEndsWith(text, 0, "charset") {
            guard let end = matchCharset(text, nameEnd(text, 1)) else { return nil }
            i = end
        }
        i = skipGap(text, i)
        while i < text.count && text[i] == u("@") && keywordEndsWith(text, i, "import") {
            guard let end = matchImport(text, nameEnd(text, i + 1)) else { return nil }
            i = skipGap(text, end)
        }
        return i
    }

    // Whether the keyword that starts at at in text ends with suffix, in lower case
    private static func keywordEndsWith(_ text: Units, _ at: Int, _ suffix: String) -> Bool {
        let end = nameEnd(text, at + 1)
        // A sheet of many keywords is read without a copy of each, where lower case is ASCII's
        var plain = true
        for i in (at + 1)..<end where text[i] == 0x5C || text[i] >= 0x80 {
            plain = false
            break
        }
        if plain {
            var i = end - suffix.utf16.count
            if i <= at { return false }
            for c in suffix.utf16 {
                let unit = text[i]
                if (unit >= u("A") && unit <= u("Z") ? unit + 0x20 : unit) != c { return false }
                i += 1
            }
            return true
        }
        return KotlinText.endsWith(KotlinText.lowercase(unescaped(Array(text[(at + 1)..<end]))), suffix)
    }

    /// Where the rule of a keyword that starts at at in text ends, as Qt skips one: a block of rules for media, a page's
    /// block of declarations, and any other keyword up to the end of its block; nil where Qt stops at it. Qt tells
    /// media and a page by how the keyword ends, and matches no widget by what is in them.
    private static func skipAtRule(_ text: Units, _ at: Int) -> Int? {
        let end = nameEnd(text, at + 1)
        // Looked for only where the keyword has a block, as a sheet of many other keywords would take its square
        func open() -> Int { KotlinText.indexOf(text, u("{"), from: end) }
        if keywordEndsWith(text, at, "media") {
            let open = open()
            if open < 0 || !matchesMedia(Array(text[end..<open])) { return nil }
            var i = skipSpace(text, open + 1)
            while i < text.count && text[i] != u("}") {
                let brace = KotlinText.indexOf(text, u("{"), from: i)
                if brace < 0 || selectorGroup(text, i, brace) == nil { return nil }
                guard let (_, after) = readBlock(text, brace + 1) else { return nil }
                i = skipSpace(text, after)
            }
            return i < text.count ? skipSpace(text, i + 1) : nil
        }
        if keywordEndsWith(text, at, "page") {
            let open = open()
            guard open >= 0, matchesPage(Array(text[end..<open])), let (_, after) = readBlock(text, open + 1, strict: true) else { return nil }
            return skipSpace(text, after)
        }
        let (closed, after) = until(text, at, u("}"))
        return closed ? skipSpace(text, after) : nil
    }

    /// The declarations of the block that starts at start in text, after its brace, and where the block ends, as Qt's
    /// `Parser::parseRuleset()` reads one; nil where Qt drops the rule and all after it. A declaration is a name, a
    /// colon and a value, and after it comes a `;` or the closing brace; where what comes is neither, Qt drops the
    /// rule. What starts with a name and is not a declaration is skipped up to the next `;` outside braces, brackets
    /// and parentheses, and where the block has none, it ends there, with what it had. A strict block, a page's, skips
    /// nothing: Qt drops it and all after it instead.
    private static func readBlock(_ text: Units, _ start: Int, strict: Bool = false) -> ([Declaration], Int)? {
        var declarations: [Declaration] = []
        // Found once, as each declaration skipped asks for it, so a block of many takes as long as it is long
        var foundEnd: (Bool, Int)?
        func blockEnd() -> (Bool, Int) {
            if let foundEnd { return foundEnd }
            let end = until(text, start, u("}"), braces: 1)
            foundEnd = end
            return end
        }
        var i = start
        while true {
            i = skipSpace(text, i)
            // A name with a `(` after it is a function's, which Qt does not take for a declaration's
            if startsName(text, i) && at(text, nameEnd(text, i)) != u("(") {
                let end = readDeclaration(text, i, &declarations)
                if end < 0 {
                    if strict { return nil }
                    // Qt counts the braces from the one just before what it skips, so right after the block's own
                    // brace no `;` in the block ends the skipping. One past the block's end would end the block all
                    // the same, so the search stops there, and a sheet of many such blocks is read in one pass
                    let (closed, afterBlock) = blockEnd()
                    let (semicolon, afterIt) = until(text, i, u(";"), braces: text[i - 1] == u("{") ? 1 : 0, to: afterBlock)
                    if !semicolon || afterIt >= afterBlock { return closed ? (declarations, afterBlock) : nil }
                    i = afterIt - 1
                } else {
                    i = end
                }
            }
            if i < text.count && text[i] == u(";") { i += 1 } else { break }
        }
        return i < text.count && text[i] == u("}") ? (declarations, i + 1) : nil
    }

    /// Adds the declaration that starts at start in text to declarations and gives where it ends, or -1 for what Qt
    /// does not read as one: no colon after the name, or no value. The value ends where Qt's does, at what is no part
    /// of one: a `;`, a brace, a colon, and so on.
    private static func readDeclaration(_ text: Units, _ start: Int, _ declarations: inout [Declaration]) -> Int {
        var i = nameEnd(text, start)
        let property = KotlinText.lowercase(unescaped(Array(text[start..<i])))
        i = skipSpace(text, i)
        if i >= text.count || text[i] != u(":") { return -1 }
        let valueStart = skipSpace(text, i + 1)
        i = valueStart
        scan: while i < text.count {
            let c = text[i]
            let next = at(text, i + 1)
            if c == u("\"") || c == u("'") {
                // A string with no closing quote on its line is no part of a value
                let end = stringEnd(text, i)
                if end - i < 2 || text[end - 1] != c { break }
                i = end
            } else if c == u("#") {
                // A colour, or nothing Qt reads
                let end = nameEnd(text, i + 1)
                if !hexLengths.contains(end - i - 1) || text[(i + 1)..<end].contains(where: { !isHexDigit($0) }) { return -1 }
                i = end
            } else if (c == u("+") || (c == u("-") && (i == valueStart || !isNameChar(text[i - 1])) && !startsName(text, i)))
                && !(next.map { KotlinText.isAsciiDigit($0) || $0 == u(".") } ?? false) {
                // A sign is a number's, and a `-` starts a name too where no name goes on through it
                return -1
            } else if c == u("\\") {
                // An escaped character is one of a name's, whatever it is
                i += 2
            } else if c == u("(") && i > valueStart && isNameChar(text[i - 1]) {
                // A function's arguments, to its closing parenthesis
                let (closed, after) = until(text, i + 1, u(")"), parentheses: 1)
                if !closed { return -1 }
                i = after
            } else if valueEnds.contains(c) || (c == u(".") && !(next.map(KotlinText.isAsciiDigit) ?? false)) {
                break scan
            } else {
                i += 1
            }
        }
        i = min(i, text.count)
        let value = KotlinText.trim(Array(text[valueStart..<i]), isSpace)
        if value.isEmpty || value[0] == u(",") || value[0] == u("/") { return -1 }
        if i < text.count && text[i] == u("!") {
            let word = skipSpace(text, i + 1)
            if KotlinText.startsWith(text, "important", at: word, ignoreCase: true) { i = skipSpace(text, word + 9) }
        }
        declarations.append(Declaration(String(units: property), String(units: unescaped(value))))
        return i
    }

    /// Whether there is a target from from on in text that is outside braces, brackets and parentheses, counted from
    /// braces and parentheses open ones, and the place after it; else where the search stopped, which is at one closed
    /// that was not open, or at to. As Qt's `Parser::until()`.
    static func until(_ text: Units, _ from: Int, _ target: UInt16, braces: Int = 0, parentheses: Int = 0, to: Int? = nil) -> (Bool, Int) {
        let to = to ?? text.count
        var brace = braces
        var bracket = 0
        var parenthesis = parentheses
        var i = from
        while i < to {
            let c = text[i]
            i += 1
            switch c {
            case u("{"): brace += 1
            case u("}"): brace -= 1
            case u("["): bracket += 1
            case u("]"): bracket -= 1
            case u("("): parenthesis += 1
            case u(")"): parenthesis -= 1
            case u("\""), u("'"): i = stringEnd(text, i - 1)
            case u("\\"): i += 1
            default: break
            }
            if c == target && brace <= 0 && bracket <= 0 && parenthesis <= 0 { return (true, i) }
            if brace < 0 || bracket < 0 || parenthesis < 0 { return (false, i - 1) }
        }
        return (false, i)
    }

    /// Where the string that starts at start in text ends: after its closing quote, or where Qt's string with no
    /// closing quote ends, at the end of its line or at what Qt reads nothing after, a NUL or a `\` at the end of the
    /// text. A `\` and the character after it, a line's end too, are a character of the string.
    private static func stringEnd(_ text: Units, _ start: Int) -> Int {
        var i = start + 1
        while i < text.count && text[i] != text[start] && !isLineEnd(text[i]) && text[i] != 0 {
            if text[i] == u("\\") {
                if i + 1 >= text.count || text[i + 1] == 0 { return i }
                i += 1
            }
            i += 1
        }
        return i < text.count && text[i] == text[start] ? i + 1 : i
    }

    private static func skipSpace(_ text: Units, _ from: Int) -> Int {
        var i = from
        while i < text.count && isSpace(text[i]) { i += 1 }
        return i
    }

    // Past the spaces and HTML's comment marks, `<!--` and `-->`, which Qt passes over between rules
    private static func skipGap(_ text: Units, _ from: Int) -> Int {
        var i = from
        while true {
            i = skipSpace(text, i)
            if KotlinText.startsWith(text, "<!--", at: i) {
                i += 4
            } else if KotlinText.startsWith(text, "-->", at: i) {
                i += 3
            } else {
                return i
            }
        }
    }

    private static func at(_ text: Units, _ i: Int) -> UInt16? {
        i >= 0 && i < text.count ? text[i] : nil
    }

    // The ASCII characters the scanner passes as they are
    private static let passes: [Bool] = (0..<128).map { c in
        if c < 0x20 { return [0x09, 0x0A, 0x0C, 0x0D].contains(c) }
        return c != 0x7F && !"\"'/\\<%#@$&?^`".utf16.contains(UInt16(c))
    }

    // Qt's space, and no other: to Qt one of Unicode's other spaces is a character of a name
    static func isSpace(_ c: UInt16) -> Bool {
        c == 0x20 || c == 0x09 || isLineEnd(c)
    }

    // What ends a line to Qt, and so a string with no closing quote
    private static func isLineEnd(_ c: UInt16) -> Bool {
        c == 0x0A || c == 0x0D || c == 0x0C
    }

    private static func isHexDigit(_ c: UInt16) -> Bool {
        (c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x66) || (c >= 0x41 && c <= 0x46)
    }

    // Qt counts any character from U+0100 up as a name's, a letter or not
    private static func isNameChar(_ c: UInt16) -> Bool {
        (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || (c >= 0x30 && c <= 0x39) || c == 0x5F || c == 0x2D || c >= 0x100
    }

    /// How many characters of text from at are one of a name's: 2 for an escape, 1 for another, else 0
    private static func nameUnit(_ text: Units, _ at: Int) -> Int {
        if at >= text.count { return 0 }
        let c = text[at]
        if c == 0x5C { return escapeLength(text, at) }
        return isNameChar(c) ? 1 : 0
    }

    // An escape is a `\` and any character but a line's end or, as those Qt has read already, a hex digit; Qt's
    // scanner reads nothing after any other `\`
    private static func escapeLength(_ text: Units, _ at: Int) -> Int {
        guard let next = self.at(text, at + 1) else { return 0 }
        return isLineEnd(next) || next == 0 || isHexDigit(next) ? 0 : 2
    }

    // Where the name that starts at start in text ends
    private static func nameEnd(_ text: Units, _ start: Int) -> Int {
        var i = start
        while true {
            let unit = nameUnit(text, i)
            if unit == 0 { return i }
            i += unit
        }
    }

    // A name starts with a letter, a `_`, an escape or a character from U+0100 up, after a `-` or not
    private static func startsName(_ text: Units, _ at: Int) -> Bool {
        let i = at < text.count && text[at] == u("-") ? at + 1 : at
        return nameUnit(text, i) > 0 && text[i] != u("-") && !KotlinText.isAsciiDigit(text[i])
    }

    // text with each escape's `\` taken away, as Qt reads a name, a string or a value
    private static func unescaped(_ text: Units) -> Units {
        if !text.contains(u("\\")) { return text }
        var out = Units()
        out.reserveCapacity(text.count)
        var i = 0
        while i < text.count {
            if text[i] == u("\\") && i + 1 < text.count { i += 1 }
            out.append(text[i])
            i += 1
        }
        return out
    }

    /// How selector ranks among the rules that apply to a widget of selectors in states, as Qt counts it: ten for each
    /// pseudo-state or class (`.QPushButton`), one for a type; nil where it does not apply to it
    private static func specificity(_ selector: String, _ selectors: Set<String>, _ states: [String: Bool]) -> Int? {
        let units = KotlinText.units(selector)
        if KotlinText.contains(units, "::") { return nil }
        // Not trimmed: a space before a colon is Qt's descendant, and an escaped one a name's
        let parts = KotlinText.split(units, u(":"))
        let pseudo = parts.dropFirst()
        // `:checked` alone is `*:checked`
        let type = parts[0].isEmpty ? (pseudo.isEmpty ? nil : "*") : String(units: parts[0])
        guard let type, selectors.contains(type) else { return nil }
        for state in pseudo {
            let negated = state.first == u("!")
            guard let inState = states[String(units: KotlinText.lowercase(KotlinText.removePrefix(state, "!")))] else { return nil }
            if inState == negated { return nil }
        }
        let typeRank = type == "*" ? 0 : type.utf16.first == u(".") ? 10 : 1
        return pseudo.count * 10 + typeRank
    }

    // What ends a declaration's value to Qt, besides the `;` and the brace that may follow it, and a `.` that starts
    // no number
    private static let valueEnds = Set(";{}:!*=[]>~|@()".utf16)

    // The digits of a colour Qt reads after a `#`
    private static let hexLengths: Set<Int> = [3, 6, 8, 9, 12]

    // Qt's repeats, which its `background` shorthand passes over
    private static let repeats: Set<String> = ["no-repeat", "repeat-x", "repeat-xy", "repeat-y"]
    private static let borderStyles: Set<String> = [
        "none", "solid", "dashed", "dotted", "double", "groove", "ridge", "inset", "outset", "dot-dash", "dot-dot-dash",
    ]
}

// What Android's regular expressions match, scanned by hand: each a run that cannot match more by giving back what it
// took, so none backtracks
extension LabelStyle {
    // `[ \t\n\r\f]`
    private static func isWS(_ c: UInt16) -> Bool {
        isSpace(c)
    }

    private static func skipWS(_ s: Units, _ from: Int) -> Int {
        var i = from
        while i < s.count && isWS(s[i]) { i += 1 }
        return i
    }

    // `[A-Za-z_-][\w-]*` from at, where it ends
    private static func matchIdent(_ s: Units, _ at: Int) -> Int? {
        func letter(_ c: UInt16) -> Bool { (c >= u("a") && c <= u("z")) || (c >= u("A") && c <= u("Z")) || c == u("_") || c == u("-") }
        guard at < s.count, letter(s[at]) else { return nil }
        var i = at + 1
        while i < s.count && (letter(s[i]) || KotlinText.isAsciiDigit(s[i])) { i += 1 }
        return i
    }

    // `IDENT(?:WS,WS IDENT)*+`
    private static func matchMediaList(_ s: Units, _ at: Int) -> Int? {
        guard var i = matchIdent(s, at) else { return nil }
        while true {
            let comma = skipWS(s, i)
            guard comma < s.count, s[comma] == u(","), let end = matchIdent(s, skipWS(s, comma + 1)) else { return i }
            i = end
        }
    }

    // The media a rule of media names: `WS MEDIA_LIST WS`, all of s
    private static func matchesMedia(_ s: Units) -> Bool {
        guard let end = matchMediaList(s, skipWS(s, 0)) else { return false }
        return skipWS(s, end) == s.count
    }

    // A page's pseudo-page: `WS(?::IDENT)?WS`, all of s
    private static func matchesPage(_ s: Units) -> Bool {
        var i = skipWS(s, 0)
        if i < s.count && s[i] == u(":") {
            guard let end = matchIdent(s, i + 1) else { return false }
            i = end
        }
        return skipWS(s, i) == s.count
    }

    // A string in double or single quotes, its escapes and no line's end, from at, where it ends
    static func matchString(_ s: Units, _ at: Int) -> Int? {
        guard at < s.count, s[at] == u("\"") || s[at] == u("'") else { return nil }
        let quote = s[at]
        var i = at + 1
        while i < s.count {
            let c = s[i]
            if c == quote { return i + 1 }
            if c == u("\\") {
                guard i + 1 < s.count, s[i + 1] != 0 else { return nil }
                i += 2
            } else if isLineEnd(c) || c == 0 {
                return nil
            } else {
                i += 1
            }
        }
        return nil
    }

    // A charset's string and the `;` straight after it: `WS STRING;`
    private static func matchCharset(_ s: Units, _ at: Int) -> Int? {
        guard let end = matchString(s, skipWS(s, at)), end < s.count, s[end] == u(";") else { return nil }
        return end + 1
    }

    // A string or a url, then any media, then a `;`: `WS(?:STRING|url\(WS(?:STRING|[^)"' \t\n\r\f]*)WS\))WS(?:MEDIA_LIST)?WS;`
    private static func matchImport(_ s: Units, _ at: Int) -> Int? {
        var i = skipWS(s, at)
        if let end = matchString(s, i) {
            i = end
        } else if KotlinText.startsWith(s, "url(", at: i) {
            i = skipWS(s, i + 4)
            if let end = matchString(s, i) {
                i = end
            } else {
                while i < s.count && !isWS(s[i]) && s[i] != u(")") && s[i] != u("\"") && s[i] != u("'") { i += 1 }
            }
            i = skipWS(s, i)
            guard i < s.count, s[i] == u(")") else { return nil }
            i += 1
        } else {
            return nil
        }
        i = skipWS(s, i)
        if let end = matchMediaList(s, i) { i = skipWS(s, end) }
        guard i < s.count, s[i] == u(";") else { return nil }
        return i + 1
    }

    // What Qt can read as a selector, as far as telling one from a declaration takes: no `;`, brace, string or keyword
    // outside brackets, and a name after each colon, which a declaration's value after a space is not. As
    // `(?:\\@|[^;:{}()\[\]*"'@]|(?<![\w-])\*(?![\w-])|\[[^\[\]]*]|::?!?(?=[A-Za-z_-]))++`, all of s.
    private static func isSelector(_ s: Units) -> Bool {
        func word(_ c: UInt16?) -> Bool {
            guard let c else { return false }
            return (c >= u("a") && c <= u("z")) || (c >= u("A") && c <= u("Z")) || KotlinText.isAsciiDigit(c) || c == u("_") || c == u("-")
        }
        func identStart(_ c: UInt16?) -> Bool {
            guard let c else { return false }
            return (c >= u("a") && c <= u("z")) || (c >= u("A") && c <= u("Z")) || c == u("_") || c == u("-")
        }
        let excluded = Set(";:{}()[]*\"'@".utf16)
        var i = 0
        while i < s.count {
            let c = s[i]
            if c == u("\\") && at(s, i + 1) == u("@") {
                i += 2
            } else if !excluded.contains(c) {
                i += 1
            } else if c == u("*") && !word(at(s, i - 1)) && !word(at(s, i + 1)) {
                i += 1
            } else if c == u("[") {
                var j = i + 1
                while j < s.count && s[j] != u("[") && s[j] != u("]") { j += 1 }
                guard j < s.count, s[j] == u("]") else { return false }
                i = j + 1
            } else if c == u(":") {
                let two = at(s, i + 1) == u(":")
                var tries: [Int] = []
                for colons in two ? [2, 1] : [1] {
                    if at(s, i + colons) == u("!") { tries.append(colons + 1) }
                    tries.append(colons)
                }
                guard let length = tries.first(where: { identStart(at(s, i + $0)) }) else { return false }
                i += length
            } else {
                return false
            }
        }
        return !s.isEmpty
    }

    // A number, `-?(?:[0-9]++(?:\.[0-9]++)?|\.[0-9]++)`, from at, where it ends
    private static func matchUnsignedNumber(_ s: Units, _ at: Int) -> Int? {
        var i = at
        if i < s.count && KotlinText.isAsciiDigit(s[i]) {
            while i < s.count && KotlinText.isAsciiDigit(s[i]) { i += 1 }
            if i + 1 < s.count && s[i] == u(".") && KotlinText.isAsciiDigit(s[i + 1]) {
                i += 1
                while i < s.count && KotlinText.isAsciiDigit(s[i]) { i += 1 }
            }
            return i
        }
        if i + 1 < s.count && s[i] == u(".") && KotlinText.isAsciiDigit(s[i + 1]) {
            i += 1
            while i < s.count && KotlinText.isAsciiDigit(s[i]) { i += 1 }
            return i
        }
        return nil
    }

    // `(-?NUMBER)\s*([a-z]*)`, all of s: the number and its unit
    static func matchLength(_ s: Units) -> (number: Units, unit: Units)? {
        let start = s.first == u("-") ? 1 : 0
        guard let end = matchUnsignedNumber(s, start) else { return nil }
        var i = end
        // Java's \s, with the vertical tab
        while i < s.count && (isSpace(s[i]) || s[i] == 0x0B) { i += 1 }
        let unit = i
        while i < s.count && s[i] >= u("a") && s[i] <= u("z") { i += 1 }
        guard i == s.count else { return nil }
        return (Array(s[..<end]), Array(s[unit...]))
    }

    // `[+-]?NUMBER` from at, where it ends
    private static func matchNumber(_ s: Units, _ at: Int) -> Int? {
        let start = at < s.count && (s[at] == u("+") || s[at] == u("-")) ? at + 1 : at
        return matchUnsignedNumber(s, start)
    }

    // `url\(([^)]*)\)`, any case: the first one's argument
    private static func matchUrl(_ s: Units) -> Units? {
        var i = 0
        while i + 4 <= s.count {
            if KotlinText.startsWith(s, "url(", at: i, ignoreCase: true) {
                let close = KotlinText.indexOf(s, u(")"), from: i + 4)
                return close < 0 ? nil : Array(s[(i + 4)..<close])
            }
            i += 1
        }
        return nil
    }
}

// What each declaration sets
extension LabelStyle {
    /// A length of a box's, its padding, margin, border or radius, in Mudlet's pixels as Qt reads one: `px` or none,
    /// and 0 in a unit Qt does not know there, `pt` among them, which so takes away what was set before it. Nil for
    /// what is not a number, and for `em` and `ex`, which are the measures of a font the app does not have.
    private static func boxLength(_ value: Units) -> Float? {
        measure(value) { unit in
            switch unit {
            case "", "px": 1
            case "em", "ex": nil
            default: 0
            }
        }
    }

    /// The number value is, times what pixels gives for the unit after it; nil where either has none
    private static func measure(_ value: Units, _ pixels: (String) -> Float?) -> Float? {
        guard let match = matchLength(KotlinText.lowercase(KotlinText.trim(value))), let n = KotlinText.toFloat(match.number) else { return nil }
        // Not multiplied, as a number of dozens of digits is infinite, and that times 0 is not a number
        return pixels(String(units: match.unit)).flatMap { $0 == 0 ? 0 : bounded(n * $0) }
    }

    /// n as a number of a sheet's the app can draw with: nil for one that is not a number, and maxLength at most either
    /// way. Every length and gradient coordinate the parser reads comes through here, as a size, a corner or a gradient
    /// that is infinite or not a number cannot be drawn, which a length of dozens of digits becomes once it is
    /// multiplied into the screen's pixels.
    private static func bounded(_ n: Float?) -> Float? {
        guard let n, !n.isNaN else { return nil }
        return min(max(n, -maxLength), maxLength)
    }

    private static func alignment(_ value: Units) -> (HAlign?, VAlign?) {
        var h: HAlign?
        var v: VAlign?
        for part in KotlinText.split(value, [u("|"), u(" "), u(",")]) {
            let flag = KotlinText.removePrefix(KotlinText.trim(KotlinText.trim(part), { $0 == u("'") || $0 == u("\"") }), "Qt::")
            switch String(units: flag) {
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

    static func edges(_ value: Units) -> Edges? {
        var parts: [Float] = []
        for part in splitTopLevel(value, u(" ")) {
            guard let length = boxLength(part) else { return nil }
            parts.append(length)
        }
        switch parts.count {
        case 1: return Edges(parts[0], parts[0], parts[0], parts[0])
        case 2: return Edges(parts[0], parts[1], parts[0], parts[1])
        case 3: return Edges(parts[0], parts[1], parts[2], parts[1])
        case 4: return Edges(parts[0], parts[1], parts[2], parts[3])
        default: return nil
        }
    }

    private struct BorderParts {
        var width: Units?
        var style: Units?
        var colour: Units?
    }

    // The `border` shorthand value's width, style and colour, as Qt reads them: in that order, each where it may be,
    // and what follows the colour not at all
    private static func borderParts(_ value: Units) -> BorderParts {
        let parts = splitTopLevel(value, u(" "))
        var i = 0
        var result = BorderParts()
        if i < parts.count, matchLength(KotlinText.lowercase(parts[i])) != nil {
            result.width = parts[i]
            i += 1
        }
        if i < parts.count, borderStyles.contains(String(units: KotlinText.lowercase(parts[i]))) || KotlinText.equals(parts[i], "native", ignoreCase: true) {
            result.style = parts[i]
            i += 1
        }
        result.colour = i < parts.count ? parts[i] : nil
        return result
    }

    private static func url(_ value: Units) -> String? {
        matchUrl(value).map { String(units: KotlinText.trim(KotlinText.trim($0), { $0 == u("\"") || $0 == u("'") })) }
    }

    private static func isNative(_ style: Units?) -> Bool {
        style.map { KotlinText.equals($0, "native", ignoreCase: true) } ?? false
    }

    private func with(_ property: String, _ value: Units) -> LabelStyle {
        var s = self
        switch property {
        case "background":
            // The shorthand sets what it does not name back to none, as Qt's does, and reads its words in turn: a file,
            // `none` for no file (so one named after it stays), a repeat or another word of Qt's own pass, and anything
            // else is the colour, or none where Qt reads none off it
            s.background = nil
            s.backgroundImage = nil
            for part in Self.splitTopLevel(value, u(" ")) {
                let word = String(units: KotlinText.lowercase(KotlinText.removeSurrounding(KotlinText.removeSurrounding(part, "\""), "'")))
                if KotlinText.startsWith(part, "url(", ignoreCase: true) {
                    s.backgroundImage = Self.url(part)
                } else if KotlinText.equals(part, "none", ignoreCase: true) {
                    s.backgroundImage = nil
                } else if KotlinText.equals(part, "transparent", ignoreCase: true) {
                    s.background = .solid(0)
                } else if Self.repeats.contains(word) || CssColor.isKeyword(String(units: part)) {
                    continue
                } else {
                    s.background = Self.fill(part)
                }
            }
        // Each takes one value, and one Qt reads no colour off sets it back to none
        case "background-color":
            s.background = Self.single(value).flatMap(Self.fill)
        case "color":
            s.color = Self.single(value).flatMap { CssColor.parse($0) }
        // The shorthand sets what it does not name back to none, as Qt's does
        case "border":
            let parts = Self.borderParts(value)
            s.borderWidth = parts.width.flatMap(Self.boxLength) ?? 0
            s.borderStyled = parts.style.map { !["none", "native"].contains(String(units: KotlinText.lowercase($0))) } ?? false
            s.borderColor = parts.colour.flatMap(Self.borderColour)
            s.nativeBorder = Self.isNative(parts.style)
        case "border-width":
            if let width = Self.boxLength(Self.splitTopLevel(value, u(" ")).first ?? []) { s.borderWidth = width }
        // Qt reads the top edge's style off the first, which is native only by that name
        case "border-style":
            let style = String(units: KotlinText.lowercase(value))
            if Self.borderStyles.contains(style) { s.borderStyled = style != "none" }
            s.nativeBorder = Self.isNative(Self.splitTopLevel(value, u(" ")).first)
        // Not drawn, but each takes the native border away as `border` and `border-style` do
        case "border-top":
            s.nativeBorder = Self.isNative(Self.borderParts(value).style)
        case "border-top-style":
            s.nativeBorder = Self.isNative(KotlinText.trim(value))
        case "border-color":
            s.borderColor = Self.borderColour(Self.splitTopLevel(value, u(" ")).first ?? [])
        // Qt draws a negative radius as none, and a shape's corner may not be negative
        case "border-radius":
            if let radius = Self.boxLength(Self.splitTopLevel(value, u(" ")).first ?? []) { s.borderRadius = max(radius, 0) }
            s.rounded = value.first != u("-")
        // Not drawn, but a corner's radius makes the border the sheet's as `border-radius` does
        case "border-top-left-radius", "border-top-right-radius", "border-bottom-left-radius", "border-bottom-right-radius":
            s.rounded = rounded || value.first != u("-")
        case "padding":
            if let edges = Self.edges(value) { s.padding = edges }
        case "margin":
            if let edges = Self.edges(value) { s.margin = edges }
        case "font-size":
            if let size = Self.fontSize(value) { s.fontSizePx = size }
        case "font-weight":
            if let weight = Self.fontWeight(value) { s.fontWeight = weight }
        case "font-style":
            s.italic = ["italic", "oblique"].contains(String(units: KotlinText.lowercase(KotlinText.trim(value))))
        case "font-family":
            let first = KotlinText.split(value, u(",")).first ?? []
            s.fontFamily = String(units: KotlinText.trim(KotlinText.trim(first), { $0 == u("\"") || $0 == u("'") }))
        case "qproperty-alignment":
            let (h, v) = Self.alignment(value)
            s.hAlign = h ?? hAlign
            s.vAlign = v ?? vAlign
        case "border-image":
            s.borderImage = Self.url(value)
        case "image":
            s.image = true
        // Qt takes only a `url()` here, so `none` leaves the image a rule before it set
        case "background-image":
            if let image = Self.url(value) { s.backgroundImage = image }
        default:
            break
        }
        return s
    }

    // Qt reads a gradient only by its very name, and a function of another name is no colour
    private static func fill(_ value: Units) -> LabelFill? {
        let open = KotlinText.indexOf(value, u("("))
        let name = open < 0 ? "" : String(units: KotlinText.lowercase(Array(value[..<open])))
        switch name {
        // Qt fills with the first colour where the gradient has one or its two points are the same, and a gradient
        // needs two colours to be drawn
        case "qlineargradient":
            return gradient(value).map { $0.stops.count == 1 || length($0) == 0 ? .solid($0.stops[0].argb) : .gradient($0) }
        // Drawn as the colour of its first stop
        case "qradialgradient", "qconicalgradient":
            return gradient(value).map { .solid($0.stops[0].argb) }
        default:
            return CssColor.parse(value).map { .solid($0) }
        }
    }

    // A border's colour, a gradient too, which Qt fills each edge with across the edge's own box. The app draws one
    // colour, so a linear gradient is the one it has at the middle of its box, where every edge has the same
    private static func borderColour(_ value: Units) -> Int? {
        fill(value).map(colour)
    }

    static func colour(_ fill: LabelFill) -> Int {
        switch fill {
        case let .gradient(gradient): middle(gradient)
        case let .solid(argb): argb
        }
    }

    // As Qt's gradient spreads: past the line between its points it keeps their colours, and between two stops it
    // blends their colours by their alpha
    private static func middle(_ g: LabelFill.Gradient) -> Int {
        let at = ((0.5 - g.x1) * (g.x2 - g.x1) + (0.5 - g.y1) * (g.y2 - g.y1)) / length(g)
        guard let before = g.stops.last(where: { $0.position <= at }) else { return g.stops[0].argb }
        guard let after = g.stops.first(where: { $0.position > at }) else { return g.stops[g.stops.count - 1].argb }
        let f = (at - before.position) / (after.position - before.position)
        func alpha(_ c: Int) -> Float { Float(c >> 24 & 0xFF) / 255 }
        let a = alpha(before.argb) * (1 - f) + alpha(after.argb) * f
        if a == 0 { return 0 }
        func channel(_ shift: Int) -> Int {
            func weighted(_ c: Int) -> Float { Float(c >> shift & 0xFF) * alpha(c) }
            return min(max(KotlinText.round((weighted(before.argb) * (1 - f) + weighted(after.argb) * f) / a), 0), 255) << shift
        }
        return KotlinText.round(a * 255) << 24 | channel(16) | channel(8) | channel(0)
    }

    private static func length(_ g: LabelFill.Gradient) -> Float {
        (g.x2 - g.x1) * (g.x2 - g.x1) + (g.y2 - g.y1) * (g.y2 - g.y1)
    }

    // A gradient's points and its stops, in order, as Qt keeps them: a position that is not a number is 0, but a
    // percentage is its number, one past 0 to 1 is left out, and a stop at a position one before it had takes its
    // place; with none left Qt draws black to white. Nil where Qt reads no arguments, or a stop is not a position and
    // a colour, or has a `#` that is not a colour, which takes away Qt's whole gradient
    private static func gradient(_ value: Units) -> LabelFill.Gradient? {
        let open = KotlinText.indexOf(value, u("("))
        var inner = open < 0 ? Units() : Array(value[(open + 1)...])
        if let close = inner.lastIndex(of: u(")")) { inner = Array(inner[..<close]) } else { inner = [] }
        guard let arguments = gradientArguments(inner) else { return nil }
        var stops: [Float: Int] = [:]
        for (name, values) in arguments where name == "stop" {
            let place = values[0]
            let colour = values[1]
            if hasUnreadableHex(colour) { return nil }
            let position = KotlinText.toFloat(KotlinText.removeSuffix(place, "%")) ?? 0
            // Qt draws a stop it reads no colour off with its invalid one
            if position >= 0 && position <= 1 { stops[position + 0] = CssColor.parse(colour) ?? CssColor.invalid }
        }
        if stops.isEmpty { stops = [0: 0xFF00_0000, 1: 0xFFFF_FFFF] }
        var points: [String: Units] = [:]
        for (name, values) in arguments { points[name] = values[0] }
        func coordinate(_ name: String) -> Float { bounded(points[name].flatMap(KotlinText.toFloat)) ?? 0 }
        let sorted = stops.keys.sorted().map { LabelFill.Stop($0, stops[$0]!) }
        return LabelFill.Gradient(coordinate("x1"), coordinate("y1"), coordinate("x2"), coordinate("y2"), stops: sorted)
    }

    // Each of a gradient's arguments, its name and its value, a stop's two words. As Qt reads them, the comma after one
    // may be left out, and the last may end with one with the `)` right after it; nil where an argument has no name, a
    // word is not one of Qt's terms, or there is only space before a comma or between the last and the `)`, which
    // takes away Qt's whole gradient
    private static func gradientArguments(_ inner: Units) -> [(String, [Units])]? {
        var parts = topLevelParts(KotlinText.trimStart(inner, isSpace), u(","))
        if parts.last?.isEmpty == true { parts.removeLast() }
        if parts.contains(where: { $0.allSatisfy(isSpace) }) { return nil }
        var arguments: [(String, [Units])] = []
        for part in parts {
            var words = splitTopLevel(part, u(" "))[...]
            while let word = words.popFirst() {
                let colon = KotlinText.indexOf(word, u(":"))
                let name = colon < 0 ? word : Array(word[..<colon])
                var value: Units?
                if colon >= 0 {
                    value = Array(word[(colon + 1)...])
                } else if let next = words.popFirst() {
                    value = next.first == u(":") ? Array(next.dropFirst()) : nil
                }
                guard let value, startsName(name, 0), nameEnd(name, 0) == name.count else { return nil }
                if !value.isEmpty { words.insert(value, at: words.startIndex) }
                let stop = KotlinText.equals(name, "stop", ignoreCase: true)
                var values: [Units] = []
                for _ in 0..<(stop ? 2 : 1) { values.append(words.popFirst() ?? []) }
                if !values.allSatisfy({ isValue($0, stop) }) { return nil }
                arguments.append((String(units: KotlinText.lowercase(name)), values))
            }
        }
        return arguments
    }

    // Whether Qt reads word as an argument's value: one of its terms and nothing after it, as a stop's two words must
    // be. Another argument's value may also be none, or a sign and what follows it, which Qt passes over
    private static func isValue(_ word: Units, _ stop: Bool) -> Bool {
        let end = termEnd(word)
        return end == word.count || (!stop && end == nil && (word.isEmpty || word[0] == u("+") || word[0] == u("-")))
    }

    // Where the one of Qt's terms that word starts with ends: a name, or a function's name and its parentheses, a
    // string, a `#` and a name, or a number, a percentage or a length, after a sign or not; nil where it starts with
    // none, as with a `;`, `.` or `>`
    private static func termEnd(_ word: Units) -> Int? {
        if word.first == u("\"") || word.first == u("'") { return matchString(word, 0) }
        if word.first == u("#") {
            let end = nameEnd(word, 1)
            return end > 1 ? end : nil
        }
        if startsName(word, 0) {
            let end = nameEnd(word, 0)
            if at(word, end) != u("(") { return end }
            let (closed, after) = until(word, end + 1, u(")"), parentheses: 1)
            return closed ? after : nil
        }
        guard let end = matchNumber(word, 0) else { return nil }
        if at(word, end) == u("%") { return end + 1 }
        if startsName(word, end) { return nameEnd(word, end) }
        return end
    }

    // text split at each separator outside parentheses and quotes, each part as it is
    private static func topLevelParts(_ text: Units, _ separator: UInt16) -> [Units] {
        var parts: [Units] = []
        var depth = 0
        var quote: UInt16?
        var start = 0
        for (i, c) in text.enumerated() {
            if let q = quote {
                if c == q { quote = nil }
            } else if c == u("\"") || c == u("'") {
                quote = c
            } else if c == u("(") {
                depth += 1
            } else if c == u(")") {
                depth = max(depth - 1, 0)
            } else if depth == 0 && (c == separator || (separator == u(" ") && isSpace(c))) {
                parts.append(Array(text[start..<i]))
                start = i + 1
            }
        }
        parts.append(Array(text[start...]))
        return parts
    }
}
