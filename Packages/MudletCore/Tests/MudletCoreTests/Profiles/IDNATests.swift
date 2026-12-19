import Testing

@testable import MudletCore

// A host's ASCII form as Java's IDN.toASCII with STD3 rules gives it, and RFC 3492's Punycode under it
struct IDNATests {
    private func scalars(_ values: [UInt32]) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: values.compactMap(Unicode.Scalar.init))
        return String(view)
    }

    @Test func punycodeEncodesRfc3492sSampleStrings() {
        let samples: [(String, [UInt32])] = [
            (
                "egbpdaj6bu4bxfgehfvwxn",
                [
                    0x0644, 0x064A, 0x0647, 0x0645, 0x0627, 0x0628, 0x062A, 0x0643, 0x0644, 0x0645, 0x0648, 0x0634,
                    0x0639, 0x0631, 0x0628, 0x064A, 0x061F,
                ]
            ),
            ("ihqwcrb4cv8a8dqg056pqjye", [0x4ED6, 0x4EEC, 0x4E3A, 0x4EC0, 0x4E48, 0x4E0D, 0x8BF4, 0x4E2D, 0x6587]),
            ("ihqwctvzc91f659drss3x8bo0yb", [0x4ED6, 0x5011, 0x7232, 0x4EC0, 0x9EBD, 0x4E0D, 0x8AAA, 0x4E2D, 0x6587]),
            (
                "Proprostnemluvesky-uyb24dma41a",
                [
                    0x50, 0x72, 0x6F, 0x10D, 0x70, 0x72, 0x6F, 0x73, 0x74, 0x11B, 0x6E, 0x65, 0x6D, 0x6C, 0x75, 0x76,
                    0xED, 0x10D, 0x65, 0x73, 0x6B, 0x79,
                ]
            ),
            ("3B-ww4c5e180e575a65lsy2b", [0x33, 0x5E74, 0x42, 0x7D44, 0x91D1, 0x516B, 0x5148, 0x751F]),
            (
                "-with-SUPER-MONKEYS-pc58ag80a8qai00g7n9n",
                [
                    0x5B89, 0x5BA4, 0x5948, 0x7F8E, 0x6075, 0x2D, 0x77, 0x69, 0x74, 0x68, 0x2D, 0x53, 0x55, 0x50, 0x45,
                    0x52, 0x2D, 0x4D, 0x4F, 0x4E, 0x4B, 0x45, 0x59, 0x53,
                ]
            ),
            ("de-jg4avhby1noc0d", [0x30D1, 0x30D5, 0x30A3, 0x30FC, 0x64, 0x65, 0x30EB, 0x30F3, 0x30D0]),
            ("-> $1.00 <--", [0x2D, 0x3E, 0x20, 0x24, 0x31, 0x2E, 0x30, 0x30, 0x20, 0x3C, 0x2D]),
        ]
        for (encoded, text) in samples {
            #expect(IDNA.punycode(scalars(text)) == encoded)
        }
        #expect(IDNA.punycode("bücher") == "bcher-kva")
    }

    @Test func aUnicodeLabelIsItsPunycodeAfterXnAndTheRestLowerCase() {
        #expect(IDNA.toASCII("Bücher.Example") == "xn--bcher-kva.example")
        #expect(IDNA.toASCII("BÜCHER.example") == "xn--bcher-kva.example")
        #expect(IDNA.toASCII("mudlet.org") == "mudlet.org")
        #expect(IDNA.toASCII("bücher。example") == "xn--bcher-kva.example", "an ideographic full stop separates labels")
        #expect(IDNA.toASCII("ｍｕｄｌｅｔ.org") == "mudlet.org", "full-width letters are their ASCII")
        #expect(IDNA.toASCII("mud\u{AD}let.örg") == "mudlet.xn--rg-eka", "a soft hyphen is nothing")
    }

    @Test func aLabelIsCaseFoldedAsNameprepDoesNotOnlyLowerCased() {
        #expect(IDNA.toASCII("straße.de") == "strasse.de")
        #expect(IDNA.toASCII("STRAẞE.de") == "strasse.de")
        #expect(IDNA.toASCII("ὀδυσσεύς") == IDNA.toASCII("ὀδυσσεύσ"), "a final sigma is a sigma")
        #expect(IDNA.toASCII("ﬀ.example") == "ff.example")
        #expect(IDNA.toASCII("ı.example") == "xn--cfa.example", "a dotless i has no other case to fold to")
    }

    @Test func refusesNameprepsProhibitedCharacters() {
        #expect(IDNA.toASCII("b\u{E000}cher.example") == nil, "private use")
        #expect(IDNA.toASCII("bü\u{202E}cher.example") == nil, "a bidi control")
        #expect(IDNA.toASCII("bü\u{200E}cher.example") == nil, "a bidi mark")
        #expect(IDNA.toASCII("bü\u{E0041}cher.example") == nil, "a tag")
        #expect(IDNA.toASCII("bü\u{3000}cher.example") == nil, "a space")
        #expect(IDNA.toASCII("bü\u{FFFD}cher.example") == nil, "a replacement character")
        #expect(IDNA.toASCII("bü\u{200D}cher.example") == "xn--bcher-kva.example", "a joiner maps to nothing first")
    }

    @Test func refusesWhatIsNoLetterDigitOrHyphenOrAHyphenAtAnEnd() {
        #expect(IDNA.toASCII("under_score.example") == nil)
        #expect(IDNA.toASCII("-a.example") == nil)
        #expect(IDNA.toASCII("a-.example") == nil)
        #expect(IDNA.toASCII("bü_cher.example") == nil)
        #expect(IDNA.toASCII("xn--bücher.example") == nil, "a Unicode label cannot already have the prefix")
        #expect(IDNA.toASCII("a..b") == nil)
        #expect(IDNA.toASCII("") == nil)
    }

    @Test func refusesALabelOver63OrAHostOver253() {
        #expect(IDNA.toASCII(String(repeating: "a", count: 63) + ".example") != nil)
        #expect(IDNA.toASCII(String(repeating: "a", count: 64) + ".example") == nil)
        #expect(IDNA.toASCII("ü" + String(repeating: "a", count: 56)) == nil, "counted in its ASCII form")
        let host253 = Array(repeating: "abc", count: 63).joined(separator: ".") + ".a"
        #expect(host253.count == 253)
        #expect(IDNA.toASCII(host253) == host253)
        #expect(IDNA.toASCII(host253 + "b") == nil)
    }
}
