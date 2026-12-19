import Testing
@testable import MudletCore

/// The rich text subset the app draws of a label
struct RichTextTests {
    private let base = RichText.Style(sizePx: 12)

    private func parse(_ html: String) -> RichText {
        RichText.parse(html, baseSizePx: 12)
    }

    // base with change made to it
    private func styled(_ change: (inout RichText.Style) -> Void) -> RichText.Style {
        var style = base
        change(&style)
        return style
    }

    /// How many times as long the html make(8 * n) gives takes to read as make(n)'s, as LabelStyleTests' growth
    private func growth(_ n: Int, _ make: (Int) -> String) -> Double {
        timesAsLong(make(n), make(8 * n)) { _ = parse($0) }
    }

    private func pair(_ size: (Float, Float)?) -> [Float]? {
        size.map { [$0.0, $0.1] }
    }

    @Test func whatGeyserLabelEchoWrites() {
        // Geyser.Label:echo("HP <b>full</b>") with the label's format centred and its colour gold at 9 pt
        let text = parse(#"<div align="center" style="color: #ffd700; font-size: 9pt; "><font face ="Ubuntu Mono"><i>HP <b>full</b></i></font></div>"#)
        let style = styled {
            $0.color = 0xFFFF_D700
            $0.family = "Ubuntu Mono"
            $0.italic = true
        }
        var bold = style
        bold.bold = true
        #expect(text.blocks == [RichText.Block(align: .center, spans: [RichText.Span("HP ", style), RichText.Span("full", bold)])])
        #expect(text.plain == "HP full")
    }

    @Test func spacesCollapseAsInHtmlAndLineBreaksAndParagraphsSplitLines() {
        let text = parse("  one \n  two<br>  three<p>four</p><center>five</center>six&nbsp;&nbsp;seven")
        #expect(text.plain == "one two\nthree\nfour\nfive\nsix\u{A0}\u{A0}seven")
        #expect(text.blocks.map(\.align) == [nil, nil, .center, nil])
    }

    @Test func spansAndFonts() {
        let text = parse(
            "<u>u</u><s>s</s><span style=\"background-color: red; font-weight: 700; font-size: 6px\">big</span>" +
                "<font color=\"#00ff00\" size=\"+2\">green</font><font size=1>small</font>" +
                "<span style='text-decoration: line-through; font-style: italic'>x</span>"
        )
        #expect(
            text.blocks.map(\.spans) == [[
                RichText.Span("u", styled { $0.underline = true }),
                RichText.Span("s", styled { $0.strike = true }),
                RichText.Span("big", styled {
                    $0.background = 0xFFFF_0000
                    $0.bold = true
                    $0.sizePx = 6
                }),
                RichText.Span("green", styled {
                    $0.color = 0xFF00_FF00
                    $0.sizePx = 18
                }),
                RichText.Span("small", styled { $0.sizePx = 12 * 0.7 }),
                RichText.Span("x", styled {
                    $0.strike = true
                    $0.italic = true
                }),
            ]]
        )
    }

    @Test func aStylesFontSizeNeedsItsUnit() {
        // Qt reads a `style`'s `font-size` as a sheet's: with no unit it is no size
        let text = parse("<span style=\"font-size: 30\">a</span><span style=\"font-size: 30px\">b</span><span style=\"font-size: 30pt\">c</span>")
        #expect(text.blocks.map(\.spans) == [[RichText.Span("a", base), RichText.Span("b", styled { $0.sizePx = 30 }), RichText.Span("c", styled { $0.sizePx = 40 })]])
        // Nor is it one with a space before the unit, or of 0 or less, which would hide the text; px are whole
        for none in ["30 px", "30 pt", "0px", "0pt", "-5px", "0.4px"] {
            #expect(parse("<span style=\"font-size: \(none)\">a</span>").blocks.map(\.spans) == [[RichText.Span("a", base)]], "\(none)")
        }
        #expect(parse("<span style=\"font-size: 12.5px\">a</span>").blocks.map(\.spans) == [[RichText.Span("a", styled { $0.sizePx = 13 })]])
        // A `font`'s `size` Qt reads as a whole number, else 0, the smallest size, 0.7 of the label's, from 3 only with a
        // + or - first, and over a size set in it: as Qt 6.4.2 sizes them in a label
        func font(_ size: String) -> Float? {
            let spans = parse("<font size=\"\(size)\">a<span style=\"font-size: 30px\">b</span></font>").blocks.first?.spans
            return spans?.count == 1 ? spans?[0].style.sizePx : nil
        }
        #expect(["0px", "12px", " +1", " 5", "-0px", "7"].map(font) == [0.7, 0.7, 0.7, 1.5, 1, 2.4].map { 12 * $0 })
    }

