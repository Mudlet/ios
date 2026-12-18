import Foundation
import Testing

@testable import MudletCore

// The style sheet subset the app draws of a label: Android's LabelStyleTest
// One test at a time: the timing tests, run together on CI's few simulator cores, slowed each other by turns and so
// grew in time faster than their sheets did
@Suite(.serialized) struct LabelStyleTests {
    // The light and dark themes' surfaces, which a command line is drawn over
    private let lightSurface = 0xFFFF_F8F3
    private let darkSurface = 0xFF17_130B

    private func gradient(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ stops: [(Double, Int)]) -> LabelFill
    {
        .gradient(.init(x1: x1, y1: y1, x2: x2, y2: y2, stops: stops.map { .init(position: $0.0, argb: $0.1) }))
    }

    private func edges(_ top: Double, _ right: Double, _ bottom: Double, _ left: Double) -> Edges {
        Edges(top: top, right: right, bottom: bottom, left: left)
    }

    private func d(_ property: String, _ value: String) -> LabelStyle.Declaration { .init(property, value) }

    @Test func colours() {
        #expect(CssColor.parse("red") == 0xFFFF_0000)
        #expect(CssColor.parse("DarkSlateGray") == 0xFF2F_4F4F)
        #expect(CssColor.parse("transparent") == 0)
        #expect(CssColor.parse("#abc") == 0xFFAA_BBCC)
        #expect(CssColor.parse("#102030") == 0xFF10_2030)
        // Qt's eight digits put the alpha first
        #expect(CssColor.parse("#80102030") == 0x8010_2030)
        #expect(CssColor.parse("rgb(10, 20, 30)") == 0xFF0A_141E)
        // Qt rounds a channel and an alpha above 1, and cuts a fraction of 1 short
        #expect(CssColor.parse("rgb(100%, 50%, 0%)") == 0xFFFF_7F00)
        #expect(CssColor.parse("rgb(127.5, 0.5, 1.5)") == 0xFF80_0102)
        #expect(CssColor.parse("rgba(10,20,30,127)") == 0x7F0A_141E)
        #expect(CssColor.parse("rgba(10, 20, 30, 0.5)") == 0x7F0A_141E)
        #expect(CssColor.parse("rgba(10, 20, 30, 50%)") == 0x7F0A_141E)
        #expect(CssColor.parse("rgba(10, 20, 30, 0.999)") == 0xFE0A_141E)
        #expect(CssColor.parse("rgba(10, 20, 30, 1.5)") == 0x020A_141E)
        #expect(CssColor.parse("rgb(1 , 2/3)") == 0xFF01_0203)
        #expect(CssColor.parse("#12345") == nil)
        #expect(CssColor.parse("#ggg") == nil)
        #expect(CssColor.parse("rgb(1, 2)") == nil)
        #expect(CssColor.parse("rgb(1 2 3)") == nil)
        #expect(CssColor.parse("rgb(1,,2,3)") == nil)
        #expect(CssColor.parse("rgb(1px, 2, 3)") == nil)
    }

    @Test func qtReadsHueAndEveryWayOfWritingAColourAndDrawsWhatItCannotNameBlack() {
        // Each as Qt 6.4.2 sets a label's text colour from it
        #expect(CssColor.parse("hsl(117, 136, 88)") == 0xFF2E_8729)
        #expect(CssColor.parse("hsla(0, 255, 128, 0.5)") == 0x7FFF_0101)
        #expect(CssColor.parse("hsv(0, 128, 200)") == 0xFFC8_6464)
        #expect(CssColor.parse("hsva(240, 128, 200, 0.25)") == 0x3F64_64C8)
        // A hue's percentage is of 359
        #expect(CssColor.parse("hsl(50%, 255, 128)") == 0xFF01_FFFF)
        #expect(CssColor.parse("hsv(25%, 100%, 100%)") == 0xFF80_FF00)
        #expect(CssColor.parse("hsl(-1, 0, 255)") == 0xFFFF_FFFF)
        #expect(CssColor.parse("hsl(300, 255, 128)") == 0xFFFF_01FF)
        #expect(CssColor.parse("hsl(-1, 255, 128)") == 0xFF80_8080)
        #expect(CssColor.parse("#123456789") == 0xFF12_4578)
        #expect(CssColor.parse("#123456789abc") == 0xFF12_569A)
        #expect(CssColor.parse("\"red\"") == 0xFFFF_0000)
        // A name or a string Qt does not know, and a number out of its range, are its invalid colour, which it draws black
        for black in [
            "notacolour", "'nosuch'", "rgb(256, 0, 0)", "rgb(255.5, 0, 0)", "hsl(360, 0, 0)", "rgba(1, 2, 3, 1.4)",
            "rgba(1, 2, 3, 0.4%)",
        ] {
            #expect(CssColor.parse(black) == CssColor.invalid, "\(black)")
        }
        // Its names of functions are case-sensitive, and an alpha is there exactly when the name asks for one
        for none in [
            "RGB(1, 2, 3)", "Rgb(1, 2, 3)", "rgba(1, 2, 3)", "rgb(1, 2, 3, 4)", "hsl(1, 2, 3, 4)", "rgbx(1, 2, 3)",
            "none",
            "solid",
        ] {
            #expect(CssColor.parse(none) == nil, "\(none)")
        }
        // Not read: Qt takes this from the palette, which the app does not have (docs/divergences.md)
        #expect(CssColor.parse("palette(highlight)") == nil)
    }

    @Test func aGeyserLabelsSheet() {
        let style = LabelStyle.parse(
            """
            background-color: rgba(0, 0, 0, 50%); /* half see-through */
            border: 2px solid white;
            border-radius: 5px;
            color: #ffd700;
            font-size: 12pt;
            font-weight: bold;
            font-style: italic;
            font-family: "Bitstream Vera Sans Mono", monospace;
            padding: 1px 2px;
            margin: 3px;
            qproperty-alignment: 'AlignRight | AlignBottom';
            """
        )
        #expect(style.background == .solid(0x7F00_0000))
        #expect(style.borderWidth == 2)
        #expect(style.borderStyled)
        #expect(style.drawnBorderWidth == 2)
        #expect(style.borderColor == 0xFFFF_FFFF)
        #expect(style.borderRadius == 5)
        #expect(style.color == 0xFFFF_D700)
        #expect(style.fontSizePx == 16)
        #expect(style.fontWeight == 700)
        #expect(style.italic == true)
        #expect(style.fontFamily == "Bitstream Vera Sans Mono")
        #expect(style.padding == edges(1, 2, 1, 2))
        #expect(style.margin == edges(3, 3, 3, 3))
        #expect(style.hAlign == .right)
        #expect(style.vAlign == .bottom)
    }

    @Test func aBorderWithoutAStyleIsNotDrawn() {
        let style = LabelStyle.parse("border-width: 3px; border-color: red;")
        #expect(style.borderWidth == 3)
        #expect(!style.borderStyled)
        #expect(style.drawnBorderWidth == 0)
        #expect(LabelStyle.parse("border-width: 3px; border-style: dashed").drawnBorderWidth == 3)
        #expect(LabelStyle.parse("border: 3px solid red; border-style: none").drawnBorderWidth == 0)
    }

