import Foundation

/// A host name's ASCII form, as Java's `IDN.toASCII` with `USE_STD3_ASCII_RULES` gives it (RFC 3490), which Android's
/// `TelnetLink` reads a link's host with. Hand-written because Foundation on Linux, where these tests also run, has no
/// IDNA, and the link's host is all it is for. Its nameprep (`nameprep`) is RFC 3491's mapping, folding, NFKC and
/// prohibited characters, but not its bidi rule nor Unicode 3.2's unassigned code points.
enum IDNA {
    static let maxLabel = 63
    static let maxHost = 253

    // RFC 3490 3.1: what separates labels besides the full stop
    private static let dots: Set<Unicode.Scalar> = [".", "\u{3002}", "\u{FF0E}", "\u{FF61}"]

    // RFC 3454 table B.1, which nameprep maps to nothing
    private static func mapsToNothing(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00AD, 0x034F, 0x1806, 0x180B...0x180D, 0x200B...0x200D, 0x2060, 0xFE00...0xFE0F, 0xFEFF: true
        default: false
        }
    }

    // RFC 3454's tables C.1.2 to C.9, which nameprep prohibits; the ASCII ones are the letter-digit-hyphen rule's
    private static func isProhibited(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00A0, 0x1680, 0x2000...0x200B, 0x202F, 0x205F, 0x3000: true  // C.1.2 spaces
        case 0x0080...0x009F, 0x06DD, 0x070F, 0x180E, 0x200C, 0x200D, 0x2028, 0x2029, 0x2060...0x2063, 0x206A...0x206F,
            0xFEFF, 0xFFF9...0xFFFC, 0x1D173...0x1D17A:
            true  // C.2.2 controls
        case 0xE000...0xF8FF, 0xF0000...0xFFFFD, 0x100000...0x10FFFD: true  // C.3 private use
        case 0xFDD0...0xFDEF: true  // C.4 non-characters
        case _ where scalar.value & 0xFFFE == 0xFFFE: true  // C.4 non-characters
        case 0xFFF9...0xFFFD: true  // C.6
        case 0x2FF0...0x2FFB: true  // C.7
        case 0x0340, 0x0341, 0x200E, 0x200F, 0x202A...0x202E, 0x206A...0x206F: true  // C.8 bidi controls
        case 0xE0001, 0xE0020...0xE007F: true  // C.9 tags
        default: false
        }
    }

    // RFC 3454 table B.2's full case folding. Swift has no case folding mapping, so a character that does not change
    // when lower-cased but does when folded (ß, final sigma, long s) folds as its upper case lower-cased does. Unicode
    // 3.2's unassigned code points, which Java also refuses, are not known here and pass.
    private static func caseFolded(_ text: String) -> String {
        var folded = ""
        for scalar in text.unicodeScalars {
            let lower = scalar.properties.lowercaseMapping
            if scalar.properties.changesWhenCaseFolded && lower == String(scalar) {
                folded += scalar.properties.uppercaseMapping.lowercased()
            } else {
                folded += lower
            }
        }
        return folded
    }

    // RFC 3491's nameprep: B.1's characters dropped, case folded, NFKC (twice, as B.2 is closed under NFKC), and nil
    // for a prohibited character. RFC 3454 section 6's bidi rule is left out, so a label that mixes right-to-left and
    // left-to-right letters, which Java refuses, is taken.
    private static func nameprep(_ label: String) -> String? {
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: label.unicodeScalars.filter { !mapsToNothing($0) })
        let once = caseFolded(String(kept)).precomposedStringWithCompatibilityMapping
        let prepared = caseFolded(once).precomposedStringWithCompatibilityMapping
        return prepared.unicodeScalars.contains(where: isProhibited) ? nil : prepared
    }

    /// `host` in ASCII, each label of non-ASCII "xn--" and its punycode, in lower case; nil when a label is empty,
    /// longer than `maxLabel`, has other than letters, digits and hyphens or a hyphen at either end, or the host is
    /// longer than `maxHost`.
    static func toASCII(_ host: String) -> String? {
        var labels: [String] = []
        var label = String.UnicodeScalarView()
        for scalar in host.unicodeScalars {
            if dots.contains(scalar) {
                labels.append(String(label))
                label = String.UnicodeScalarView()
            } else {
                label.append(scalar)
            }
        }
        labels.append(String(label))
        var ascii: [String] = []
        for label in labels {
            guard let converted = labelToASCII(label) else { return nil }
            ascii.append(converted)
        }
        let joined = ascii.joined(separator: ".")
        return joined.utf8.count <= maxHost ? joined : nil
    }

    private static func labelToASCII(_ label: String) -> String? {
        var text = label
        if !text.unicodeScalars.allSatisfy(\.isASCII) {
            guard let prepared = nameprep(text) else { return nil }
            text = prepared
        }
        let scalars = Array(text.unicodeScalars)
        guard !scalars.isEmpty, scalars.first != "-", scalars.last != "-" else { return nil }
        guard scalars.allSatisfy({ !$0.isASCII || isLetterDigitHyphen($0) }) else { return nil }
        if !scalars.allSatisfy(\.isASCII) {
            // An ACE prefix already there would be read back as a different name
            guard !text.lowercased().hasPrefix("xn--"), let encoded = punycode(text) else { return nil }
            text = "xn--" + encoded
        }
        let lower = text.lowercased()
        return lower.utf8.count <= maxLabel ? lower : nil
    }

    private static func isLetterDigitHyphen(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "a"..."z", "A"..."Z", "0"..."9", "-": true
        default: false
        }
    }

    // RFC 3492's parameters for Punycode
    private static let base = 36
    private static let tMin = 1
    private static let tMax = 26
    private static let skew = 38
    private static let damp = 700
    private static let initialBias = 72
    private static let initialN = 0x80

    /// RFC 3492's Punycode encoding of `text`, the ASCII kept as it is; nil if it overflows, which no label of a
    /// link's length can.
    static func punycode(_ text: String) -> String? {
        let input = text.unicodeScalars.map { Int($0.value) }
        var output = String.UnicodeScalarView()
        output.append(contentsOf: text.unicodeScalars.filter(\.isASCII))
        let basic = output.count
        var handled = basic
        if basic > 0 {
            output.append("-")
        }
        var n = initialN
        var delta = 0
        var bias = initialBias
        while handled < input.count {
            guard let m = input.filter({ $0 >= n }).min() else { return nil }
            let (step, stepOverflow) = (m - n).multipliedReportingOverflow(by: handled + 1)
            let (next, nextOverflow) = delta.addingReportingOverflow(step)
            guard !stepOverflow, !nextOverflow else { return nil }
            delta = next
            n = m
            for c in input {
                if c < n {
                    delta += 1
                } else if c == n {
                    var q = delta
                    var k = base
                    while true {
                        let t = k <= bias ? tMin : k >= bias + tMax ? tMax : k - bias
                        if q < t { break }
                        output.append(digit(t + (q - t) % (base - t)))
                        q = (q - t) / (base - t)
                        k += base
                    }
                    output.append(digit(q))
                    bias = adapt(delta, points: handled + 1, first: handled == basic)
                    delta = 0
                    handled += 1
                }
            }
            delta += 1
            n += 1
        }
        return String(output)
    }

    private static func digit(_ d: Int) -> Unicode.Scalar {
        Unicode.Scalar(UInt8(d < 26 ? 0x61 + d : 0x30 + d - 26))
    }

    private static func adapt(_ delta: Int, points: Int, first: Bool) -> Int {
        var delta = first ? delta / damp : delta / 2
        delta += delta / points
        var k = 0
        while delta > ((base - tMin) * tMax) / 2 {
            delta /= base - tMin
            k += base
        }
        return k + (base - tMin + 1) * delta / (delta + skew)
    }
}
