import Testing

@testable import MudletCore

// A host's ASCII form as Qt's QUrl::toAce gives it by default (UTS #46, nontransitional), but for the joiners
// docs/divergences.md names; and RFC 3492's Punycode under it. The deviation characters' and joiners' expected forms are
// Python's idna package's, with uts46=True and transitional=False.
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
        #expect(
            IDNA.toASCII("XN--ZZ.bücher.example") == "xn--zz.xn--bcher-kva.example",
            "an ACE label that does not decode is taken as it is, beside a Unicode one, as Qt takes it")
        #expect(IDNA.toASCII("bücher。example") == "xn--bcher-kva.example", "an ideographic full stop separates labels")
        #expect(IDNA.toASCII("ｍｕｄｌｅｔ.org") == "mudlet.org", "full-width letters are their ASCII")
        #expect(IDNA.toASCII("mud\u{AD}let.örg") == "mudlet.xn--rg-eka", "a soft hyphen is nothing")
        #expect(IDNA.toASCII("mud\u{200B}let.örg") == "mudlet.xn--rg-eka", "nor is a zero width space")
    }

    @Test func aLabelIsCaseFoldedAsNameprepDoesNotOnlyLowerCased() {
        #expect(IDNA.toASCII("ﬀ.example") == "ff.example")
        #expect(IDNA.toASCII("a\u{345}.example") == "xn--a-gmb.example", "a ypogegrammeni folds to an iota")
        #expect(IDNA.toASCII("ı.example") == "xn--cfa.example", "a dotless i has no other case to fold to")
    }

    @Test func aSharpSAndAFinalSigmaAreKeptAsUts46NontransitionalKeepsThem() {
        #expect(IDNA.toASCII("straße.de") == "xn--strae-oqa.de")
        #expect(IDNA.toASCII("faß.de") == "xn--fa-hia.de")
        #expect(IDNA.toASCII("STRAẞE.de") == "xn--strae-oqa.de", "a capital sharp s is a sharp s")
        #expect(IDNA.toASCII("strasse.de") == "strasse.de")
        #expect(IDNA.toASCII("βόλος.com") == "xn--nxasmm1c.com")
        #expect(IDNA.toASCII("ὀδυσσεύς") == "xn--pxac3bcak3d8526a")
        #expect(IDNA.toASCII("ς.example") == "xn--3xa.example")
        #expect(IDNA.toASCII("ΒΌΛΟΣ.com") == "xn--nxasmq6b.com", "a capital sigma is a sigma, final or not")
        #expect(IDNA.toASCII("ὈΔΥΣΣΕΎΣ") == "xn--pxac5babi3d8526a")
        #expect(IDNA.toASCII("ὀδυσσεύσ") == "xn--pxac5babi3d8526a")
    }

    @Test func aJoinerIsKeptWhereRfc5892sContextJAllowsItAndRefusedElsewhere() {
        #expect(
            IDNA.toASCII("\u{915}\u{94D}\u{200D}\u{937}.example") == "xn--11b2ezcw70k.example", "ZWJ after a virama")
        #expect(
            IDNA.toASCII("\u{915}\u{94D}\u{200C}\u{937}.example") == "xn--11b2ezcs70k.example", "ZWNJ after a virama")
        #expect(
            IDNA.toASCII("\u{646}\u{627}\u{645}\u{647}\u{200C}\u{627}\u{6CC}.example") == "xn--mgba3gch31f060k.example",
            "ZWNJ between a dual-joining and a right-joining letter"
        )
        #expect(IDNA.toASCII("\u{628}\u{200C}\u{628}.example") == "xn--ngba799q.example")
        #expect(IDNA.toASCII("\u{628}\u{200C}\u{64B}\u{627}.example") == "xn--mgbb9hn06i.example")
        #expect(
            IDNA.toASCII("\u{628}\u{200C}\u{20DD}\u{628}.example") == "xn--ngba799q5xa.example", "an enclosing mark")
        #expect(IDNA.toASCII("\u{628}\u{20DD}\u{200C}\u{628}.example") == "xn--ngba799q4xa.example")
        #expect(IDNA.toASCII("\u{B95}\u{BCD}\u{200C}\u{BB7}.example") == "xn--clc2ezc646i.example", "a Tamil virama")
        #expect(IDNA.toASCII("\u{D15}\u{D4D}\u{200D}.example") == "xn--bwc6iy31d.example", "a Malayalam virama")
        #expect(IDNA.toASCII("\u{1E922}\u{200C}\u{1E923}.example") == "xn--0ug1411pea.example", "Adlam joins too")
        #expect(
            IDNA.toASCII("\u{A872}\u{200C}\u{A840}.example") == "xn--0ug4674ciea.example",
            "ZWNJ after a left-joining letter")
        #expect(
            IDNA.toASCII("\u{628}\u{64B}\u{200C}\u{64B}\u{628}.example") == "xn--ngba8ha8704a.example",
            "transparent marks either side of a ZWNJ"
        )
        #expect(IDNA.toASCII("bü\u{200D}cher.example") == nil, "ZWJ after no virama")
        #expect(IDNA.toASCII("bü\u{200C}cher.example") == nil, "ZWNJ between letters that do not join")
        #expect(IDNA.toASCII("\u{200C}.example") == nil)
        #expect(IDNA.toASCII("a\u{200D}b.example") == nil)
        #expect(IDNA.toASCII("\u{628}\u{200D}\u{628}.example") == nil, "a ZWJ between joining letters")
        #expect(IDNA.toASCII("\u{640}\u{200C}\u{628}.example") == nil, "ZWNJ after a join-causing tatweel")
        #expect(
            IDNA.toASCII("\u{915}\u{94D}\u{AD}\u{200D}\u{937}.example") == "xn--11b2ezcw70k.example",
            "a soft hyphen is dropped before the joiner is judged")
        #expect(IDNA.toASCII("\u{627}\u{200C}\u{628}.example") == nil, "ZWNJ after a right-joining letter")
        #expect(IDNA.toASCII("\u{628}\u{200C}.example") == nil, "ZWNJ before nothing")
        #expect(IDNA.toASCII("\u{628}\u{200C}\u{200C}\u{628}.example") == nil, "ZWNJ before a ZWNJ")
        #expect(IDNA.toASCII("\u{1820}\u{200C}a.example") == nil, "ZWNJ before a letter that joins neither way")
        #expect(IDNA.toASCII("\u{628}\u{200C}\u{621}.example") == nil, "nor a hamza, which Qt takes")
        #expect(
            IDNA.toASCII("\u{628}\u{200C}\u{640}\u{628}.example") == nil, "nor a join-causing tatweel, which Qt takes")
        for format: UInt32 in [0x0600, 0x0605, 0x0890, 0x0891, 0x08E2, 0x110BD, 0x110CD, 0x1171E, 0x2066, 0x2069] {
            #expect(
                IDNA.toASCII(scalars([0x628, 0x200C, format, 0x628]) + ".example") == nil,
                "U+\(String(format, radix: 16)), a mark or format character Unicode gives no joining type, is no transparent one"
            )
        }
        #expect(IDNA.toASCII("\u{628}\u{200C}.\u{628}.example") == nil, "a ZWNJ's letters are in its label")
        #expect(IDNA.toASCII("\u{A840}\u{200C}\u{A872}.example") == nil, "ZWNJ before a left-joining letter")
        #expect(IDNA.toASCII("\u{628}\u{200C}\u{94D}\u{200D}.example") == nil, "a joiner after a ZWNJ, though a virama")
        #expect(IDNA.toASCII("\u{628}\u{200C}\u{94D}\u{200C}\u{628}.example") == nil)
        #expect(
            IDNA.toASCII("\u{915}\u{94D}\u{200D}\u{200D}.example") == nil, "only the first joiner follows the virama")
        #expect(IDNA.toASCII("\u{915}\u{200D}.example") == nil)
        #expect(
            IDNA.toASCII("\u{915}\u{94D}\u{951}\u{200D}.example") == nil, "a mark between the virama and the joiner")
        #expect(IDNA.toASCII("\u{200D}\u{915}.example") == nil)
    }

    // The first and last of each range of DerivedJoiningType.txt's D, R and L letters, but U+0678, whose NFKC ends in
    // a letter that joins neither way
    @Test func theJoiningTypeRangesEdgesJoinAsUnicodeSays() {
        let dual: [UInt32] = [
            0x0620, 0x0626, 0x0628, 0x062A, 0x062E, 0x0633, 0x063F, 0x0641, 0x0647, 0x0649, 0x064A, 0x066E, 0x066F,
            0x0687, 0x069A, 0x06BF, 0x06C1, 0x06C2, 0x06CC, 0x06CE, 0x06D0, 0x06D1, 0x06FA, 0x06FC, 0x06FF, 0x0712,
            0x0714, 0x071A, 0x071D, 0x071F, 0x0727, 0x0729, 0x072B, 0x072D, 0x072E, 0x074E, 0x0758, 0x075C, 0x076A,
            0x076D, 0x0770, 0x0772, 0x0775, 0x0777, 0x077A, 0x077F, 0x07CA, 0x07EA, 0x0841, 0x0845, 0x0848, 0x084A,
            0x0853, 0x0855, 0x0860, 0x0862, 0x0865, 0x0868, 0x0886, 0x0889, 0x088D, 0x088F, 0x08A0, 0x08A9, 0x08AF,
            0x08B0, 0x08B3, 0x08B8, 0x08BA, 0x08C8, 0x1807, 0x1820, 0x1878, 0x1887, 0x18A8, 0x18AA, 0xA840, 0xA871,
            0x10AC0, 0x10AC4, 0x10AD3, 0x10AD6, 0x10AD8, 0x10ADC, 0x10ADE, 0x10AE0, 0x10AEB, 0x10AEE, 0x10B80,
            0x10B82, 0x10B86, 0x10B88, 0x10B8A, 0x10B8B, 0x10B8D, 0x10B90, 0x10BAD, 0x10BAE, 0x10D01, 0x10D21,
            0x10D23, 0x10EC3, 0x10EC4, 0x10EC6, 0x10EC7, 0x10F30, 0x10F32, 0x10F34, 0x10F44, 0x10F51, 0x10F53,
            0x10F70, 0x10F73, 0x10F76, 0x10F81, 0x10FB0, 0x10FB2, 0x10FB3, 0x10FB8, 0x10FBB, 0x10FBC, 0x10FBE,
            0x10FBF, 0x10FC1, 0x10FC4, 0x10FCA, 0x1E900, 0x1E943,
        ]
        let right: [UInt32] = [
            0x0622, 0x0625, 0x0627, 0x0629, 0x062F, 0x0632, 0x0648, 0x0671, 0x0673, 0x0675, 0x0677, 0x0688, 0x0699,
            0x06C0, 0x06C3, 0x06CB, 0x06CD, 0x06CF, 0x06D2, 0x06D3, 0x06D5, 0x06EE, 0x06EF, 0x0710, 0x0715, 0x0719,
            0x071E, 0x0728, 0x072A, 0x072C, 0x072F, 0x074D, 0x0759, 0x075B, 0x076B, 0x076C, 0x0771, 0x0773, 0x0774,
            0x0778, 0x0779, 0x0840, 0x0846, 0x0847, 0x0849, 0x0854, 0x0856, 0x0858, 0x0867, 0x0869, 0x086A, 0x0870,
            0x0882, 0x088E, 0x08AA, 0x08AC, 0x08AE, 0x08B1, 0x08B2, 0x08B9, 0x10AC5, 0x10AC7, 0x10AC9, 0x10ACA,
            0x10ACE, 0x10AD2, 0x10ADD, 0x10AE1, 0x10AE4, 0x10AEF, 0x10B81, 0x10B83, 0x10B85, 0x10B89, 0x10B8C,
            0x10B8E, 0x10B8F, 0x10B91, 0x10BA9, 0x10BAC, 0x10D22, 0x10EC2, 0x10F33, 0x10F54, 0x10F74, 0x10F75,
            0x10FB4, 0x10FB6, 0x10FB9, 0x10FBA, 0x10FBD, 0x10FC2, 0x10FC3, 0x10FC9,
        ]
        let left: [UInt32] = [
            0xA872, 0x10ACD, 0x10AD7, 0x10D00, 0x10FCB,
        ]
        func joins(_ before: UInt32, _ after: UInt32) -> Bool {
            IDNA.toASCII(scalars([before, 0x200C, after]) + ".example") != nil
        }
        let beh: UInt32 = 0x0628
        for letter in dual {
            #expect(joins(beh, letter) && joins(letter, beh), "U+\(String(letter, radix: 16)) joins both ways")
        }
        for letter in right {
            #expect(joins(beh, letter) && !joins(letter, beh), "U+\(String(letter, radix: 16)) joins to its right")
        }
        for letter in left {
            #expect(!joins(beh, letter) && joins(letter, beh), "U+\(String(letter, radix: 16)) joins to its left")
        }
    }

    @Test func refusesNameprepsProhibitedCharacters() {
        #expect(IDNA.toASCII("b\u{E000}cher.example") == nil, "private use")
        #expect(IDNA.toASCII("bü\u{202E}cher.example") == nil, "a bidi control")
        #expect(IDNA.toASCII("bü\u{200E}cher.example") == nil, "a bidi mark")
        #expect(IDNA.toASCII("bü\u{E0041}cher.example") == nil, "a tag")
        #expect(IDNA.toASCII("bü\u{3000}cher.example") == nil, "a space")
        #expect(IDNA.toASCII("bü\u{FFFD}cher.example") == nil, "a replacement character")
    }

    // As desktop opens a game at such a host (`docs/architecture.md`, "Telnet links"); Python's punycode codec gives
    // the Unicode labels' forms
    @Test func takesAnUnderscoreAsQtsToAceDoes() {
        #expect(IDNA.toASCII("my_game.example.com") == "my_game.example.com")
        #expect(IDNA.toASCII("My_Game.Example") == "my_game.example")
        #expect(IDNA.toASCII("_dns-sd._udp.example") == "_dns-sd._udp.example", "at either end of a label")
        #expect(IDNA.toASCII("_") == "_")
        #expect(IDNA.toASCII("bü_cher.example") == "xn--b_cher-3ya.example")
        #expect(IDNA.toASCII("_ü.example") == "xn--_-eha.example")
        // UTS #46's IdnaMappingTable maps these to "_", as NFKC does
        for lowLine: Unicode.Scalar in ["\u{FF3F}", "\u{FE33}", "\u{FE34}", "\u{FE4D}", "\u{FE4E}", "\u{FE4F}"] {
            let hex = String(lowLine.value, radix: 16)
            #expect(IDNA.toASCII("my\(lowLine)game.example") == "my_game.example", "U+\(hex)")
        }
        #expect(IDNA.toASCII("my\u{2017}game.example") == nil, "a double low line is a space and a mark")
    }

    @Test func refusesWhatIsNoLetterDigitHyphenOrUnderscoreOrAHyphenAtAnEnd() {
        #expect(IDNA.toASCII("-a.example") == nil)
        #expect(IDNA.toASCII("a-.example") == nil)
        #expect(IDNA.toASCII("-_.example") == nil)
        #expect(IDNA.toASCII("_-.example") == nil)
        #expect(IDNA.toASCII("-ü.example") == nil, "a Unicode label too")
        #expect(IDNA.toASCII("ü-.example") == nil)
        for c in " !\"#$%&'()*+,/:;<=>?@[\\]^`{|}~" {
            #expect(IDNA.toASCII("a\(c)b.example") == nil, "\(c) in an ASCII label")
            #expect(IDNA.toASCII("ü\(c)b.example") == nil, "\(c) in a Unicode label")
        }
        #expect(IDNA.toASCII("my\u{FF01}game.example") == nil, "a fullwidth \"!\" is still \"!\"")
        #expect(IDNA.toASCII("xn--bücher.example") == nil, "a Unicode label cannot already have the prefix")
        #expect(IDNA.toASCII("a..b") == nil)
        #expect(IDNA.toASCII("") == nil)
    }

    // UTS #46's CheckHyphens, which Qt 6.12.0's toAce and Mudlet/android's TelnetLink (with ICU 79) both apply to every
    // label of a name typed with any non-ASCII character, and to none of one typed in ASCII
    @Test func refusesHyphensThirdAndFourthInANameTypedInUnicode() {
        for host in [
            "ab--ü.example", "bü--cher.example", "ß---a.example", "ab--c.bücher.example", "bücher.r3---sn.example",
            "ab--c。example", "ｒ３－－－ｓｎ.example", "r3-\u{AD}--sn.example", "\u{10428}--a.example",
        ] {
            #expect(IDNA.toASCII(host) == nil, "\(host)")
        }
        #expect(IDNA.toASCII("r3---sn.example") == "r3---sn.example", "a name typed in ASCII")
        #expect(IDNA.toASCII("a--ü.example") == "xn--a---joa.example", "second and third")
        #expect(IDNA.toASCII("abc--ü.example") == "xn--abc---ova.example", "fourth and fifth")
        #expect(
            IDNA.toASCII("\u{10428}a--b.example") == "xn--a--b-9k5y.example",
            "counted in UTF-16 units, as Qt and ICU count")
        #expect(IDNA.toASCII("ｘｎ－－zz.example") == "xn--zz.example", "an ACE label, as Qt takes it")
    }

    @Test func refusesALabelOver63OrAHostOver253() {
        #expect(IDNA.toASCII(String(repeating: "a", count: 63) + ".example") != nil)
        #expect(IDNA.toASCII(String(repeating: "a", count: 64) + ".example") == nil)
        #expect(IDNA.toASCII("ü" + String(repeating: "a", count: 56)) == nil, "counted in its ASCII form")
        #expect(
            IDNA.toASCII(String(repeating: "é", count: 1001) + ".example") == nil,
            "a label far over the length limit is refused, not encoded at length")
        let host253 = Array(repeating: "abc", count: 63).joined(separator: ".") + ".a"
        #expect(host253.count == 253)
        #expect(IDNA.toASCII(host253) == host253)
        #expect(IDNA.toASCII(host253 + "b") == nil)
    }
}
