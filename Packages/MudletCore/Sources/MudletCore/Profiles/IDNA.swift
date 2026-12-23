import Foundation

/// A host name's ASCII form, as desktop's `QUrl::toAce` gives it by default (UTS #46 nontransitional), and Android's
/// `TelnetLink`: ß and ς are kept, not folded to "ss" and σ; a zero width joiner or non-joiner is kept where RFC 5892's
/// CONTEXTJ rules allow it and refused elsewhere, not dropped; and a label with "--" third and fourth is refused in a
/// name with any non-ASCII character. It takes "_" in a label, as `QUrl::toAce` does, where Android refuses it.
/// Hand-written because Foundation on Linux, where these tests also run, has no IDNA, and the link's host is all it is
/// for. In place of UTS #46's mapping table it has nameprep (`nameprep`), RFC 3491's mapping, folding, NFKC and
/// prohibited characters, but not its bidi rule nor Unicode 3.2's unassigned code points.
enum IDNA {
    static let maxLabel = 63
    static let maxHost = 253

    // RFC 3490 3.1: what separates labels besides the full stop
    private static let dots: Set<Unicode.Scalar> = [".", "\u{3002}", "\u{FF0E}", "\u{FF61}"]

    private static let keptDeviations: Set<Unicode.Scalar> = ["ß", "ς"]
    private static let zwnj: Unicode.Scalar = "\u{200C}"
    private static let zwj: Unicode.Scalar = "\u{200D}"

