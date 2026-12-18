import Foundation

/// The colours Qt's style sheets and rich text take, as 0xAARRGGBB, from 0 to 0xFFFFFFFF
public enum CssColor {
    /// Qt's invalid colour, which it draws as black
    public static let invalid = 0xFF00_0000

    /// value as Qt's style sheets read a colour (`parseColorValue()`): a name or a string, `#rgb`, `#rrggbb`,
    /// `#aarrggbb` (Qt's order), or `rgb()`, `rgba()`, `hsl()`, `hsla()`, `hsv()` or `hsva()` of numbers and
    /// percentages, the alpha of 1 or less a fraction. A name Qt does not know, or a number out of range, makes Qt's
    /// invalid colour. Nil where Qt reads no colour at all: a word of its own such as `none` or `solid`, a function it
    /// does not know or with too few or too many numbers, and `palette()`, the desktop's colours, which the app does
    /// not have.
    public static func parse(_ value: String) -> Int? {
        parse(KotlinText.units(value))
    }

    static func parse(_ value: Units) -> Int? {
        let v = KotlinText.trim(value)
        if v.count >= 2, v[0] == u("\"") || v[0] == u("'"), v[v.count - 1] == v[0] { return named(Array(v[1..<(v.count - 1)])) }
        if v.first == u("#") { return hex(Array(v.dropFirst())) }
        let open = KotlinText.indexOf(v, u("("))
        if open >= 0 {
            return v.last == u(")") ? function(Array(v[..<open]), Array(v[(open + 1)..<(v.count - 1)])) : nil
        }
        if KotlinText.equals(v, "transparent", ignoreCase: true) { return 0 }
        // Qt reads no colour off a number or a length, nor off a word of its own
        if keywords.contains(String(units: KotlinText.lowercase(v))) || leadingNumber(v) { return nil }
        return named(v)
    }

    /// value as Qt's `QColor::fromString()` reads it, as `<font color>` does: a name or `#` and digits, else invalid
    public static func named(_ value: String) -> Int {
        named(KotlinText.units(value))
    }

    static func named(_ value: Units) -> Int {
        if value.first == u("#") { return hex(Array(value.dropFirst())) ?? invalid }
        let key = KotlinText.lowercase(value).filter { $0 != u(" ") }
        // Only an ASCII name can be one of SVG's, which Swift's == would otherwise match by canonical equivalence
        guard key.allSatisfy({ $0 < 0x80 }) else { return invalid }
        return names[String(units: key)] ?? invalid
    }