    @Test func aNativeTopEdgeLeavesNoRoomForTheBorder() {
        // As Qt 6.4.2 places a label's text: where the top edge is native it leaves the others' width no room, and
        // where a radius or a border image takes the native frame away it does
        for native in ["border-top-style: native", "border-style: native solid", "border-top: 6px native red"] {
            #expect(
                LabelStyle.parse("background: blue; border: 6px solid red; \(native)").drawnBorderWidth == 0,
                "\(native)")
        }
        #expect(
            LabelStyle.parse("background: blue; border-top-style: native; border: 6px solid red").drawnBorderWidth == 6)
        #expect(
            LabelStyle.parse("background: blue; border: 6px solid red; border-top-style: native; border-radius: 0px")
                .drawnBorderWidth == 6)
        #expect(
            LabelStyle.parse("border: 6px solid red; border-top-style: native; border-image: url(frame.png)")
                .drawnBorderWidth == 6)
    }

    @Test func onlyTheLabelsOwnRulesApply() {
        let style = LabelStyle.parse(
            "* { color: red; } QLabel { background-color: blue; } QLabel:hover { color: green; } QPushButton { color: pink } "
                + "QLabel#other { color: gray } TLabel, QFrame { font-size: 10px }"
        )
        #expect(style.color == 0xFFFF_0000)
        #expect(style.background == .solid(0xFF00_00FF))
        #expect(style.fontSizePx == 10)
    }

    @Test func aTextBoxsSheetTakesItsOwnRulesAndNotALabels() {
        let sheet =
            "* { padding: 2px; } QPlainTextEdit { color: red; } QLabel { color: blue; } TTextBox { font-size: 12px } QPlainTextEdit:focus { color: green }"
        let box = LabelStyle.parse(sheet, selectors: LabelStyle.textBoxSelectors)
        #expect(box.color == 0xFFFF_0000)
        #expect(box.fontSizePx == 12)
        #expect(box.padding == edges(2, 2, 2, 2))
        #expect(LabelStyle.parse(sheet).color == 0xFF00_00FF)
        #expect(LabelStyle.parse(sheet).fontSizePx == nil)
    }

    @Test func rulesRankAsQtRanksThemWhereverTheyAre() {
        let navy = LabelFill.solid(0xFF00_0080)
        let red = LabelFill.solid(0xFFFF_0000)
        func label(_ sheet: String) -> LabelFill? { LabelStyle.parse(sheet).background }
        func box(_ sheet: String) -> LabelFill? {
            LabelStyle.parse(sheet, selectors: LabelStyle.textBoxSelectors).background
        }
        // A rule naming a type is over one for `*`, before it or after it
        #expect(label("QLabel { background: navy } * { background: red }") == navy)
        #expect(label("* { background: red } QLabel { background: navy }") == navy)
        #expect(box("QPlainTextEdit { background: navy } * { background: red }") == navy)
        // Each class a widget inherits counts the same, so the later rule wins
        #expect(label("TLabel { background: navy } QLabel { background: red }") == red)
        #expect(label("QLabel { background: red } QWidget { background: navy }") == navy)
        #expect(box("TTextBox { background: navy } QPlainTextEdit { background: red }") == red)
        // The class it is counts for more than a type
        #expect(label(".TLabel { background: navy } QLabel { background: red }") == navy)
        #expect(box(".TTextBox { background: navy } QPlainTextEdit { background: red }") == navy)
        // A rule for a group ranks as the most specific of its selectors that apply
        #expect(label("QPushButton, QLabel { background: navy } * { background: red }") == navy)
        #expect(label("*, QLabel { background: navy } QWidget { background: red }") == red)
        #expect(label("*, QLabel { background: navy } * { background: red }") == navy)
        #expect(label("QLabel, * { background: navy } * { background: red }") == navy)
    }

    @Test func aLabelAndATextBoxAreEachClassQtKnowsThemBy() {
        for selector in ["TLabel", ".TLabel", "QLabel", "QFrame", "QWidget", "QObject", "*"] {
            #expect(LabelStyle.parse("\(selector) { color: navy }").color == 0xFF00_0080, "\(selector)")
        }
        for selector in [
            "TTextBox", ".TTextBox", "QPlainTextEdit", "QAbstractScrollArea", "QFrame", "QWidget", "QObject", "*",
        ] {
            #expect(
                LabelStyle.parse("\(selector) { color: navy }", selectors: LabelStyle.textBoxSelectors).color
                    == 0xFF00_0080,
                "\(selector)")
        }
        // `.QLabel` is a widget that is a QLabel and no class of it, which Mudlet's is; Qt's names are in their own case
        for selector in [
            ".QLabel", ".QFrame", "qlabel", "QAbstractScrollArea", "QPlainTextEdit", "QPushButton",
            "#label_profile_name",
        ] {
            #expect(LabelStyle.parse("\(selector) { color: navy }").color == nil, "\(selector)")
        }
        for selector in [".QPlainTextEdit", "qplaintextedit", "QTextEdit", "QLabel", "#textEdit_profile_name"] {
            #expect(
                LabelStyle.parse("\(selector) { color: navy }", selectors: LabelStyle.textBoxSelectors).color == nil,
                "\(selector)")
        }
    }

    @Test func aCommandLineIsEachClassQtKnowsItBy() {
        let line = LabelStyle.commandLineSelectors
        for selector in [
            "TCommandLine", ".TCommandLine", "QPlainTextEdit", "QAbstractScrollArea", "QFrame", "QWidget", "QObject",
            "*",
        ] {
            #expect(
                LabelStyle.parse("\(selector) { color: navy }", selectors: line).color == 0xFF00_0080, "\(selector)")
        }
        for selector in ["TTextBox", ".TTextBox", "QLineEdit", "QLabel", ".QPlainTextEdit"] {
            #expect(LabelStyle.parse("\(selector) { color: navy }", selectors: line).color == nil, "\(selector)")
        }
        // What Geyser's MiniConsole and CommandLine pass, bare declarations or a rule, gives the line its colours
        let sheet = LabelStyle.parse(
            "QPlainTextEdit { background-color: rgb(20, 0, 20); color: white }", selectors: line)
        #expect(sheet.background == .solid(0xFF14_0014))
        #expect(sheet.color == 0xFFFF_FFFF)
        #expect(LabelStyle.parse("background-color: maroon;", selectors: line).background == .solid(0xFF80_0000))
    }

    @Test func aCommandLineSheetsOneColourTakesTheOtherThatContrastsWithIt() {
        func paired(_ sheet: String, _ under: Int? = nil) -> LabelStyle {
            LabelStyle.parse(sheet, selectors: LabelStyle.commandLineSelectors).paired(under: under ?? lightSurface)
        }
        let white = 0xFFFF_FFFF
        let black = 0xFF00_0000
        #expect(paired("background-color: rgb(20, 0, 20)").color == white)
        #expect(paired("background-color: rgb(250, 250, 200)", darkSurface).color == black)
        #expect(paired("color: white").background == .solid(black))
        #expect(paired("color: navy", darkSurface).background == .solid(white))
        // A background that draws nothing is none: the text takes the background it would take alone
        let overNothing = paired("background-color: transparent; color: white")
        #expect(overNothing.background == .solid(black))
        #expect(overNothing.color == white)
        // Both given, or neither, or a background with nothing of it drawn, stay as the sheet has them
        let both = "background-color: navy; color: navy"
        #expect(paired(both) == LabelStyle.parse(both, selectors: LabelStyle.commandLineSelectors))
        #expect(paired("") == LabelStyle())
        #expect(paired("background-color: transparent").color == nil)
    }

    @Test func aCommandLineSheetsTextThatDrawsNothingIsNone() {
        func paired(_ sheet: String) -> LabelStyle {
            LabelStyle.parse(sheet, selectors: LabelStyle.commandLineSelectors).paired(under: lightSurface)
        }
        // Paired by contrast with a background, else left out for the line's own, so what is typed can be seen
        #expect(paired("background-color: navy; color: transparent").color == 0xFFFF_FFFF)
        #expect(paired("color: transparent").color == nil)
        #expect(paired("background-color: transparent; color: rgba(255, 255, 255, 0)").color == nil)
    }

    @Test func aCommandLineSheetsSeeThroughBackgroundIsPairedAsItIsDrawnOverTheLine() {
        func paired(_ sheet: String, _ under: Int) -> LabelStyle {
            LabelStyle.parse(sheet, selectors: LabelStyle.commandLineSelectors).paired(under: under)
        }
        // A black at 30% over the light theme's surface is a light grey, which black text stands out on
        #expect(paired("background-color: rgba(0, 0, 0, 30%)", lightSurface).color == 0xFF00_0000)
        #expect(paired("background-color: rgba(0, 0, 0, 30%)", darkSurface).color == 0xFFFF_FFFF)
    }

    @Test func aSheetIsItsRulesOrItsBareDeclarations() {
        let navy = LabelFill.solid(0xFF00_0080)
        let red = LabelFill.solid(0xFFFF_0000)
        let twenty = edges(20, 20, 20, 20)
        // Qt reads rules up to what is not one, so not the colour `setBackgroundColor()` writes after a label's sheet
        let added = "\nbackground-color: rgba(255, 0, 0, 255);"
        let coloured = LabelStyle.parse("QLabel { color: yellow }\(added)")
        #expect(coloured.background == nil)
        #expect(coloured.color == 0xFFFF_FF00)
        #expect(LabelStyle.parse("QLabel { background: navy }\(added)").background == navy)
        #expect(LabelStyle.parse("* { background: navy }\(added)").background == navy)
        #expect(
            LabelStyle.parse(
                "QPlainTextEdit { background: navy } background: red;", selectors: LabelStyle.textBoxSelectors
            )
            .background == navy)
        // A sheet that starts with bare declarations is the block of a `*` rule, where a rule is lost up to the
        // next `;`, and with none after it the rest of the sheet
        #expect(LabelStyle.parse("background: red; QLabel { background: navy }").background == red)
        let lost = LabelStyle.parse("background: red; QLabel { background: navy } padding: 20px")
        #expect(lost.background == red)
        #expect(lost.padding == .zero)
        let kept = LabelStyle.parse("background: red; QLabel { color: yellow }; padding: 20px")
        #expect(kept.background == red)
        #expect(kept.color == nil)
        #expect(kept.padding == twenty)
        #expect(
            LabelStyle.parse(
                "background: red; QPlainTextEdit { background: navy }", selectors: LabelStyle.textBoxSelectors
            )
            .background == red)
        // A `*` is no declaration's start, so with such a rule after them Qt reads none of it
        #expect(LabelStyle.parse("background: red; * { background: navy }") == LabelStyle())
        // Qt reads the whole sheet as that block too where rules come first: they are lost as one that starts the
        // block, so what follows them is, unless the sheet starts with a space, which has Qt stop at the next `;`
        #expect(LabelStyle.parse("QLabel{padding: 20px} x:y; background:red").background == nil)
        let spaced = LabelStyle.parse(" QLabel{padding: 20px} x:y; background:red")
        #expect(spaced.background == red)
        #expect(spaced.padding == twenty)
        // Those are a `*` rule's, under the label's own rule
        #expect(LabelStyle.parse(" QLabel{background: navy} x:y; background:red").background == navy)
    }

    @Test func whatQtCannotReadOfASheetIsLost() {
        let red = LabelFill.solid(0xFFFF_0000)
        let twenty = edges(20, 20, 20, 20)
        func label(_ sheet: String) -> LabelStyle { LabelStyle.parse(sheet) }
        // A declaration is followed by a `;` or the closing brace, or the rule is lost and all after it: with no `;`
        // the next declaration's name is in its value, as when `setBackgroundColor()` writes after a sheet without one
        #expect(label("border: 10px solid blue\nbackground-color: rgba(255, 0, 0, 255);") == LabelStyle())
        #expect(label("border: 10px solid blue;\nbackground-color: rgba(255, 0, 0, 255);").drawnBorderWidth == 10)
        #expect(label("QLabel { padding: 20px\n background: red; } QLabel { border: 5px solid red }") == LabelStyle())
        #expect(
            label("QLabel { border: 5px solid red } QLabel { padding: 20px\n background: red; }").drawnBorderWidth == 5)
        #expect(label("QLabel { border: 5px solid red } QLabel { padding: 20px\n background: red; }").background == nil)
        // So is a rule that is not closed, or that has what starts no declaration
        #expect(label("QLabel { background: red") == LabelStyle())
        #expect(label("QLabel { background: red; // a note\n padding: 20px }") == LabelStyle())
        #expect(label("padding: 20px; ; : ; background-color: #00ff00") == LabelStyle())
        #expect(label("QLabel { background: red } // a note\nQLabel { padding: 20px }").background == red)
        #expect(label("QLabel { background: red } // a note\nQLabel { padding: 20px }").padding == .zero)
        // A value ends at what is no part of one, and what follows it is neither `;` nor brace
        #expect(label("QLabel { background: red; qproperty-alignment: AlignLeft | AlignTop; }") == LabelStyle())
        #expect(label("QLabel { background: red; qproperty-alignment: 'AlignLeft | AlignTop'; }").background == red)
        #expect(label("QLabel { background: red; padding: 20px !imp; }") == LabelStyle())
        #expect(label("QLabel { background: red; padding: 20px ! important }").padding == twenty)
        #expect(label("QLabel { background: red; font-family: Sans.Serif }") == LabelStyle())
        #expect(label("QLabel { background: red; font-family: Sans .5 }").background == red)
        // What starts with a name and is no declaration is skipped up to the next `;`: a name with no colon, a value
        // that is none, a `#` with no colour's digits, a string with no closing quote on its line
        for skipped in ["bogus", "color:", "color: ,red", "color: #12345", "color: +red", "font-family: 'Sans\n"] {
            let style = label("QLabel { background: red; \(skipped); padding: 20px }")
            #expect(style.background == red, "\(skipped)")
            #expect(style.color == nil, "\(skipped)")
            #expect(style.padding == twenty, "\(skipped)")
        }
        // So a `#` that is no colour takes away what the rest of its declaration names
        for hash in ["#12345", "#1234567"] {
            let style = label("QLabel { background: red; border: 5px solid red \(hash) }")
            #expect(style.background == red, "\(hash)")
            #expect(style.drawnBorderWidth == 0, "\(hash)")
        }
        // A string or a function that is not closed takes the `;` and the brace with it
        #expect(label("QLabel { background: red; font-family: 'Sans; padding: 20px }") == LabelStyle())
        #expect(label("QLabel { background: red; color: rgb(1, 2; padding: 20px }") == LabelStyle())
        #expect(label("QLabel { background: red; font-family: Sans 'Serif\n; padding: 20px }") == LabelStyle())
        // Qt counts the braces from the one before what it skips, so right after the rule's own no `;` ends it
        #expect(label("QLabel { bogus; background: red }").background == red)
        #expect(label("QLabel {bogus; background: red }") == LabelStyle())
        #expect(label("QLabel {bogus; background: red } QLabel { border: 5px solid red }").drawnBorderWidth == 5)
    }

    @Test func qtReadsNothingAfterACharacterItsScannerDoesNotKnow() {
        let red = LabelFill.solid(0xFFFF_0000)
        let navy = LabelFill.solid(0xFF00_0080)
        // An unquoted file name with an accented letter of Latin-1, a `?` or an `&` ends the sheet there: the rule
        // it is in is not closed
        for name in ["C:/Users/Jos\u{e9}/hp.png", "hp.png?v=2", "a&b.png", "hp$.png", "hp%20.png"] {
            let style = LabelStyle.parse(
                "QLabel { background: red } QLabel { border-image: url(\(name)) } QLabel { padding: 20px }")
            #expect(style.background == red, "\(name)")
            #expect(style.borderImage == nil, "\(name)")
            #expect(style.padding == .zero, "\(name)")
            #expect(LabelStyle.parse("QLabel { border-image: url(\"\(name)\") }").borderImage == name, "\(name)")
        }
        #expect(
            LabelStyle.parse("border-image: url(C:/Users/\u{141}ukasz/50%.png)").borderImage
                == "C:/Users/\u{141}ukasz/50%.png")
        #expect(LabelStyle.parse("background: red; font-family: Jos\u{e9}") == LabelStyle())
        #expect(LabelStyle.parse("background: red; color: #; padding: 20px") == LabelStyle())
        #expect(LabelStyle.parse("background: red; color: @; padding: 20px") == LabelStyle())
        #expect(LabelStyle.parse("background: red; color: <red>; padding: 20px") == LabelStyle())
        #expect(LabelStyle.parse("background: red; /* Jos\u{e9}'s */ padding: 20px").background == red)
        // Rules of a sheet Qt could read neither as rules nor as a block it leaves unordered, and the first of two
        // that rank the same then wins
        #expect(
            LabelStyle.parse("QLabel { background: red } QLabel { background: navy } QLabel { font-family: Jos\u{e9} }")
                .background == red)
        #expect(
            LabelStyle.parse(
                "QLabel { background: red } QLabel { background: navy } QLabel { font-family: \"Jos\u{e9}\" }"
            )
            .background == navy)
        #expect(
            LabelStyle.parse("* { background: red } QLabel { background: navy } QLabel { font-family: Jos\u{e9} }")
                .background == navy)
        // One read as a block the second time is in order
        #expect(LabelStyle.parse("QLabel { background: red } QLabel { background: navy } bogus").background == navy)
    }

    @Test func anUnclosedCommentRunsToTheLastCharacterOfTheSheet() {
        func read(_ sheet: String) -> [LabelStyle.Declaration] { LabelStyle.declarations(sheet) }
        let both = [d("color", "red"), d("padding", "2px")]
        // Qt's scanner keeps that character, so a closing brace there still closes the rule
        #expect(read("color: red; padding: 2px /* a note") == both)
        #expect(read("color: red; padding: 2px; /* a note") == both)
        #expect(read("QLabel { color: red } QLabel { padding: 2px /* a note }") == both)
        #expect(read("QLabel { color: red /*}") == [d("color", "red")])
        #expect(read("QLabel { color: red /*/") == [])
        #expect(read("QLabel { color: red } QLabel { padding: 2px /*/") == [d("color", "red")])
        #expect(read("QLabel { color: red } /* QLabel { padding: 2px }") == [d("color", "red")])
        // In a string it is the string's
        #expect(
            read("QLabel { font-family: \"a /* b */ c\"; padding: 2px }")
                == [d("font-family", "\"a /* b */ c\""), d("padding", "2px")])
    }

    @Test func everyCharacterFromU0100IsANameCharacterAndABackslashEscapesOne() {
        func read(_ sheet: String) -> [LabelStyle.Declaration] { LabelStyle.declarations(sheet) }
        let both = [d("color", "red"), d("padding", "2px")]
        // A symbol, an emoji, a zero-width space, and even an em space or a byte-order mark: Qt's spaces are ASCII
        for odd in ["\u{2713}", "\u{1F600}", "\u{200B}", "\u{2003}", "\u{FEFF}"] {
            let name = String(odd.unicodeScalars.first!.value, radix: 16)
            #expect(
                read("QLabel { color: red; \(odd)x: y; padding: 2px }")
                    == [d("color", "red"), d("\(odd)x", "y"), d("padding", "2px")], "\(name)")
            #expect(
                read("QLabel { color: red; padding: 2px; \(odd)margin: 3px }") == both + [d("\(odd)margin", "3px")],
                "\(name)")
            #expect(read("QLabel { font-family: a\(odd)b }") == [d("font-family", "a\(odd)b")], "\(name)")
        }
        // So a sheet that starts with a byte-order mark starts with a name: a block's, or a selector no label has
        #expect(read("\u{FEFF}color: red; padding: 2px") == [d("\u{FEFF}color", "red"), d("padding", "2px")])
        #expect(read("\u{FEFF}QLabel { color: red } QLabel { padding: 2px }") == [d("padding", "2px")])
        // An escape is the character, in a name, a selector or a string; in hex digits, one that may end a value
        #expect(
            read("QLabel { color: red; \\qproperty-alignment: AlignRight }")
                == [d("color", "red"), d("qproperty-alignment", "AlignRight")])
        #expect(read("QLabel { color: red } QW\\idget { padding: 2px }") == [d("color", "red"), d("padding", "2px")])
        #expect(
            read("QLabel { font-family: \"a\\\"b\"; padding: 2px }") == [
                d("font-family", "\"a\"b\""), d("padding", "2px"),
            ])
        #expect(read("QLabel { font-family: a\\:b; padding: 2px }") == [d("font-family", "a:b"), d("padding", "2px")])
        #expect(read("QLabel { font-family: a\\3b padding: 2px }") == [d("font-family", "a"), d("padding", "2px")])
    }

    @Test func qtStopsAtAControlCharacterAndAtWhatOnlyLooksLikeAValue() {
        func read(_ sheet: String) -> [LabelStyle.Declaration] { LabelStyle.declarations(sheet) }
        let first = [d("color", "red")]
        // A control that is no space ends the sheet, and in a string a NUL or a line's end does: the rule it is in is
        // not closed
        for control in ["\u{0B}", "\u{02}", "\u{00}"] {
            #expect(
                read("QLabel { color: red } QLabel { font-family: a\(control)b } QLabel { padding: 2px }") == first,
                "\(control.unicodeScalars.first!.value)")
        }
        #expect(read("QLabel { color: red } QLabel { font-family: \"a\u{0B}b\" } QLabel { padding: 2px }").count == 3)
        for end in ["\u{00}", "\r", "\u{0C}"] {
            #expect(read("QLabel { color: red } QLabel { font-family: \"a\(end)b\" } QLabel { padding: 2px }") == first)
        }
        // So does a `%` after a name, where it is not a number's
        #expect(read("QLabel { color: red } QLabel { font-family: \u{663}% } QLabel { padding: 2px }") == first)
        #expect(read("QLabel { color: red } QLabel { font-family: a a-5% } QLabel { padding: 2px }") == first)
        // A function where a declaration starts, or a string in a selector, is where Qt stops reading rules
        #expect(
            read("QLabel { color: red } QLabel { margin: 3px; rgb(1, 2, 3); padding: 2px } QLabel { color: blue }")
                == first)
        #expect(read("QLabel { color: red } QLabel\"x\" { margin: 3px } QLabel { padding: 2px }") == first)
        // A sign with neither a number nor a name after it is no value
        #expect(
            read("QLabel { color: red; font-family: - x; padding: 2px }") == [d("color", "red"), d("padding", "2px")])
    }

    @Test func qtSkipsTheRulesOfMediaAndOtherKeywords() {
        func read(_ sheet: String) -> [LabelStyle.Declaration] { LabelStyle.declarations(sheet) }
        let both = [d("color", "red"), d("padding", "2px")]
        let first = [d("color", "red")]
        // What is in them it never draws on a widget
        #expect(
            read("QLabel { color: red } @media screen, print { QLabel { margin: 3px } } QLabel { padding: 2px }")
                == both)
        #expect(read("QLabel { color: red } @page :first { margin: 3px } QLabel { padding: 2px }") == both)
        #expect(read("QLabel { color: red } @font-face { a { b } } QLabel { padding: 2px }") == both)
        // It tells media and a page by how the keyword ends, and reads their blocks as their own
        #expect(read("QLabel { color: red } @MEDIA screen { margin: 3px } QLabel { padding: 2px }") == first)
        #expect(read("QLabel { color: red } @media { QLabel { margin: 3px } } QLabel { padding: 2px }") == first)
        #expect(read("QLabel { color: red } @xmedia screen { margin: 3px } QLabel { padding: 2px }") == first)
        #expect(read("QLabel { color: red } @mediax screen { margin: 3px } QLabel { padding: 2px }") == both)
        #expect(read("QLabel { color: red } @page { margin: 3px; bogus } QLabel { padding: 2px }") == first)
        // A charset first and imports after it are read, and anywhere else an import is a keyword like any
        #expect(
            read(
                "@charset \"utf-8\"; @import url(a.css) screen; @import 'b.css'; QLabel { color: red } QLabel { padding: 2px }"
            )
                == both)
        #expect(read("@charset \"utf-8\" ; QLabel { color: red } QLabel { padding: 2px }") == [])
        #expect(read("QLabel { color: red } @import \"a.css\"; QLabel { padding: 2px }") == first)
        // In a selector a keyword is where Qt stops, which an escaped `@` is not
        #expect(read("QLabel { color: red } x@media x { a { b: c } } QLabel { padding: 2px }") == first)
        #expect(read("QLabel { color: red } x @y { b: c } QLabel { padding: 2px }") == first)
        #expect(read("QLabel { color: red } a\\@b { b: c } QLabel { padding: 2px }") == both)
    }

    @Test func qtPassesOverHtmlsCommentMarksBetweenRules() {
        // Each as Qt 6.4.2 draws a label with it
        #expect(LabelStyle.parse("<!-- QLabel { background: blue } -->").background == .solid(0xFF00_00FF))
        let after = LabelStyle.parse("QLabel { color: red } <!--\nQLabel { background: blue } -->")
        #expect(after.color == 0xFFFF_0000)
        #expect(after.background == .solid(0xFF00_00FF))
        #expect(
            LabelStyle.parse("QLabel { color: red }-->QLabel { background: blue }").background == .solid(0xFF00_00FF))
        // Inside a rule they are not space, so Qt stops there
        #expect(LabelStyle.parse("QLabel { <!-- background: blue }").background == nil)
    }

    @Test func eachPropertyReadsItsColourAsQtDoes() {
        // Each as Qt 6.4.2 draws a label with it
        let red = 0xFFFF_0000
        let black = CssColor.invalid
        func s(_ sheet: String) -> LabelStyle { LabelStyle.parse(sheet) }
        // One colour, and one Qt cannot read sets the background back to none
        #expect(s("background-color: red; background-color: rgba(1,2,3)").background == nil)
        #expect(s("background-color: red blue").background == nil)
        #expect(s("background-color: red; background-color: red,blue").background == nil)
        #expect(s("background-color: red; background-color: red/blue").background == nil)
        #expect(s("background-color: red; background-color: none").background == nil)
        #expect(s("background-color: red; background-color: nosuch").background == .solid(black))
        // The shorthand's last word that is not a file, a repeat or another of Qt's own words is its colour
        #expect(s("background: red 3px").background == nil)
        #expect(s("background: red; background: none").background == nil)
        #expect(s("background: red nosuch").background == .solid(black))
        #expect(s("background: red transparent").background == .solid(0))
        #expect(s("background: red \"REPEAT-X\" center").background == .solid(red))
        #expect(s("background: red solid").background == .solid(red))
        // The text's colour goes back to the label's own where Qt reads none
        for none in ["rgba(1,2,3)", "red blue", "none", "red, blue"] {
            #expect(s("color: red; color: \(none)").color == nil, "\(none)")
        }
        #expect(s("color: red; color: nosuch").color == black)
        // The border reads a width, then a style, then a colour
        #expect(s("border: 10px solid red nosuch").borderColor == red)
        #expect(s("border: 10 solid red").drawnBorderWidth == 10)
        #expect(s("border: red 10px solid").drawnBorderWidth == 0)
        #expect(s("border: solid red 10px").drawnBorderWidth == 0)
        #expect(s("border: 10px red").drawnBorderWidth == 0)
        // `native` is a style there too, so the colour after it is read
        #expect(s("border: 3px native blue").borderColor == 0xFF00_00FF)
        #expect(s("border: 10px solid nosuch").borderColor == black)
        #expect(s("border: 10px solid red; border-color: nosuch").borderColor == black)
        // A `#` and a name that is not a colour stops Qt reading the declaration, and takes away a gradient
        #expect(s("color: red; color: #12345").color == red)
        #expect(s("background: red; background: blue #ggg").background == .solid(red))
        #expect(s("border: 10px solid red; border-color: #12345").borderColor == red)
        #expect(s("color: red; color: #").color == nil)
        #expect(s("background: qlineargradient(x1:0, y1:0, x2:0, y2:1, stop:0 #12345, stop:1 red)").background == nil)
        // A gradient's stop Qt reads no colour off is black
        for stop in ["nosuch", "rgba(1,2,3)"] {
            #expect(
                s("background: qlineargradient(x1:0, y1:0, x2:0, y2:1, stop:0 \(stop), stop:1 \(stop))").background
                    == gradient(0, 0, 0, 1, [(0, black), (1, black)]))
        }
    }

    @Test func aBorderColourQtCannotReadIsTheSheetsColourOrNone() {
        // Each as Qt 6.4.2 draws a label with it: one it reads no colour off is the `color` the sheet ends with, and
        // with none clear
        let red = 0xFFFF_0000
        func s(_ sheet: String) -> LabelStyle { LabelStyle.parse(sheet) }
        let blue = 0xFF00_00FF
        for unread in [
            "border: 10px solid rgba(1,2,3)",
            "border: 10px solid red; border-color: none",
            "border: 1px solid none red",
            // A gradient Qt cannot read too
            "border: 10px solid qlineargradientx(x1:0, y1:0, x2:1, y2:0, stop:0 red, stop:1 blue)",
            "border: 10px solid red; border-color: qlineargradient(x1:0, y1:0, x2:1, y2:0, stop: red, stop:1 blue)",
        ] {
            #expect(s("\(unread); color: blue").borderColor == blue, "\(unread)")
            #expect(s("color: blue; \(unread)").borderColor == blue, "\(unread)")
            #expect(s(unread).borderColor == 0, "\(unread)")
            #expect(s("\(unread); color: blue; color: none").borderColor == 0, "\(unread)")
        }
        #expect(s("QLabel { border: 10px solid none } * { color: blue }").borderColor == blue)
        #expect(s("border: 10px solid none; border-color: red").borderColor == red)
        // One not named stays none, which the app draws in the text's colour and Qt black (docs/divergences.md)
        for named in [
            "border: 10px solid", "border: 10px solid none; border: 10px solid",
            "border-width: 10px; border-style: solid",
        ] {
            #expect(s("\(named); color: blue").borderColor == nil, "\(named)")
        }
    }

    @Test func aGradientBorderIsTheColourQtDrawsAtTheMiddleOfEachEdge() {
        // Each as Qt 6.4.2 draws a label with it at the middle of each edge, to within its rounding, whatever the `color`
        func g(_ arguments: String) -> String { "qlineargradient(\(arguments))" }
        let across = "x1:0, y1:0, x2:1, y2:0"
        let red = 0xFFFF_0000
        let blue = 0xFF00_00FF
        let cases: [(String, Int)] = [
            (g("\(across), stop:0 red, stop:1 blue"), 0xFF80_0080),
            (g("x1:0, y1:0, x2:0, y2:1, stop:0 #c0c0c0, stop:1 #404040"), 0xFF80_8080),
            (g("\(across), stop:0 red, stop:0.5 green, stop:1 blue"), 0xFF00_8000),
            (g("\(across), stop:0.3 red, stop:1 blue"), 0xFFB6_0049),
            (g("\(across), stop:0.4 green, stop:0 red, stop:1 blue"), 0xFF00_6B2A),
            (g("\(across), stop:0 rgba(255, 0, 0, 0), stop:1 blue"), 0x8000_00FF),
            (g("\(across), stop:0 transparent, stop:1 rgba(0, 0, 255, 0)"), 0),
            ("QLinearGradient(\(across), stop:0 red, stop:1 blue)", 0xFF80_0080),
            // Qt leaves out a stop past 0 to 1, reads a place that is not a number as 0, puts a later stop at a place in
            // the earlier one's, and with no stops draws black to white
            (g("\(across), stop:-1 red, stop:1 blue"), blue),
            (g("\(across), stop:-1 red, stop:0.5 lime, stop:1 blue"), 0xFF00_FF00),
            (g("\(across), stop:a red, stop:1 blue"), 0xFF80_0080),
            (g("\(across), stop:0 red, stop:0 lime, stop:1 blue"), 0xFF00_8080),
            (g("\(across), stop:0 red, stop:1 blue, stop:1 lime"), 0xFF80_8000),
            (g("\(across), stop:2 red"), 0xFF80_8080),
            ("qlineargradient()", 0xFF00_0000),
            // Past the line between its points, or with no line, the colour of the end
            (g("x1:0.6, y1:0, x2:1, y2:0, stop:0 red, stop:1 blue"), red),
            (g("x1:0, y1:0, x2:0.25, y2:0, stop:0 red, stop:1 blue"), blue),
            (g("\(across), stop:0 red, stop:0.2 blue"), blue),
            (g("stop:0 red, stop:1 blue"), red),
            (g("\(across), stop:0 red"), red),
            ("qradialgradient(cx:0.5, cy:0.5, radius:0.5, fx:0.5, fy:0.5, stop:0 red, stop:1 blue)", red),
            // As a background is drawn, its first stop, where Qt has another colour at each edge (docs/divergences.md)
            ("qconicalgradient(cx:0.5, cy:0.5, angle:0, stop:0 red, stop:1 blue)", red),
        ]
        for (gradient, colour) in cases {
            for sheet in [
                "border: 11px solid \(gradient)", "border: 11px solid \(gradient); color: yellow",
                "border: 11px solid green; border-color: \(gradient)",
            ] {
                #expect(LabelStyle.parse(sheet).borderColor == colour, "\(sheet)")
                #expect(
                    LabelStyle.parse(sheet, selectors: LabelStyle.textBoxSelectors).borderColor == colour, "\(sheet)")
                #expect(
                    ButtonStyle.of(bar: "", button: sheet, state: ButtonState()).style.borderColor == colour,
                    "\(sheet)")
                #expect(ButtonStyle.bar(sheet).borderColor == colour, "\(sheet)")
            }
        }
    }

    @Test func aGradientQtCannotReadIsNoColour() {
        // Each as Qt 6.4.2 draws a label with it, with no background
        let across = "x1:0, y1:0, x2:1, y2:0"
        for gradient in [
            "qlineargradientx(\(across), stop:0 red, stop:1 blue)",
            "qradialgradientx(stop:0 red, stop:1 blue)",
            "qlineargradient(\(across), stop: red, stop:1 blue)",
            "qlineargradient(\(across), stop:0, stop:1 blue)",
            "qlineargradient(\(across), stop:0 red blue, stop:1 blue)",
            "qlineargradient(\(across), 0, stop:0 red, stop:1 blue)",
            "qconicalgradient(angle:0, stop: red, stop:1 blue)",
        ] {
            #expect(LabelStyle.parse("background: \(gradient)").background == nil, "\(gradient)")
        }
    }

    @Test func aGradientIsDrawnWithTheStopsQtKeepsInTheirOrder() {
        let red = 0xFFFF_0000
        let lime = 0xFF00_FF00
        let blue = 0xFF00_00FF
        #expect(
            LabelStyle.parse(
                "background: qlineargradient(x1:0, y1:0, x2:1, y2:0, stop:1 blue, stop:0.5 red, stop:0 red, stop:-1 blue, stop:0 lime)"
            ).background == gradient(0, 0, 1, 0, [(0, lime), (0.5, red), (1, blue)]))
        #expect(
            LabelStyle.parse(
                "background: qlineargradient(x1:0, y1:0, x2:1, y2:0, stop:-0 red, stop:0 lime, stop:1 blue)"
            )
            .background == gradient(0, 0, 1, 0, [(0, lime), (1, blue)]))
        #expect(
            LabelStyle.parse("background: qlineargradient(x1:0, y1:0, x2:1, y2:0, STOP:0 red, Stop:1 blue)").background
                == gradient(0, 0, 1, 0, [(0, red), (1, blue)]))
        #expect(
            LabelStyle.parse("background: qlineargradient(x1:0, y1:0, x2:1, y2:0, stop:2 red)").background
                == gradient(0, 0, 1, 0, [(0, 0xFF00_0000), (1, 0xFFFF_FFFF)]))
        // A radial one is drawn as its first stop, the one Qt has at its centre
        #expect(
            LabelStyle.parse(
                "background: qradialgradient(cx:0.5, cy:0.5, radius:0.5, fx:0.5, fy:0.5, stop:0.5 red, stop:0.2 blue)"
            ).background == .solid(blue))
    }

    @Test func aStopAtAPercentageIsAtItsNumber() {
        // Each as Qt 6.4.2 draws it, which leaves out 50% as past 1
        let red = 0xFFFF_0000
        func g(_ stops: String) -> LabelFill? {
            LabelStyle.parse("background: qlineargradient(x1:0, y1:0, x2:1, y2:0, \(stops))").background
        }
        #expect(g("stop:0 red, stop:50% lime, stop:1 blue") == gradient(0, 0, 1, 0, [(0, red), (1, 0xFF00_00FF)]))
        #expect(
            g("stop:0 red, stop:0.5% lime, stop:1 blue")
                == gradient(0, 0, 1, 0, [(0, red), (0.5, 0xFF00_FF00), (1, 0xFF00_00FF)]))
    }

    @Test func theCommaAfterAGradientsArgumentMayBeLeftOut() {
        // Each as Qt 6.4.2 draws it
        let red = 0xFFFF_0000
        let blue = 0xFF00_00FF
        func g(_ arguments: String) -> LabelFill? {
            LabelStyle.parse("background: qlineargradient(\(arguments))").background
        }
        #expect(g("x1:0 y1:0 x2:1 y2:1 stop:0 red stop:1 blue") == gradient(0, 0, 1, 1, [(0, red), (1, blue)]))
        #expect(
            g("x1 : 0, y1:0, x2:1, y2:0, stop : 0 red stop :1 blue") == gradient(0, 0, 1, 0, [(0, red), (1, blue)]))
        #expect(
            g("x1:0, y1:0, x2:1, y2:0, stop:0 red, stop:0.5 lime stop:1 blue")
                == gradient(0, 0, 1, 0, [(0, red), (0.5, 0xFF00_FF00), (1, blue)]))
        // A word that is no argument's still takes the gradient away
        for arguments in [
            "x1:0, y1:0, x2:1, y2:0, stop:0 red, stop:1 blue, x1:0 0",
            "x1:0, y1:0, x2:1, y2:0, stop:0 red, stop:1 blue :0",
            "x1:0, y1:0, x2:1, y2:0, stop:0 red blue stop:1 blue",
            "x1:0, y1:0, x2:1, y2:0, stop:0 red, stop:1 blue, y2 1",
        ] {
            #expect(g(arguments) == nil, "\(arguments)")
        }
    }

    @Test func aGradientWithOnlySpaceBeforeACommaIsNoColour() {
        // Each as Qt 6.4.2 draws it, which reads a comma at the very end only with the `)` right after it
        let across = "x1:0, y1:0, x2:1, y2:0"
        func g(_ arguments: String) -> LabelFill? {
            LabelStyle.parse("background: qlineargradient(\(arguments))").background
        }
        for arguments in [
            "\(across), stop:0 red, stop:1 blue, ", "\(across), stop:0 red,, stop:1 blue",
            "\(across), stop:0 red, stop:1 blue,,",
            ", \(across), stop:0 red, stop:1 blue", ",",
        ] {
            #expect(g(arguments) == nil, "\(arguments)")
        }
        let expected = gradient(0, 0, 1, 0, [(0, 0xFFFF_0000), (1, 0xFF00_00FF)])
        for arguments in ["\(across), stop:0 red, stop:1 blue,", " \(across), stop:0 red, stop:1 blue ,"] {
            #expect(g(arguments) == expected, "\(arguments)")
        }
    }

    @Test func aGradientWithAWordThatIsNotOneOfQtsTermsIsNoColour() {
        // Each as Qt 6.4.2 draws it: a stop's colour, its place and another argument's value are each one term, and a
        // name is a name, so a stray mark after one takes the gradient away where the app drew a stop black
        let across = "x1:0, y1:0, x2:1, y2:0"
        func g(_ arguments: String) -> LabelFill? {
            LabelStyle.parse("background: qlineargradient(\(arguments))").background
        }
        for arguments in [
            "\(across), stop:0 red; stop:1 blue",
            "x1:0; y1:0; x2:1; y2:0; stop:0 red; stop:1 blue",
            "x1:0, y1:0, x2:0, y2:1,\n  stop:0 #333333;\n  stop:1 #0000ff",
            "\(across), stop:0 red, stop:1 blue.",
            "\(across), stop:0 red, stop:1 blue>",
            "\(across), stop:0 red, stop:1 blue:",
            "\(across), stop:0 red, stop:1 \"blue\"x",
            "\(across), stop:0 red, stop:1 rgb(0, 0, 255)x",
            "\(across), stop:0 +red, stop:1 blue",
            "\(across), stop:0. red, stop:1 blue",
            "x1:0, y1:0, x2:1., y2:0, stop:0 red, stop:1 blue",
            "\(across), 1x:1, stop:0 red, stop:1 blue",
        ] {
            #expect(g(arguments) == nil, "\(arguments)")
        }
        let blue = 0xFF00_00FF
        // A name that is no colour is one term, a sign makes one with a number, and Qt passes over a sign alone
        #expect(g("\(across), stop:0 -red, stop:1 blue") == gradient(0, 0, 1, 0, [(0, CssColor.invalid), (1, blue)]))
        #expect(g("\(across), stop:+0.5 red, stop:1 'blue'") == gradient(0, 0, 1, 0, [(0.5, 0xFFFF_0000), (1, blue)]))
        #expect(
            g("x1:+, y1:0, x2:+1, y2:0, -x:1, stop:-0 red, stop:1 blue")
                == gradient(0, 0, 1, 0, [(0, 0xFFFF_0000), (1, blue)]))
    }

    @Test func aGradientsArgumentMayHaveSpaceAfterItsColon() {
        // As Qt 6.4.2 draws them, written as Geyser's gauges and Mudlet's own tests write them
        #expect(
            LabelStyle.parse("background: qlineargradient(x1: 0, y1: 0, x2: 1, y2: 0, stop: 0 red, stop: 1 blue)")
                .background
                == gradient(0, 0, 1, 0, [(0, 0xFFFF_0000), (1, 0xFF00_00FF)]))
        #expect(
            LabelStyle.parse(
                "background-color: QLinearGradient( x1: 0, y1: 0, x2: 0, y2: 1, stop: 0 #98f041, stop: 0.1 #8cf029, stop: 0.49 #66cc00, stop: 0.5 #52a300, stop: 1 #66cc00)"
            ).background
                == gradient(
                    0, 0, 0, 1,
                    [(0, 0xFF98_F041), (0.1, 0xFF8C_F029), (0.49, 0xFF66_CC00), (0.5, 0xFF52_A300), (1, 0xFF66_CC00)]))
    }

    @Test func aGradientWhosePointsAreTheSameIsItsFirstStop() {
        // As Qt 6.4.2 draws it, where Android draws its last
        let cases: [(String, Int)] = [
            ("qlineargradient(stop:0 red, stop:1 blue)", 0xFFFF_0000),
            ("qlineargradient(x1:0.3, y1:0.2, x2:0.3, y2:0.2, stop:0.6 blue, stop:0.4 red)", 0xFFFF_0000),
            ("qlineargradient(  )", 0xFF00_0000),
        ]
        for (gradient, colour) in cases {
            #expect(LabelStyle.parse("background: \(gradient)").background == .solid(colour), "\(gradient)")
        }
    }

    @Test func aSheetDrawsTheBoxItselfOrLeavesItToTheLabelsColour() {
        // Qt fills a label with the colour `setBackgroundColor()` gave it only where its sheet draws no background,
        // no image and no border but the native one
        for leaves in [
            "", "color: yellow", "padding: 10px", "margin: 10px", "font-size: 12pt",
            "qproperty-alignment: 'AlignCenter'",
            // No style for the top edge
            "border-width: 4px", "border-color: yellow", "border-width: 4px; border-color: yellow",
            "border-left: 4px solid yellow",
            "border-bottom-style: solid",
            "border-style: native", "border: native", "border: 4px native yellow", "border-top-style: native",
            "border-style: native solid",
            "border: 4px solid yellow; border-style: native", "border-radius: -3px",
            // No file, colour or gradient
            "border-image: none", "border-image: url(frame.png); border-image: none", "background: none",
            "background-color: red; background-color: none",
            "background-image: none", "background: url(tile.png) none",
            "background-image: url(tile.png); background: none",
            "background-repeat: no-repeat",
            "outline: 4px solid yellow", "selection-background-color: navy",
        ] {
            #expect(!LabelStyle.parse(leaves).drawsBox, "\(leaves)")
            #expect(!LabelStyle.parse("QLabel { \(leaves) }").drawsBox, "\(leaves)")
        }
        for draws in [
            "border: 4px solid yellow", "border: none", "border: 0", "border: nonsense", "border: yellow native",
            "border: solid",
            "border-style: solid", "border-style: none",
            "border-style: solid native", "border-top: 4px solid yellow", "border-top: 4px", "border-top: none",
            "border-top-style: solid",
            "border-radius: 20px", "border-radius: 0", "border-top-left-radius: 20px",
            "border-bottom-right-radius: 5px",
            "border-style: native; border-radius: 4px",
            "border-image: url(frame.png)", "background-image: url(tile.png)", "background: url(tile.png)",
            "background-image: url(tile.png); background-image: none",
            "background: none url(tile.png)", "background: transparent", "background-color: rgba(0, 0, 255, 100)",
            "background: navy",
            "background: qlineargradient(x1:0, y1:0, x2:0, y2:1, stop:0 red, stop:1 blue)", "image: url(icon.png)",
            "image: none",
        ] {
            #expect(LabelStyle.parse(draws).drawsBox, "\(draws)")
            #expect(LabelStyle.parse("QLabel { \(draws) }").drawsBox, "\(draws)")
        }
        // The colour Mudlet writes after a sheet of rules is not read, so it is drawn where the rules leave the box
        let added = "\nbackground-color: rgba(255, 0, 0, 255);"
        #expect(!LabelStyle.parse("QLabel { color: yellow }\(added)").drawsBox)
        #expect(LabelStyle.parse("QLabel { border: 2px solid white; border-radius: 6px }\(added)").drawsBox)
        #expect(LabelStyle.parse("QLabel { border: 2px solid white; border-radius: 6px }\(added)").background == nil)
    }

    @Test func gradientsAndImages() {
        let style = LabelStyle.parse(
            "background-color: qlineargradient(spread:pad, x1:0, y1:0, x2:0, y2:1, stop:0 rgba(255, 0, 0, 255), stop:1 #0000ff);"
                + "border-image: url(\"/data/hp.png\") 0 0 0 0 stretch stretch;"
        )
        #expect(style.background == gradient(0, 0, 0, 1, [(0, 0xFFFF_0000), (1, 0xFF00_00FF)]))
        #expect(style.borderImage == "/data/hp.png")
        let tiled = LabelStyle.parse("background: #222 url(tile.png) repeat-x;")
        #expect(tiled.background == .solid(0xFF22_2222))
        #expect(tiled.backgroundImage == "tile.png")
        // `repeat` is not one of Qt's repeats, so it reads it as a colour it does not know, which it draws black
        #expect(LabelStyle.parse("background: #222 url(tile.png) repeat;").background == .solid(CssColor.invalid))
        // Radial and conical gradients are drawn as their first colour
        #expect(
            LabelStyle.parse("background: qradialgradient(cx:0.5, cy:0.5, radius:1, stop:0 lime, stop:1 black)")
                .background
                == .solid(0xFF00_FF00))
    }

    @Test func lengthsInPixelsOrPoints() {
        #expect(LabelStyle.length("4") == 4)
        #expect(LabelStyle.length("4px") == 4)
        #expect(LabelStyle.length("9pt") == 12)
        #expect(LabelStyle.length(".5PX").map { $0 * 3 } == 1.5)
        #expect(LabelStyle.length("2em") == nil)
        #expect(LabelStyle.length("bold") == nil)
    }

    @Test func aBoxsLengthsAreInPixelsAndAnyOtherUnitIsNone() {
        // Qt reads a box's lengths in px or with no unit, and one in pt, or cm, as 0, which takes away the one before
        #expect(LabelStyle.parse("padding: 30pt").padding == .zero)
        #expect(LabelStyle.parse("padding: 10px; padding: 30pt").padding == .zero)
        #expect(LabelStyle.parse("padding: 10px; padding: 30pt 5px").padding == edges(0, 5, 0, 5))
        #expect(LabelStyle.parse("padding: 10px; padding: 2cm").padding == .zero)
        #expect(LabelStyle.parse("margin: 10px; margin: 30PT").margin == .zero)
        #expect(LabelStyle.parse("margin: 30").margin == edges(30, 30, 30, 30))
        #expect(LabelStyle.parse("border: 8pt solid red").drawnBorderWidth == 0)
        #expect(LabelStyle.parse("border: 4px solid red; border: 8pt solid lime").drawnBorderWidth == 0)
        #expect(LabelStyle.parse("border: 4px solid red; border-width: 8pt").drawnBorderWidth == 0)
        #expect(LabelStyle.parse("border: 8 solid red").drawnBorderWidth == 8)
        #expect(LabelStyle.parse("border-radius: 40px; border-radius: 20pt").borderRadius == 0)
        #expect(LabelStyle.parse("border-radius: 40").borderRadius == 40)
        // However long the number
        #expect(LabelStyle.parse("padding: 10px; padding: \(String(repeating: "9", count: 40))pt").padding == .zero)
        // The app has no font of Qt's to measure em and ex by, so those leave what was set; the `border` shorthand
        // has set the width back to none by then
        #expect(LabelStyle.parse("padding: 10px; padding: 2em").padding == edges(10, 10, 10, 10))
        #expect(LabelStyle.parse("border: 4px solid red; border-width: 1ex").drawnBorderWidth == 4)
        #expect(LabelStyle.parse("border: 4px solid red; border: 2em solid lime").drawnBorderWidth == 0)
        #expect(LabelStyle.parse("border: 2em solid red").drawnBorderWidth == 0)
        #expect(
            LabelStyle.parse("padding: 30px", selectors: LabelStyle.textBoxSelectors).padding == edges(30, 30, 30, 30))
        #expect(
            LabelStyle.parse("padding: 10px; padding: 30pt", selectors: LabelStyle.textBoxSelectors).padding == .zero)
    }

    @Test func aFontSizeNeedsItsUnit() {
        // Qt takes a number with no unit, or another than px and pt, for no size, and keeps the one before it
        #expect(LabelStyle.parse("font-size: 30").fontSizePx == nil)
        #expect(LabelStyle.parse("font-size: 20px; font-size: 30").fontSizePx == 20)
        #expect(LabelStyle.parse("font-size: 20px; font-size: 30.0").fontSizePx == 20)
        #expect(LabelStyle.parse("font-size: 20px; font-size: 2em").fontSizePx == 20)
        #expect(LabelStyle.parse("font-size: 20px; font-size: 5mm").fontSizePx == 20)
        #expect(LabelStyle.parse("font-size: 20px; font-size: 30PT").fontSizePx == 40)
        #expect(LabelStyle.parse("font-size: 20pt; font-size: 30px").fontSizePx == 30)
        #expect(LabelStyle.parse("font-size: 30", selectors: LabelStyle.textBoxSelectors).fontSizePx == nil)
        #expect(LabelStyle.fontSize("30px") == 30)
        #expect(LabelStyle.fontSize(" 30pt ") == 40)
        #expect(LabelStyle.fontSize("30") == nil)
        #expect(LabelStyle.fontSize("large") == nil)
        // A space before the unit ends the number, which then has none
        #expect(LabelStyle.fontSize("30 pt") == nil)
        #expect(LabelStyle.parse("font-size: 30 px").fontSizePx == nil)
        #expect(LabelStyle.parse("font-size: 20px; font-size: 30 pt").fontSizePx == 20)
        #expect(LabelStyle.parse("font-size: 20px; font-size: 30\tpx").fontSizePx == 20)
    }

    @Test func theShorthandsSetWhatTheyDoNotNameBackToNone() {
        let background = LabelStyle.parse("background: #222 url(tile.png); background: red")
        #expect(background.background == .solid(0xFFFF_0000))
        #expect(background.backgroundImage == nil)
        #expect(LabelStyle.parse("background-color: red; background: url(tile.png)").background == nil)
        // `background-color` names only the colour
        #expect(LabelStyle.parse("background: url(tile.png); background-color: red").backgroundImage == "tile.png")
        let border = LabelStyle.parse("border: 3px solid red; border: 2px")
        #expect(border.borderWidth == 2)
        #expect(!border.borderStyled)
        #expect(border.borderColor == nil)
        #expect(LabelStyle.parse("border-width: 3px; border-style: solid; border: blue").borderWidth == 0)
    }

    @Test func whatQtDrawsAsNothingIsNotDrawn() {
        // A negative radius is none, a size of 0 or less keeps the one before it, and one stop is one colour
        #expect(LabelStyle.parse("border-radius: 4px; border-radius: -3px").borderRadius == 0)
        #expect(LabelStyle.parse("font-size: 10px; font-size: 0px").fontSizePx == 10)
        #expect(LabelStyle.parse("font-size: 10px; font-size: -2pt").fontSizePx == 10)
        #expect(
            LabelStyle.parse("background: qlineargradient(x1:0, y1:0, x2:0, y2:1, stop:0.5 lime)").background
                == .solid(0xFF00_FF00))
        // A size in px is a whole number to Qt, so one under half a pixel is 0 and keeps the one before it too
        #expect(LabelStyle.parse("font-size: 10px; font-size: 0.3px").fontSizePx == 10)
        #expect(LabelStyle.parse("font-size: 10px; font-size: .0001px").fontSizePx == 10)
        #expect(LabelStyle.parse("font-size: 0.5px").fontSizePx == 1)
        #expect(LabelStyle.parse("font-size: 12.5px").fontSizePx == 13)
        #expect(LabelStyle.parse("font-size: 10PT").fontSizePx == 10 * LabelStyle.pxPerPt)
        // A rich text's `style` is read by the same rule
        #expect(LabelStyle.fontSize("12.5px") == 13)
        #expect(LabelStyle.fontSize("12.5pt") == 12.5 * LabelStyle.pxPerPt)
        for none in ["0px", "0pt", "-5px", "-2pt", "0.4px"] {
            #expect(LabelStyle.fontSize(none) == nil, "\(none)")
        }
    }

    @Test func noLengthIsLongerThanAScreenCouldShow() {
        // Thirty-nine digits are a float that is infinite once a screen's density multiplies it; forty are infinite
        // as read
        for huge in ["90000", "2" + String(repeating: "0", count: 38), "1" + String(repeating: "0", count: 39)] {
            #expect(LabelStyle.length(huge) == LabelStyle.maxLength, "\(huge)")
            #expect(LabelStyle.length("\(huge)px") == LabelStyle.maxLength, "\(huge)")
            #expect(LabelStyle.length("\(huge)pt") == LabelStyle.maxLength, "\(huge)")
            #expect(LabelStyle.length("-\(huge)") == -LabelStyle.maxLength, "\(huge)")
            let style = LabelStyle.parse(
                "border-radius: \(huge)px; border: \(huge)px solid red; padding: \(huge); margin: -\(huge) 0; font-size: \(huge)pt"
            )
            #expect(style.borderRadius == 4096, "\(huge)")
            #expect(style.drawnBorderWidth == 4096, "\(huge)")
            #expect(style.padding == edges(4096, 4096, 4096, 4096), "\(huge)")
            #expect(style.margin == edges(-4096, 0, -4096, 0), "\(huge)")
            #expect(style.fontSizePx == 4096, "\(huge)")
        }
        // A point is more than a pixel
        #expect(LabelStyle.length("4000pt") == 4096)
        #expect(LabelStyle.length("4095.5px") == 4095.5)
    }

    @Test func aGradientsNumbersAreOnesAScreenCanDraw() {
        let red = 0xFFFF_0000
        let blue = 0xFF00_00FF
        // There is no gradient between points that are not numbers or are infinitely far apart
        let fill = LabelStyle.parse(
            "background: qlineargradient(x1:NaN, y1:-Infinity, x2:1e39, y2:0.5, stop:0 red, stop:NaN lime, stop:1 blue)"
        ).background
        #expect(fill == gradient(0, -4096, 4096, 0.5, [(0, red), (1, blue)]))
        // The one stop left of two is one colour
        #expect(
            LabelStyle.parse("background: qlineargradient(x1:0, y1:0, x2:0, y2:1, stop:0 red, stop:NaN blue)")
                .background
                == .solid(red))
    }

    @Test func noneTakesAwayOnlyWhatQtTakesAwayWithIt() {
        // `background-image` takes only a file, so `none` leaves the one before it; the shorthand takes it away
        #expect(
            LabelStyle.parse("background-image: url(tile.png); background-image: none").backgroundImage == "tile.png")
        #expect(LabelStyle.parse("background-image: url(tile.png); background: none").backgroundImage == nil)
        // In the shorthand `none` is the image's, not the colour's
        #expect(LabelStyle.parse("background: red none").background == .solid(0xFFFF_0000))
        // It takes away the file named before it in the same shorthand, and not one named after it
        #expect(LabelStyle.parse("background: url(tile.png) none").backgroundImage == nil)
        #expect(LabelStyle.parse("background: none url(tile.png)").backgroundImage == "tile.png")
        let green = LabelStyle.parse("background: #00ff00 url(tile.png) NONE")
        #expect(green.background == .solid(0xFF00_FF00))
        #expect(green.backgroundImage == nil)
        #expect(LabelStyle.parse("background: #00ff00 none url(tile.png)").backgroundImage == "tile.png")
        #expect(
            LabelStyle.parse("background: url(tile.png) none", selectors: LabelStyle.textBoxSelectors).backgroundImage
                == nil)
        #expect(LabelStyle.parse("background-color: red; background-color: none").background == nil)
        #expect(LabelStyle.parse("border-image: url(frame.png); border-image: none").borderImage == nil)
    }

    @Test func aLongSheetDoesNotOverflowTheStack() {
        // Each 100 kB, read in a thread with a stack smaller than the app's, and the rule after it still applies
        let n = 100 * 1024
        let after = " QLabel { background: red }"
        let sheets = [
            String(repeating: "Q", count: n) + " { color: blue }\(after)",
            String(repeating: "QWidget ", count: n / 8) + "{ color: blue }\(after)",
            "@charset \"" + String(repeating: "x", count: n) + "\";\(after)",
            "@import \"" + String(repeating: "x", count: n) + "\";\(after)",
            "@import url(\"" + String(repeating: "x", count: n) + "\");\(after)",
            "@import \"x\" " + String(repeating: "a,", count: n / 2) + "a;\(after)",
            "@media " + String(repeating: "a,", count: n / 2) + "a { QLabel { color: blue } }\(after)",
        ]
        for sheet in sheets {
            let result = ParsedOnThread()
            let done = DispatchSemaphore(value: 0)
            let thread = Thread {
                result.style = LabelStyle.parse(sheet)
                done.signal()
            }
            thread.stackSize = 512 * 1024
            thread.start()
            done.wait()
            #expect(result.style?.background == .solid(0xFFFF_0000), "\(sheet.prefix(16))")
        }
    }

    private final class ParsedOnThread: @unchecked Sendable {
        var style: LabelStyle?
    }

    /// How much longer parsing a sheet eight times as large takes than one of base: about 8 where the parser takes as
    /// long as a sheet is long, 64 where it is quadratic. A ratio rather than a limit, as a debug build on a shared CI
    /// simulator is many times slower than here, and a limit loose enough for it would let a quadratic parser through
    private func growth(base: Int, _ parse: (Int) -> Void) -> Double {
        func seconds(_ n: Int) -> Double {
            let duration = ContinuousClock().measure { parse(n) }
            return Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        }
        // The fastest of a few runs of each, taken in turn, so that a stretch of a busy simulator slows both sizes
        // rather than only the large one
        var small = Double.infinity
        var large = Double.infinity
        _ = seconds(base)
        for _ in 0..<3 {
            small = min(small, seconds(base))
            large = min(large, seconds(base * 8))
        }
        return large / max(small, 0.000_5)
    }

    private static let linearGrowth = 24.0

    @Test func manyDeclarationsQtSkipsTakeAsLongAsTheyAreLong() {
        // Each skipped one looking for the end of its block afresh would take 160 kB of them seconds, not milliseconds
        func sheet(_ n: Int) -> String { "QLabel { color: red; " + String(repeating: "a b; ", count: n) + "}" }
        let ratio = growth(base: 8 * 1024) { _ = LabelStyle.parse(sheet($0)) }
        #expect(ratio < Self.linearGrowth, "\(ratio) times as long")
        let style = LabelStyle.parse(sheet(32 * 1024))
        #expect(style.color == 0xFFFF_0000)
    }

    @Test func manyRulesEachOpeningWithADeclarationQtSkipsTakeAsLongAsTheyAreLong() {
        // Each skipped one looking for a `;` past its block would take 256 kB of them seconds, not milliseconds
        func sheet(_ n: Int) -> String { String(repeating: "Q{a}", count: n) + "QLabel { color: red }" }
        let ratio = growth(base: 16 * 1024) { _ = LabelStyle.parse(sheet($0)) }
        #expect(ratio < Self.linearGrowth, "\(ratio) times as long")
        let style = LabelStyle.parse(sheet(64 * 1024))
        #expect(style.color == 0xFFFF_0000)
    }

    @Test func manyKeywordsWithNoBlockTakeAsLongAsTheyAreLong() {
        // Each looking for a block's brace to the sheet's end would take 2 MB of them seconds, not milliseconds
        func sheet(_ n: Int) -> String { String(repeating: "@a}", count: n) + "QLabel { color: red }" }
        let ratio = growth(base: 64 * 1024) { _ = LabelStyle.parse(sheet($0)) }
        #expect(ratio < Self.linearGrowth, "\(ratio) times as long")
        let style = LabelStyle.parse(sheet(768 * 1024))
        #expect(style.color == 0xFFFF_0000)
    }

    @Test func aLongNumberTakesAsLongAsItIsLong() {
        // A number split every way between the parts that could take its digits would take 32 kB of them seconds
        let ratio = growth(base: 8 * 1024) { n in
            let digits = String(repeating: "1", count: n)
            _ = LabelStyle.parse("padding: 3px; padding: \(digits)_")
            _ = LabelStyle.parse("border: 10px solid red; border: \(digits)_ solid red")
        }
        #expect(ratio < Self.linearGrowth, "\(ratio) times as long")
        let digits = String(repeating: "1", count: 32 * 1024)
        let padded = LabelStyle.parse("padding: 3px; padding: \(digits)_")
        let bordered = LabelStyle.parse("border: 10px solid red; border: \(digits)_ solid red")
        #expect(padded.padding == edges(3, 3, 3, 3))
        #expect(bordered.drawnBorderWidth == 0)
        #expect(
            LabelStyle.parse("border: \(String(repeating: "0", count: 32 * 1024))10px solid red").drawnBorderWidth == 10
        )
    }

    @Test func whatItCannotReadLeavesTheRestAlone() {
        let style = LabelStyle.parse(
            "color: nonsense; font-size: large; padding: 1px 2px 3px 4px 5px; ; ; background-color: #00ff00 !important")
        // A colour Qt does not know is its invalid one, which it draws black
        #expect(style.color == CssColor.invalid)
        #expect(style.fontSizePx == nil)
        #expect(style.padding == .zero)
        #expect(style.background == .solid(0xFF00_FF00))
        #expect(LabelStyle.parse("") == LabelStyle())
    }
}

// Numbers of any length, as Kotlin's toDouble() reads them, whatever Swift's Double(String) takes
@Suite struct DecimalDoubleTests {
    @Test func aNumberOfAnyLengthIsRead() {
        let zeros = String(repeating: "0", count: 32 * 1024)
        #expect(decimalDouble(zeros + "10") == 10)
        #expect(decimalDouble("-" + zeros + "2.5") == -2.5)
        #expect(decimalDouble("0." + zeros + "1e" + String(32 * 1024 + 1)) == 1)
        #expect(decimalDouble(String(repeating: "1", count: 32 * 1024)) == .infinity)
        #expect(decimalDouble("1" + String(repeating: "0", count: 400) + "e-400") == 1)
        #expect(decimalDouble("1e99999999999999") == .infinity)
        #expect(decimalDouble("-1e-99999999999999") == 0)
        #expect(decimalDouble(".5") == 0.5)
        #expect(decimalDouble("5.") == 5)
    }

    @Test func whatIsNoNumberStaysNone() {
        for text in ["", ".", "e5", "1e", "1x", "+", "--1", "1e+"] {
            #expect(decimalDouble(text) == nil, "\(text)")
        }
    }
}