    // RFC 3454 table B.1, which nameprep maps to nothing, but for the joiners UTS #46 nontransitional keeps
    private static func mapsToNothing(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00AD, 0x034F, 0x1806, 0x180B...0x180D, 0x200B, 0x2060, 0xFE00...0xFE0F, 0xFEFF: true
        default: false
        }
    }

    // RFC 3454's tables C.1.2 to C.9, which nameprep prohibits, but for the joiners, which `satisfiesContextJ` judges;
    // the ASCII ones are left to `isLabelCharacter`
    private static func isProhibited(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00A0, 0x1680, 0x2000...0x200B, 0x202F, 0x205F, 0x3000: true  // C.1.2 spaces
        case 0x0080...0x009F, 0x06DD, 0x070F, 0x180E, 0x2028, 0x2029, 0x2060...0x2063, 0x206A...0x206F,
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

    // RFC 3454 table B.2's full case folding, but for ß and final sigma, which UTS #46 nontransitional keeps (and a
    // capital sharp s lower-cases to ß and stays ß). Swift has no case folding mapping, so another character that does
    // not change when lower-cased but does when folded (long s, ﬀ, a combining ypogegrammeni) folds as its upper case
    // lower-cased does. Unicode 3.2's unassigned code points, which RFC 3491 also refuses, are not known here and pass.
    private static func caseFolded(_ text: String) -> String {
        var folded = ""
        for scalar in text.unicodeScalars {
            let lower = scalar.properties.lowercaseMapping
            if keptDeviations.contains(scalar) {
                folded.unicodeScalars.append(scalar)
            } else if scalar.properties.changesWhenCaseFolded && lower == String(scalar) {
                folded += scalar.properties.uppercaseMapping.lowercased()
            } else {
                folded += lower
            }
        }
        return folded
    }

    // RFC 3491's nameprep: B.1's characters dropped, case folded, NFKC (twice, as B.2 is closed under NFKC), and nil
    // for a prohibited character or a joiner CONTEXTJ refuses. RFC 3454 section 6's bidi rule is left out, so a label
    // that mixes right-to-left and left-to-right letters, which the rule refuses, is taken, as Qt's toAce takes it: it
    // checks names with bidi errors ignored.
    private static func nameprep(_ label: String) -> String? {
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: label.unicodeScalars.filter { !mapsToNothing($0) })
        let once = caseFolded(String(kept)).precomposedStringWithCompatibilityMapping
        let prepared = caseFolded(once).precomposedStringWithCompatibilityMapping
        guard !prepared.unicodeScalars.contains(where: isProhibited), satisfiesContextJ(prepared) else { return nil }
        return prepared
    }

    // RFC 5892 appendix A.1 and A.2: a joiner directly after a virama, or a ZWNJ with a letter that joins to its
    // left (Joining_Type L or D) before it and one that joins to its right (R or D) after it, only transparent ones (T)
    // between. Qt's checkContextJRules also lets a letter that joins neither way or is join causing, or a joiner after
    // a virama, end a ZWNJ's wait for its right-hand letter, which the RFC does not (`docs/divergences.md`).
    private static func satisfiesContextJ(_ label: String) -> Bool {
        enum State { case none, afterLeftJoining, afterZWNJ }
        var state = State.none
        var afterVirama = false
        for scalar in label.unicodeScalars {
            if scalar == zwj || scalar == zwnj {
                guard state != .afterZWNJ else { return false }
                if afterVirama {
                    state = .none
                } else if scalar == zwnj && state == .afterLeftJoining {
                    state = .afterZWNJ
                } else {
                    return false
                }
            } else {
                switch joiningType(scalar) {
                case .transparent: break
                case .dual: state = .afterLeftJoining
                case .left:
                    guard state != .afterZWNJ else { return false }
                    state = .afterLeftJoining
                case .right: state = .none
                case .nonJoining:
                    guard state != .afterZWNJ else { return false }
                    state = .none
                }
            }
            afterVirama = scalar.properties.canonicalCombiningClass == .virama
        }
        return state != .afterZWNJ
    }

    private enum JoiningType { case dual, left, right, transparent, nonJoining }

    // Unicode's DerivedJoiningType.txt (Unicode 18): its D, L and R characters listed, and its U characters of general
    // category Mn, Me or Cf that nameprep does not prohibit; T the rest of those categories, by the Swift runtime's
    // Unicode version, so a mark newer than it counts as joining neither way and breaks a ZWNJ's context. Its C (join
    // causing) characters, the tatweel among them, join neither way here, as RFC 5892's rule reads only L, D, R and T.
    // Swift has no Joining_Type property.
    private static func joiningType(_ scalar: Unicode.Scalar) -> JoiningType {
        switch scalar.value {
        case 0x0620, 0x0626, 0x0628, 0x062A...0x062E, 0x0633...0x063F, 0x0641...0x0647, 0x0649...0x064A,
            0x066E...0x066F, 0x0678...0x0687, 0x069A...0x06BF, 0x06C1...0x06C2, 0x06CC, 0x06CE, 0x06D0...0x06D1,
            0x06FA...0x06FC, 0x06FF, 0x0712...0x0714, 0x071A...0x071D, 0x071F...0x0727, 0x0729, 0x072B,
            0x072D...0x072E, 0x074E...0x0758, 0x075C...0x076A, 0x076D...0x0770, 0x0772, 0x0775...0x0777,
            0x077A...0x077F, 0x07CA...0x07EA, 0x0841...0x0845, 0x0848, 0x084A...0x0853, 0x0855, 0x0860,
            0x0862...0x0865, 0x0868, 0x0886, 0x0889...0x088D, 0x088F, 0x08A0...0x08A9, 0x08AF...0x08B0,
            0x08B3...0x08B8, 0x08BA...0x08C8, 0x1807, 0x1820...0x1878, 0x1887...0x18A8, 0x18AA, 0xA840...0xA871,
            0x10AC0...0x10AC4, 0x10AD3...0x10AD6, 0x10AD8...0x10ADC, 0x10ADE...0x10AE0, 0x10AEB...0x10AEE, 0x10B80,
            0x10B82, 0x10B86...0x10B88, 0x10B8A...0x10B8B, 0x10B8D, 0x10B90, 0x10BAD...0x10BAE, 0x10D01...0x10D21,
            0x10D23, 0x10EC3...0x10EC4, 0x10EC6...0x10EC7, 0x10F30...0x10F32, 0x10F34...0x10F44, 0x10F51...0x10F53,
            0x10F70...0x10F73, 0x10F76...0x10F81, 0x10FB0, 0x10FB2...0x10FB3, 0x10FB8, 0x10FBB...0x10FBC,
            0x10FBE...0x10FBF, 0x10FC1, 0x10FC4, 0x10FCA, 0x1E900...0x1E943:
            .dual
        case 0xA872, 0x10ACD, 0x10AD7, 0x10D00, 0x10FCB:
            .left
        case 0x0622...0x0625, 0x0627, 0x0629, 0x062F...0x0632, 0x0648, 0x0671...0x0673, 0x0675...0x0677,
            0x0688...0x0699, 0x06C0, 0x06C3...0x06CB, 0x06CD, 0x06CF, 0x06D2...0x06D3, 0x06D5, 0x06EE...0x06EF,
            0x0710, 0x0715...0x0719, 0x071E, 0x0728, 0x072A, 0x072C, 0x072F, 0x074D, 0x0759...0x075B,
            0x076B...0x076C, 0x0771, 0x0773...0x0774, 0x0778...0x0779, 0x0840, 0x0846...0x0847, 0x0849, 0x0854,
            0x0856...0x0858, 0x0867, 0x0869...0x086A, 0x0870...0x0882, 0x088E, 0x08AA...0x08AC, 0x08AE,
            0x08B1...0x08B2, 0x08B9, 0x10AC5, 0x10AC7, 0x10AC9...0x10ACA, 0x10ACE...0x10AD2, 0x10ADD, 0x10AE1,
            0x10AE4, 0x10AEF, 0x10B81, 0x10B83...0x10B85, 0x10B89, 0x10B8C, 0x10B8E...0x10B8F, 0x10B91,
            0x10BA9...0x10BAC, 0x10D22, 0x10EC2, 0x10F33, 0x10F54, 0x10F74...0x10F75, 0x10FB4...0x10FB6,
            0x10FB9...0x10FBA, 0x10FBD, 0x10FC2...0x10FC3, 0x10FC9:
            .right
        case 0x0600...0x0605, 0x0890...0x0891, 0x08E2, 0x110BD, 0x110CD, 0x1171E, 0x2066...0x2069:
            .nonJoining
        default:
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .enclosingMark, .format: .transparent
            default: .nonJoining
            }
        }
    }

    /// `host` in ASCII, each label of non-ASCII "xn--" and its punycode, in lower case; nil when a label is empty,
    /// longer than `maxLabel`, has a character nameprep prohibits or a joiner CONTEXTJ refuses, has other than letters,
    /// digits, hyphens and "_", a hyphen at either end or, in a host with a non-ASCII character, hyphens third and
    /// fourth but for an "xn--" label in ASCII, or the host is longer than `maxHost`.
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
        let isASCII = host.unicodeScalars.allSatisfy(\.isASCII)
        var ascii: [String] = []
        for label in labels {
            guard let converted = labelToASCII(label, inASCIIHost: isASCII) else { return nil }
            ascii.append(converted)
        }
        let joined = ascii.joined(separator: ".")
        return joined.utf8.count <= maxHost ? joined : nil
    }

    // An ASCII label is only lower-cased, so an "xn--" one that stands for no valid name is taken as it is, as Qt takes
    // it, though Android refuses one in a host typed with any non-ASCII character
    private static func labelToASCII(_ label: String, inASCIIHost: Bool) -> String? {
        var text = label
        if !text.unicodeScalars.allSatisfy(\.isASCII) {
            guard let prepared = nameprep(text) else { return nil }
            text = prepared
        }
        let scalars = Array(text.unicodeScalars)
        guard !scalars.isEmpty, scalars.first != "-", scalars.last != "-" else { return nil }
        guard scalars.allSatisfy({ !$0.isASCII || isLabelCharacter($0) }) else { return nil }
        let labelIsASCII = scalars.allSatisfy(\.isASCII)
        // UTS #46's CheckHyphens, which Qt and ICU count in UTF-16 units, and apply to an ASCII label too unless the
        // whole host was typed in ASCII ("r3---sn.example"). A non-ASCII label that starts "xn--" goes with them
        if !inASCIIHost, Array(text.utf16.dropFirst(2).prefix(2)) == Array("--".utf16),
            !(labelIsASCII && text.lowercased().hasPrefix("xn--"))
        {
            return nil
        }
        if !labelIsASCII {
            guard let encoded = punycode(text) else { return nil }
            text = "xn--" + encoded
        }
        let lower = text.lowercased()
        return lower.utf8.count <= maxLabel ? lower : nil
    }

    // STD3's letters, digits and hyphen, and "_", which Qt's toAce takes in ASCII and Unicode labels alike:
    // qurlidna.cpp's isValidInNormalizedAsciiLabel, and util/unicode/main.cpp's resolveIdnaStatus (QTBUG-7434).
    private static func isLabelCharacter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "a"..."z", "A"..."Z", "0"..."9", "-", "_": true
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