    @Test func coloursAsQtReadsThemInText() {
        // Each as Qt 6.4.2 draws it inside a span whose text is blue and whose background is blue
        let blue = 0xFF00_00FF
        func inner(_ css: String) -> RichText.Style? {
            parse("<span style=\"color: blue; background: blue\"><span style=\"\(css)\">a</span></span>").blocks.first?.spans.first?.style
        }
        // Text it reads no colour for is black, and a `#` that is not a colour leaves the declaration out
        for black in ["nosuch", "rgba(255,0,0)", "rgb(300,0,0)", "red blue", "none", "3px", "RGB(255,0,0)"] {
            #expect(inner("color: \(black)")?.color == CssColor.invalid, "\(black)")
        }
        #expect(inner("color: hsl(120,255,128)")?.color == 0xFF01_FF01)
        #expect(inner("color: #12345")?.color == blue)
        // A background it reads no colour off is as it was, and one it cannot name is black
        for kept in ["rgba(255,0,0)", "red blue", "none", "3px", "#12345"] {
            #expect(inner("background-color: \(kept)")?.background == blue, "\(kept)")
        }
        #expect(inner("background: nosuch")?.background == CssColor.invalid)
        // Not read: Qt takes these from the palette, which the app does not have
        #expect(inner("color: palette(highlight)")?.color == CssColor.invalid)
        #expect(inner("background: palette(highlight)")?.background == blue)
        // `<font color>` takes only a name or a `#` and digits
        for black in ["nosuch", "hsl(120,255,128)", "rgb(255,0,0)", "#12345"] {
            #expect(parse("<font color=\"\(black)\">a</font>").blocks.first?.spans.first?.style.color == CssColor.invalid, "\(black)")
        }
        // An attribute given an empty value Qt passes over, also after one of the same name; one given no value at all,
        // or a space, is no colour, so black
        func font(_ attributes: String) -> Int? {
            parse("<span style=\"color: blue\"><font \(attributes)>a</font></span>").blocks.first?.spans.first?.style.color
        }
        for kept in ["color=\"\"", "color=''", "color=", "color= ", "face=\"Mono\" color=\"\""] { #expect(font(kept) == blue, "\(kept)") }
        #expect(font("color=\"red\" color=\"\"") == 0xFFFF_0000)
        for black in ["color", "color=\" \"", "color=\"red\" color"] { #expect(font(black) == CssColor.invalid, "\(black)") }
    }

    @Test func linksKeepTheirTargets() {
        let text = parse(#"Go <a href="send:north">north</a> or <a href='prompt:say '>speak</a>.<a name="anchor">here</a>"#)
        #expect(text.links == [RichText.Link("north", "send:north"), RichText.Link("speak", "prompt:say ")])
        #expect(text.plain == "Go north or speak.here")
    }

    @Test func aLinkedImageIsFollowedAsItsLinksTextIs() {
        let text = parse(#"<a href="send:n">North</a> or <a href="send:look"><img src="eye.png"></a><p><a href="send:s">S</a>"#)
        #expect(text.hrefs == ["send:n", "send:look", "send:s"])
        let link = styled { $0.href = "send:n" }
        #expect(
            text.lines.first?.pieces == [
                .text([RichText.LinkedSpan(RichText.Span("North", link), link: 0), RichText.LinkedSpan(RichText.Span(" or ", base), link: nil)]),
                .image(RichText.Image("eye.png", nil, nil), link: 1),
            ],
            "the image's tap follows its link, as Qt follows a click on it")
        guard case .text(let south) = text.lines.last?.pieces.first else {
            Issue.record("\(text.lines)")
            return
        }
        #expect(south.map(\.link) == [2], "places count on across lines")
    }

    @Test func aLineBreakEndsALineInItsBlocksAlignment() {
        let text = parse("<center>a<br>b<img src=\"i.png\"><br></center><pre>c\nd</pre>")
        #expect(text.lines.map(\.align) == [.center, .center, .center, nil, nil])
        #expect(text.lines.map(\.hasImage) == [false, true, false, false, false])
        #expect(text.lines[2].pieces == [.text([RichText.LinkedSpan(RichText.Span("", base), link: nil)])], "a trailing break's empty line")
        #expect(parse("<pre>HP&#13;&#10;MP</pre>").lines.count == 2, "a CR LF pair is one break")
        #expect(text.lines.map { $0.pieces.flatMap { piece -> [String] in if case .text(let spans) = piece { spans.map(\.span.text) } else { ["img"] } } } == [["a"], ["b", "img"], [""], ["c"], ["d"]])
    }

    @Test func linksKeepTheirTargetsAsQtReadsThem() {
        // test_mudlet_engine.py's QUOTED_LINKS and QUOTED_LINK_TARGETS: the engine follows only the href Qt reads
        let quoted = parse(
            #"<a href="send:echo 'hi'">hi</a> <a href="send:echo hp > 50">hp</a> "# +
                #"<a href="labelSaid = 'caf&eacute; &#233;'">cafe</a> <a href='labelSingle = "&amp;"'>single</a>"#
        )
        #expect(quoted.links.map(\.href) == ["send:echo 'hi'", "send:echo hp > 50", "labelSaid = 'caf\u{E9} \u{E9}'", "labelSingle = \"&amp;\""])
        #expect(quoted.plain == "hi hp cafe single")
        // ScriptLabelsTest's tapped link
        #expect(parse(#"<a href="send:say 'caf&eacute; > tea'">order</a>"#).links == [RichText.Link("order", "send:say 'caf\u{E9} > tea'")])
        // Each as QTextDocument reads it
        let qt: [(String, String)] = [
            (#"<a href='prompt:tell bob "x"'>x</a>"#, "prompt:tell bob \"x\""),
            ("<a href=send:caf&eacute;>x</a>", "send:caf\u{E9}"),
            ("<a href=send:x=1>x</a>", "send:x"),
            ("<a href=\"&AMP;&LT;&GT;&QUOT;&apos;&Eacute;&thetasym;&euro;&rarr;&nbsp;&and;\">x</a>", "&<>\"'\u{C9}\u{3D1}\u{20AC}\u{2192}\u{A0}\u{22A5}"),
            ("<a href=\"&#128;&#150;&#x9f;&#65;&#x1F600;&#x+0x41;&#+65;&#X41;\">x</a>", "\u{20AC}\u{2013}\u{178}A\u{1F600}AAA"),
            (
                "<a href=\"&foo; &amp &Amp; &thetasymx; &#; &#x; &#-1; &#0x41; &#00000065; & ;\">x</a>",
                "&foo; &amp &Amp; &thetasymx; &#; &#x; &#-1; &#0x41; &#00000065; & ;"
            ),
            ("<a href=\"a&amp;b&ampc &eacute&eacute;\">x</a>", "a&b&ampc &eacute\u{E9}"),
            ("<a href=\"  spaced  \">x</a>", "  spaced  "),
            ("<a href=\"x\" href=\"y\">x</a>", "y"),
        ]
        for (html, href) in qt { #expect(parse(html).links.map(\.href) == [href], "\(html)") }
        // A quoted value with no closing quote takes the rest of the text with it
        let unclosed = parse(#"<a href="send:echo hp > 50">hp</a> <a href="unclosed>x</a> after"#)
        #expect(unclosed.links == [RichText.Link("hp", "send:echo hp > 50")])
        #expect(unclosed.plain == "hp")
        // test_mudlet_engine.py's RAW_LT_LINKS: Qt reads a raw < in a quoted href, and a space after the tag's <
        let rawLt = parse(#"<a href="labelLt = 1 < 2">lt</a> < a href="labelSpaced = true">spaced</a>"#)
        #expect(rawLt.links == [RichText.Link("lt", "labelLt = 1 < 2"), RichText.Link("spaced", "labelSpaced = true")])
        #expect(rawLt.plain == "lt spaced")
        // An empty href is no link, to Qt as to the engine
        let empty = parse(#"<a href="">x</a> <a href=''>y</a>"#)
        #expect(empty.links == [])
        #expect(empty.plain == "x y")
    }

    @Test func entitiesAsQtReadsThem() {
        #expect(parse("caf&eacute; &AMP; &#150; fish &amp").plain == "caf\u{E9} & \u{2013} fish &")
        // Without its ; only at the end of the text
        #expect(parse("&amp chips &amp<b>x</b>").plain == "&amp chips &ampx")
        #expect(parse(#"a <b title="x > y">bold</b> c"#).plain == "a bold c")
    }

    @Test func entitiesAndWhatIsNotATag() {
        #expect(parse("a &lt;b&gt; &amp; &#65;&#x42; &unknown; 3 < 4 > 2 <3").plain == "a <b> & AB &unknown; 3 < 4 > 2 <3")
    }

    @Test func aWholeDocumentShowsOnlyItsBody() {
        let text = parse(
            "<!DOCTYPE HTML><html><head><title>t</title><style>p { color: red }</style></head>" +
                "<body style=\"font-size: 15px\"><!-- note --><p align=right>body</p></body></html>"
        )
        #expect(text.blocks == [RichText.Block(align: .right, spans: [RichText.Span("body", styled { $0.sizePx = 15 })])])
    }

    @Test func otherTagsKeepTheirTextAndUnclosedOnesEndWithTheText() {
        let text = parse("<table><tr><td>cell</td><td>two</td></tr></table><blink>on</blink><b>bold")
        #expect(text.plain == "cell    two\nonbold")
        #expect(text.blocks.last?.spans.last?.style.bold == true)
        #expect(parse("   <p> </p> ") == RichText(blocks: []))
    }

    @Test func headingsAsQtSizesThem() {
        // As Qt 6.4.2's QTextDocument sizes them against a 10 pt default font: 20, 15, 12, 10 and 8 pt, bold, and h6 as text
        let text = parse("body<h1>a</h1><h2>b</h2><h3>c</h3><h4>d</h4><h5>e</h5><h6>f</h6>")
        func heading(_ size: Float) -> RichText.Style {
            styled {
                $0.bold = true
                $0.sizePx = size
            }
        }
        #expect(text.blocks.map { $0.spans.map(\.style) } == [[base], [heading(24)], [heading(18)], [heading(12 * 1.2)], [heading(12)], [heading(12 * 0.8)], [base]])
        #expect(text.plain == "body\na\nb\nc\nd\ne\nf")
        // Against the label's own size, over a size around it or in the heading's style, h4 too (Qt 6.4.2, 12 px font)
        let sized = parse("<div style=\"font-size: 20px\"><h1>x</h1><h4>y</h4></div><h2 style=\"font-size: 30px\">z</h2>")
        #expect(sized.blocks.map { $0.spans.map(\.style.sizePx) } == [[24], [12], [18]])
        #expect(sized.blocks.allSatisfy { $0.spans.allSatisfy(\.style.bold) })
        // And over a size a style sets in it, but a `font size`'s, which Qt also takes against the label's own size
        let inside = parse(
            "<h1>a<span style=\"font-size: 30px\">b</span><font size=+2>c<span style=\"font-size: 30px\">d</span></font></h1>" +
                "<h1><b>g<span style=\"font-size: 30px\">h</span></b></h1>" +
                "<p style=\"font-size: 20px\"><font size=+1>e<span style=\"font-size: 30px\">f</span></font></p>"
        )
        let spans = inside.blocks.flatMap(\.spans)
        #expect(spans.map(\.text) == ["ab", "cd", "gh", "ef"])
        #expect(spans.map(\.style.sizePx) == [24, 18, 24, 12 * 1.2] as [Float])
    }

    @Test func subscriptsAndSuperscriptsAreSmallerAndShifted() {
        let spans = parse("E = mc<sup>2</sup> H<sub>2</sub>O <sup><sub>q</sub></sup>").blocks.flatMap(\.spans)
        #expect(spans.map(\.text) == ["E = mc", "2", " H", "2", "O ", "q"])
        #expect(spans.map(\.style.raise) == [0, 0.5, 0, -1 / 6, 0, -1 / 6] as [Float])
        // At 2/3 of the size around them, once, as Qt draws them
        #expect(spans.map(\.style.drawnSizePx) == [12, 8, 12, 8, 12, 8])
        #expect(spans[1].style.sizePx == 12)
    }

    @Test func imagesAreSpansOfTheirOwn() {
        let text = parse(
            "a<img src=\"/data/key.png\" width=20 height=\"10\">b<img src='qrc:/icons/x.png'><img src='qrc:/icons/x.png'>" +
                "<img src=\"file:///sdcard/i.png\" width=\" 30\"><img src=\"file:/sdcard/i.png\" width=-1><img alt=\"none\"><a href=\"send:look\"><img src=\"eye.png\" height=8></a>"
        )
        let images = text.images
        #expect(
            images == [
                RichText.Image("/data/key.png", 20, 10),
                RichText.Image(":/icons/x.png", nil, nil),
                RichText.Image(":/icons/x.png", nil, nil),
                RichText.Image("/sdcard/i.png", 30, nil),
                RichText.Image("/sdcard/i.png", nil, nil),
                RichText.Image("eye.png", nil, 8),
            ]
        )
        #expect(Set(text.blocks.flatMap(\.spans).filter { $0.style.image != nil }.map(\.text)) == ["\u{FFFC}"])
        // Read as nothing, as Mudlet reads a label, but a link of one is still a link
        #expect(text.plain == "ab")
        #expect(parse("<p><img src=\"a.png\"></p>x<p><img src=\"b.png\"></p>y").plain == "x\ny")
        #expect(parse("<img alt=\"no src\">x").images == [])
        #expect(text.links == [RichText.Link("", "send:look")])
        #expect(text.blocks.last?.spans.last?.style.href == "send:look")
        // Sized as Qt sizes them, of an image 8 by 4 pixels
        #expect(pair(images[0].size(8, 4)) == [20, 10])
        #expect(pair(images[0].size(nil, nil)) == [20, 10])
        #expect(pair(images[1].size(8, 4)) == [8, 4])
        #expect(pair(images[1].size(nil, nil)) == nil)
        #expect(pair(images[3].size(8, 4)) == [30, 15])
        #expect(pair(images[3].size(nil, nil)) == nil)
        #expect(pair(images[5].size(8, 4)) == [16, 8])
        #expect(parse("<img src=\"a.png\"> b").plain == " b")
        // Qt reads a number alone; along a side it reads none or a negative one off it draws the file's own size, as
        // QPainter::drawPixmap() draws a negative width, and a 0 alone hides it: as a QLabel of Qt 6.4.2 draws a 40 by
        // 20 file
        let odd = parse(
            "<img src=a.png width=\"8px\"><img src=a.png width=-5 height=10><img src=a.png width=10 height=\"50%\">" +
                "<img src=a.png width=0><img src=a.png width=0 height=10><img src=a.png width=1e1 height=+2><img src=a.png width=80f>"
        ).images
        #expect(odd.map(\.widthPx) == [-2, -5, 10, 0, 0, 10, -2])
        #expect(odd.map(\.heightPx) == [nil, 10, -2, nil, 10, 2, nil])
        #expect(odd.map { pair($0.size(40, 20)) } == [[40, 20], [40, 10], [10, 20], [0, 0], [0, 10], [10, 2], [40, 20]])
        // Before the file comes, room only for both sides given and drawn
        #expect(odd.map { pair($0.size(nil, nil)) } == [nil, nil, nil, nil, [0, 10], [10, 2], nil])
        // Qt rounds a side, a side it works out from the other that rounds to 0 hides the image but keeps its room along
        // the side given, and -1 is Qt's own for a side not given: as a QLabel of Qt 6.4.2 draws a 200 by 20 file
        let wide = parse(
            "<img src=a.png width=abc><img src=a.png width=4><img src=a.png width=5><img src=a.png width=-5><img src=a.png width=-4>" +
                "<img src=a.png width=-1 height=10><img src=a.png width=-1.0><img src=a.png width=1 height=-1><img src=a.png width=10.6 height=5>" +
                "<img src=a.png width=-0.4><img src=a.png width=25 height=abc>"
        ).images
        #expect(wide.map { pair($0.size(200, 20)) } == [[0, 0], [4, 0], [5, 1], [200, 20], [0, 0], [100, 10], [200, 20], [1, 0], [11, 5], [0, 0], [25, 20]])
        #expect(pair(wide[7].size(40, 20)) == [1, 1])
        #expect(pair(parse("<img src=a.png width=50>").images.first?.size(200, 1)) == [50, 0])
        #expect(pair(parse("<img src=a.png width=10.6>").images.first?.size(40, 20)) == [11, 6])
        // A side at most a sheet's longest length, whatever the script or the file gives, so the app can lay it out
        #expect(pair(parse("<img src=a.png width=1e9 height=1e99>").images.first?.size(nil, nil)) == [4096, 4096])
        #expect(pair(parse("<img src=a.png width=4000>").images.first?.size(1, 4096)) == [4000, 4096])
        #expect(pair(parse("<img src=a.png>").images.first?.size(100_000, 5000)) == [4096, 4096])
        // Its `alt`, else its `title`, for a screen reader
        #expect(parse("<img src=a.png alt=Look title=x><img src=b.png title=eye><img src=c.png>").images.map(\.alt) == ["Look", "eye", ""])
    }

    @Test func aDataUrlsImageIsReadFromItsBase64() {
        // As Qt's qDecodeDataUrl() reads one: its percent-escapes first, its base64 past what is not base64, and `data:`
        // and `;base64` in any case
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let images = parse(
            "<img src='data:image/png;base64,iVBORw0K\n Ggo='><img src=\"DATA:;BASE64 ,iVBORw0KGgo=\">" +
                "<img src='data:image/png%3Bbase64,iVBORw0KGgo%3d'><img src='data:;base64,%2B%2F8%3D'>" +
                "<img src='data:image/png,iVBORw0KGgo='><img src='data:image/png;base64'><img src=a.png><img src='data:;base64,a'>"
        ).images
        #expect(images[0].data() == png)
        #expect(images[1].data() == png)
        #expect(images[2].data() == png)
        #expect(images[3].data() == [0xFB, 0xFF])
        // Nor bad base64, which does not throw
        #expect(images.dropFirst(4).map { $0.data() } == [nil, nil, nil, nil])
    }

    @Test func aTablesRowsAreLinesWithTheirCellsApart() {
        func bold(_ text: RichText) -> [String] { text.blocks.flatMap(\.spans).map { "\($0.text)\($0.style.bold ? "+" : "")" } }
        let text = parse("<table><tr><th>Name</th><td> HP </td></tr><tr><td></td><td>b<td>c</tr></table>after")
        #expect(text.plain == "Name    HP\n    b    c\nafter")
        #expect(text.blocks.first?.spans.map(\.style.bold) == [true, false])
        // A cell or row left open ends at the next cell, row or the table's end, so a `th`'s bold goes no further, as
        // in Qt
        let unclosed = parse("<table><tr><th>a<td>b<tr><td><b>c<td>d</table>e")
        #expect(unclosed.plain == "a    b\nc    d\ne")
        #expect(bold(unclosed) == ["a+", "    b", "c+", "    d", "e"])
        // A row ends a cell left open in the row before, so its formatting stays in that row
        #expect(bold(parse("<table><tr><th>a<tr><td>b</table>")) == ["a+", "b"])
        // A paragraph in a cell, as Qt's toHtml() writes every cell's, keeps its row a line, a space from its cell's text
        let paragraphs = parse("<table><tr><td><p>a</p></td><td><p>b</p><div align=center> c</div></td></tr><tr><td>d</table>")
        #expect(paragraphs.plain == "a    b c\nd")
        // A table in a cell keeps the cell's `th` bold in it and after it, as Qt's QTextHtmlParser
        #expect(bold(parse("<table><tr><th>a<table><tr><td>b</td></tr></table>c</th></tr></table>")) == ["a+", "b+", "c+"])
        // The spaces between cells are dropped, and a table without rows starts its own
        #expect(parse("<table>\n <tr>\n  <td>a</td>\n  <td>b</td>\n </tr>\n</table><table><td>c</td></table>").plain == "a    b\nc")
    }

    @Test func preformattedTextKeepsItsSpacesInMonospace() {
        let text = parse("<pre>\n  a   b\r\n\tc &amp; <b>d</b>  \n</pre>after  it")
        #expect(text.plain == "  a   b\n\tc & d  \nafter it")
        let mono = styled { $0.family = "monospace" }
        var monoBold = mono
        monoBold.bold = true
        #expect(text.blocks.first?.spans == [RichText.Span("  a   b\n\tc & ", mono), RichText.Span("d", monoBold), RichText.Span("  ", mono)])
        #expect(text.blocks.last?.spans == [RichText.Span("after it", base)])
    }

    @Test func manyElementsClosedTakeAsLongAsTheyAreMany() {
        // Each end copying the elements still open would take their square
        func html(_ n: Int) -> String {
            String(repeating: "<b>", count: n) + "x" + String(repeating: "</b>", count: n) + "y"
        }
        let growth = growth(1024) { html($0) }
        #expect(growth < 24, "\(growth) times")
        let bold = styled { $0.bold = true }
        #expect(parse(html(1024)).blocks.first?.spans == [RichText.Span("x", bold), RichText.Span("y", base)])
    }

    @Test func manyEndsOfElementsNotOpenTakeAsLongAsTheyAreMany() {
        // Each looking for its element among all those open would take their square
        func html(_ n: Int) -> String { String(repeating: "<b>", count: n) + String(repeating: "</i>", count: n) + "x" }
        let growth = growth(1024) { html($0) }
        #expect(growth < 24, "\(growth) times")
        #expect(parse(html(1024)).blocks.first?.spans == [RichText.Span("x", styled { $0.bold = true })])
    }

    @Test func aLongLabelTakesAsLongAsItIsLong() {
        // What Geyser.Label:echo() writes, echoed many times over
        let echo =
            #"<div align="center" style="color: #ffd700; font-size: 9pt; ">"#
            + #"<font face ="Ubuntu Mono"><i>HP <b>full</b></i></font></div>"#
        let growth = growth(128) { String(repeating: echo + "a&amp;b<br>", count: $0) }
        #expect(growth < 24, "\(growth) times")
        #expect(parse(String(repeating: echo, count: 128)).blocks.count == 128)
    }
}