    private static func hex(_ digits: Units) -> Int? {
        if digits.contains(where: { KotlinText.digit($0, radix: 16) < 0 }) { return nil }
        guard let n = KotlinText.toInt(digits, radix: 16, bits: 64) else { return nil }

        // Each channel's digits, widened to 16 bits as Qt keeps them and then taken to 8
        func channel(_ index: Int, _ width: Int) -> Int {
            let bits = 4 * width
            let c = n >> (bits * (2 - index)) & ((1 << bits) - 1)
            let wide = switch width {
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

    private static func function(_ name: Units, _ arguments: Units) -> Int? {
        // Qt's names are case-sensitive here, and an `a` is the alpha's
        let kind = String(units: name.prefix(3))
        guard ["rgb", "hsl", "hsv"].contains(kind), name.count <= 4, name.count < 4 || name[3] == u("a") else { return nil }
        let alpha = name.count == 4
        // Qt's terms and the operators between them: it checks the terms at even places, and only how many there are
        let tokens = argumentTokens(arguments)
        guard tokens.count == (alpha ? 7 : 5) else { return nil }
        var numbers: [Double] = []
        for i in stride(from: 0, to: tokens.count, by: 2) {
            let token = tokens[i]
            let percent = token.last == u("%")
            let digits = KotlinText.removeSuffix(token, "%")
            guard isNumber(digits), let number = Double(String(units: digits)) else { return nil }
            numbers.append(percent ? number * ((kind == "rgb" || i != 0 ? 255.0 : 359.0) / 100.0) : number)
        }
        let a = rounded(numbers[0])
        let b = rounded(numbers[1])
        let c = rounded(numbers[2])
        let a8 = numbers.count > 3 ? (rounded(numbers[3]) <= 1 ? KotlinText.toInt32(numbers[3] * 255.0) : rounded(numbers[3])) : 255
        if !(0...255).contains(a8) { return invalid }
        let rgb: Int
        if kind == "rgb" {
            guard (0...255).contains(a), (0...255).contains(b), (0...255).contains(c) else { return invalid }
            rgb = a << 16 | b << 8 | c
        } else {
            guard (-1...359).contains(a), (0...255).contains(b), (0...255).contains(c) else { return invalid }
            rgb = hueToRgb(lightness: kind == "hsl", a, b, c)
        }
        return a8 << 24 | rgb
    }

    // `[,/]|[^,/ \t\n\r\f]+`, each match in turn
    private static func argumentTokens(_ s: Units) -> [Units] {
        let operators: Set<UInt16> = [u(","), u("/")]
        let spaces: Set<UInt16> = [u(" "), u("\t"), u("\n"), u("\r"), 0x0C]
        var tokens: [Units] = []
        var i = 0
        while i < s.count {
            if operators.contains(s[i]) {
                tokens.append([s[i]])
                i += 1
            } else if spaces.contains(s[i]) {
                i += 1
            } else {
                let start = i
                while i < s.count, !operators.contains(s[i]), !spaces.contains(s[i]) { i += 1 }
                tokens.append(Array(s[start..<i]))
            }
        }
        return tokens
    }

    // `[+-]?(?:[0-9]+|[0-9]*\.[0-9]+)`, the whole of s
    private static func isNumber(_ s: Units) -> Bool {
        var i = 0
        if i < s.count, s[i] == u("+") || s[i] == u("-") { i += 1 }
        let digits = i
        while i < s.count, KotlinText.isAsciiDigit(s[i]) { i += 1 }
        if i == s.count { return i > digits }
        guard s[i] == u(".") else { return false }
        let fraction = i + 1
        i = fraction
        while i < s.count, KotlinText.isAsciiDigit(s[i]) { i += 1 }
        return i == s.count && i > fraction
    }

    // `^[+-]?\.?[0-9]`
    private static func leadingNumber(_ s: Units) -> Bool {
        var i = 0
        if i < s.count, s[i] == u("+") || s[i] == u("-") { i += 1 }
        if i < s.count, s[i] == u(".") { i += 1 }
        return i < s.count && KotlinText.isAsciiDigit(s[i])
    }

    // Qt's conversion of a variant's real number to an integer
    private static func rounded(_ x: Double) -> Int {
        KotlinText.toInt32((x + 0.5).rounded(.down))
    }

    // A 16-bit channel taken to 8, as Qt's `qt_div_257()`
    private static func eight(_ x: Int) -> Int {
        (x + 128 - ((x + 128) >> 8)) >> 8
    }

    // Qt's `QColor::toRgb()` from hue, saturation and value or lightness, which it keeps in 16 bits
    private static func hueToRgb(lightness: Bool, _ hue: Int, _ saturation: Int, _ third: Int) -> Int {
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
                for i in 0...2 {
                    if temp3[i] < 0 {
                        temp3[i] += 1
                    } else if temp3[i] > 1 {
                        temp3[i] -= 1
                    }
                    let six = temp3[i] * 6
                    let x: Float = if six < 1 {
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
            let rgb: (Float, Float, Float)
            if i & 1 == 1 {
                let q = v * (1 - s * f)
                rgb = switch i {
                case 1: (q, v, p)
                case 3: (p, q, v)
                default: (v, p, q)
                }
            } else {
                let t = v * (1 - s * (1 - f))
                rgb = switch i {
                case 0: (v, t, p)
                case 2: (p, v, t)
                default: (t, p, v)
                }
            }
            channels = [round16(rgb.0), round16(rgb.1), round16(rgb.2)]
        }
        return eight(channels[0]) << 16 | eight(channels[1]) << 8 | eight(channels[2])
    }

    private static func round16(_ x: Float) -> Int {
        KotlinText.toInt32(Double((x * 65535 + 0.5).rounded(.down)))
    }

    // Qt's own words for values, which are no colour's names
    private static let keywords: Set<String> = Set((
        "active alternate-base always auto base bold bottom bright-text button button-text center circle dark dashed " +
            "decimal disabled disc dot-dash dot-dot-dash dotted double groove highlight highlighted-text inset italic " +
            "large left light line-through link link-visited lower-alpha lower-roman lowercase medium mid middle " +
            "midlight native none normal nowrap oblique off on outset overline pre pre-line pre-wrap ridge right " +
            "selected shadow small small-caps solid square sub super text top transparent underline upper-alpha " +
            "upper-roman uppercase wave window window-text x-large xx-large"
    ).split(separator: " ").map(String.init))

    /// Whether value is a word of Qt's own, which its `background` shorthand passes over
    public static func isKeyword(_ value: String) -> Bool {
        keywords.contains(String(units: KotlinText.lowercase(KotlinText.units(value))))
    }

    private static let names: [String: Int] = {
        var names = ["transparent": 0]
        for entry in svgNames.split(separator: " ") {
            let parts = entry.split(separator: ":")
            names[String(parts[0])] = 0xFF00_0000 | Int(parts[1], radix: 16)!
        }
        return names
    }()

    // SVG 1.1's colour keywords, which Qt's QColor takes by name
    private static let svgNames =
        "aliceblue:f0f8ff antiquewhite:faebd7 aqua:00ffff aquamarine:7fffd4 azure:f0ffff beige:f5f5dc bisque:ffe4c4 " +
        "black:000000 blanchedalmond:ffebcd blue:0000ff blueviolet:8a2be2 brown:a52a2a burlywood:deb887 cadetblue:5f9ea0 " +
        "chartreuse:7fff00 chocolate:d2691e coral:ff7f50 cornflowerblue:6495ed cornsilk:fff8dc crimson:dc143c cyan:00ffff " +
        "darkblue:00008b darkcyan:008b8b darkgoldenrod:b8860b darkgray:a9a9a9 darkgreen:006400 darkgrey:a9a9a9 " +
        "darkkhaki:bdb76b darkmagenta:8b008b darkolivegreen:556b2f darkorange:ff8c00 darkorchid:9932cc darkred:8b0000 " +
        "darksalmon:e9967a darkseagreen:8fbc8f darkslateblue:483d8b darkslategray:2f4f4f darkslategrey:2f4f4f " +
        "darkturquoise:00ced1 darkviolet:9400d3 deeppink:ff1493 deepskyblue:00bfff dimgray:696969 dimgrey:696969 " +
        "dodgerblue:1e90ff firebrick:b22222 floralwhite:fffaf0 forestgreen:228b22 fuchsia:ff00ff gainsboro:dcdcdc " +
        "ghostwhite:f8f8ff gold:ffd700 goldenrod:daa520 gray:808080 grey:808080 green:008000 greenyellow:adff2f " +
        "honeydew:f0fff0 hotpink:ff69b4 indianred:cd5c5c indigo:4b0082 ivory:fffff0 khaki:f0e68c lavender:e6e6fa " +
        "lavenderblush:fff0f5 lawngreen:7cfc00 lemonchiffon:fffacd lightblue:add8e6 lightcoral:f08080 lightcyan:e0ffff " +
        "lightgoldenrodyellow:fafad2 lightgray:d3d3d3 lightgreen:90ee90 lightgrey:d3d3d3 lightpink:ffb6c1 " +
        "lightsalmon:ffa07a lightseagreen:20b2aa lightskyblue:87cefa lightslategray:778899 lightslategrey:778899 " +
        "lightsteelblue:b0c4de lightyellow:ffffe0 lime:00ff00 limegreen:32cd32 linen:faf0e6 magenta:ff00ff maroon:800000 " +
        "mediumaquamarine:66cdaa mediumblue:0000cd mediumorchid:ba55d3 mediumpurple:9370db mediumseagreen:3cb371 " +
        "mediumslateblue:7b68ee mediumspringgreen:00fa9a mediumturquoise:48d1cc mediumvioletred:c71585 " +
        "midnightblue:191970 mintcream:f5fffa mistyrose:ffe4e1 moccasin:ffe4b5 navajowhite:ffdead navy:000080 " +
        "oldlace:fdf5e6 olive:808000 olivedrab:6b8e23 orange:ffa500 orangered:ff4500 orchid:da70d6 palegoldenrod:eee8aa " +
        "palegreen:98fb98 paleturquoise:afeeee palevioletred:db7093 papayawhip:ffefd5 peachpuff:ffdab9 peru:cd853f " +
        "pink:ffc0cb plum:dda0dd powderblue:b0e0e6 purple:800080 red:ff0000 rosybrown:bc8f8f royalblue:4169e1 " +
        "saddlebrown:8b4513 salmon:fa8072 sandybrown:f4a460 seagreen:2e8b57 seashell:fff5ee sienna:a0522d silver:c0c0c0 " +
        "skyblue:87ceeb slateblue:6a5acd slategray:708090 slategrey:708090 snow:fffafa springgreen:00ff7f " +
        "steelblue:4682b4 tan:d2b48c teal:008080 thistle:d8bfd8 tomato:ff6347 turquoise:40e0d0 violet:ee82ee " +
        "wheat:f5deb3 white:ffffff whitesmoke:f5f5f5 yellow:ffff00 yellowgreen:9acd32"
}
