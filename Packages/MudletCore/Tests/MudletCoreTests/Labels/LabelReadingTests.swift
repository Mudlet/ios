import Testing

@testable import MudletCore

// What VoiceOver reads of a label, its live region, its image and its font: Android's ScriptLabel.kt
@Suite struct LabelReadingTests {
    private func read(_ label: LabelInfo, html: String? = nil, toolTip: String = "") -> LabelReading {
        let html = html ?? label.text
        let rich = html.isEmpty ? nil : RichText.parse(html, baseSizePx: 12)
        return LabelReading.of(window: "win", label: label, rich: rich, toolTip: toolTip)
    }

    @Test func aLabelWithTextIsReadByItAndOneWithOnlyAColourOrAnImageNotAtAll() {
        #expect(read(LabelInfo(text: "HP <b>full</b>")) == LabelReading(name: "HP full"))
        #expect(read(LabelInfo()) == .decoration)
        #expect(read(LabelInfo(image: "bg.png")) == .decoration)
        #expect(LabelReading.of(window: "win", label: nil, rich: nil, toolTip: "") == .decoration)
    }

    @Test func aButtonIsReadByItsNameElseItsTextElseItsToolTipElseItsWindowsName() {
        #expect(read(LabelInfo(text: "Go", accessibleName: "North", accessibleButton: true)).name == "North")
        #expect(read(LabelInfo(text: "Go", accessibleButton: true)) == LabelReading(name: "Go", button: true))
        #expect(read(LabelInfo(accessibleButton: true), toolTip: "Walk").name == "Walk")
        #expect(read(LabelInfo(image: "n.png", accessibleButton: true)) == LabelReading(name: "win", button: true))
    }

    @Test func aNamedLabelSaysItsTextAfterItsNameOnlyWhileLiveAndWhereTheNameDoesNotSayIt() {
        #expect(read(LabelInfo(text: "42", accessibleName: "Gold")) == LabelReading(name: "Gold"))
        #expect(
            read(LabelInfo(text: "42", accessibleName: "Gold", liveRegion: "polite"))
                == LabelReading(name: "Gold", text: "42"))
        #expect(read(LabelInfo(text: " gold ", accessibleName: "Gold", liveRegion: "polite")).text == nil)
        #expect(
            read(LabelInfo(text: "42", accessibleName: "Gold", accessibleButton: true, liveRegion: "assertive"))
                == LabelReading(name: "Gold", text: "42", button: true))
    }

    @Test func aLabelWithAValueIsAProgressBarWithItsTextAfterItsName() {
        let value = LabelInfo.AccessibleValue(value: 3, min: 0, max: 10)
        #expect(
            read(LabelInfo(text: "Level 3", accessibleName: "Level", accessibleValue: value))
                == LabelReading(name: "Level", text: "Level 3", value: value))
        #expect(read(LabelInfo(accessibleValue: value)) == LabelReading(name: "win", value: value))
        #expect(value.percent == 30)
        #expect(LabelInfo.AccessibleValue(value: 5, min: 5, max: 5).percent == 0)
    }

    @Test func aLabelOfOnlyWhiteSpaceIsNoStopUnlessLiveOrALink() {
        #expect(read(LabelInfo(text: " ")) == .decoration)
        #expect(read(LabelInfo(text: "&nbsp;")) == .decoration)
        #expect(read(LabelInfo(text: " ", liveRegion: "polite")) != .decoration, "its next text is heard")
        #expect(
            read(LabelInfo(text: #"<a href="send:look">&nbsp;</a>"#))
                == LabelReading(name: "send:look", links: [RichText.Link("", "send:look")]),
            "a link stays, to be followed")
        #expect(read(LabelInfo(text: #"<a href="send:look">&nbsp;</a>"#), toolTip: "\u{a0}").name == "send:look")
        #expect(read(LabelInfo(text: #"<a href="send:look"><img src="l.png" alt=" "></a>"#)).name == "send:look")
        #expect(read(LabelInfo(text: #"<a href=" ">&nbsp;</a>"#)).name == "win", "where nothing reads, the window")
    }

    @Test func aLabelShowingAPictureOfItsOwnIsReadByItsToolTip() {
        #expect(read(LabelInfo(image: "compass.png"), toolTip: "Compass") == LabelReading(name: "Compass"))
        #expect(read(LabelInfo(movie: "fire.gif"), toolTip: "Fire") == LabelReading(name: "Fire"))
        #expect(read(LabelInfo(image: "bg.png")) == .decoration, "without one, a picture is decoration")
        #expect(read(LabelInfo(image: "bg.png"), toolTip: "\u{a0}") == .decoration, "nor with one of white space")
        #expect(
            read(LabelInfo(text: "N", image: "n.png"), toolTip: "North") == LabelReading(name: "North"),
            "its text is not drawn")
        #expect(
            read(LabelInfo(text: "N", image: "n.svg", svg: true), toolTip: "North") == LabelReading(name: "N"),
            "an SVG is drawn under the text")
        #expect(
            read(LabelInfo(text: "N", image: "n.png", accessibleButton: true))
                == LabelReading(name: "win", button: true),
            "a button's undrawn text is not its name")
        #expect(
            read(LabelInfo(text: #"<a href="north">N</a>"#, image: "n.png"), toolTip: "North")
                == LabelReading(name: "North"),
            "nor are its undrawn links followed")
    }

    @Test func aLabelOfOnlyImagesIsReadByItsToolTipElseItsLinksAltElseItsTarget() {
        let image = #"<img src="a.png" alt="Map">"#
        #expect(read(LabelInfo(), html: image, toolTip: "The map") == LabelReading(name: "The map"))
        #expect(read(LabelInfo(), html: image) == .decoration)
        let link = RichText.Link("", "send:map")
        #expect(
            read(LabelInfo(), html: #"<a href="send:map">\#(image)</a>"#) == LabelReading(name: "Map", links: [link]))
        #expect(
            read(LabelInfo(), html: #"<a href="send:map"><img src="a.png"></a>"#)
                == LabelReading(name: "send:map", links: [link]))
        #expect(read(LabelInfo(), html: #"\#(image)Map"#) == LabelReading(name: "Map"))
    }

    @Test func aClickThroughLabelsLinksAreNoActions() {
        let html = #"<a href="send:look">Look</a>"#
        #expect(read(LabelInfo(text: html)).links == [RichText.Link("Look", "send:look")])
        #expect(read(LabelInfo(text: html, clickThrough: true)).links.isEmpty)
    }

    @Test func aLiveLabelSaysItsNewTextNotItsFirstNorABlankOne() {
        #expect(LiveRegion("polite") == .polite)
        #expect(LiveRegion("assertive") == .assertive)
        #expect(LiveRegion("") == .off)
        #expect(LiveRegion("Polite") == .off, "as Mudlet's names")
        #expect(LiveRegion.polite.announcement(from: "HP 10", to: "HP 9") == "HP 9")
        #expect(LiveRegion.polite.announcement(from: nil, to: "HP 9") == nil)
        #expect(LiveRegion.assertive.announcement(from: "HP 9", to: "HP 9") == nil)
        #expect(LiveRegion.assertive.announcement(from: "HP 9", to: " ") == nil)
        #expect(LiveRegion.off.announcement(from: "HP 10", to: "HP 9") == nil)
        #expect(read(LabelInfo(liveRegion: "polite")) == LabelReading(name: ""))
    }

    @Test func aMoviesStillIsItsFirstFrameWhilePlayingAndTheFrameItStoppedAtOncePaused() {
        #expect(LabelInfo(image: "a.png").raster == LabelImageRequest("a.png"))
        #expect(LabelInfo(image: "a.svg", svg: true).raster == nil)
        #expect(LabelInfo(text: "x").raster == nil)
        let size = Size(width: 20, height: 10)
        #expect(
            LabelInfo(movie: "m.gif", movieFrame: 4, movieSize: size).raster == LabelImageRequest("m.gif", size: size))
        #expect(
            LabelInfo(movie: "m.gif", moviePaused: true, movieFrame: 4).raster == LabelImageRequest("m.gif", frame: 4))
    }

    @Test func aLabelsFontSizeIsItsSheetsElseItsWindowsElseQts() {
        let window = ScriptWindowInfo(
            name: "w", kind: WindowKind.label, parent: "", parentKind: "",
            geometry: Rect(x: 0, y: 0, width: 10, height: 10),
            visible: true, shown: true, fontSize: 9)
        #expect(LabelInfo.fontPx(LabelStyle(fontSizePx: 20), window) == 20)
        #expect(LabelInfo.fontPx(LabelStyle(), window) == 12)
        var plain = window
        plain.fontSize = 0
        #expect(LabelInfo.fontPx(LabelStyle(), plain) == 10 * (96.0 / 72))
    }

    @Test func aFamilyIsTheNearestKindOfTheDevicesFonts() {
        #expect(FontKind.of("Bitstream Vera Sans Mono") == .monospace)
        #expect(FontKind.of("Roboto Serif") == .serif)
        #expect(FontKind.of("Roboto Slab") == .serif)
        #expect(FontKind.of("Ubuntu") == .sansSerif)
        #expect(FontKind.of("Comic Sans MS") == .sansSerif)
        #expect(FontKind.of("Dancing Script") == .cursive)
        #expect(FontKind.of("Papyrus") == nil)
    }

    @Test func whatAScriptGivesAsAnAccessibleValueNeverStopsTheApp() {
        typealias Value = LabelInfo.AccessibleValue
        // setLabelAccessibleValue takes any numbers a script has: Android refuses those outside a finite range
        #expect(Value(value: .infinity, min: 0, max: 100).percent == 0)
        #expect(Value(value: .nan, min: 0, max: 100).percent == 0)
        #expect(Value(value: 0, min: 0, max: .infinity).percent == 0)
        #expect(Value(value: 0, min: -1e300, max: 1e300).percent == 50)
        #expect(Value(value: 0, min: -1e308, max: 1e308).percent == 0)
        #expect(Value(value: 1e30, min: 0, max: 100).percent == 100)
        #expect(Value(value: -5, min: 0, max: 100).percent == 0)
        #expect(Value(value: 33.4, min: 0, max: 100).percent == 33)
    }

    @Test func aPoliteRegionWaitsForVoiceOverAndAnAssertiveOneCutsIn() {
        #expect(!LiveRegion.polite.interrupts, "said after what VoiceOver is saying")
        #expect(LiveRegion.assertive.interrupts)
        #expect(!LiveRegion.off.interrupts)
    }

    @Test func aLabelShowingARasterImageAnnouncesNoTextAsItDrawsNone() {
        let rich = RichText.parse("HP 40", baseSizePx: 12)
        #expect(LabelInfo(text: "HP 40").liveText(rich) == "HP 40")
        #expect(LabelInfo(text: "HP 40", image: "hp.png").liveText(rich) == "", "the image is drawn in its place")
        #expect(LabelInfo(text: "HP 40", movie: "hp.gif").liveText(rich) == "")
        #expect(LabelInfo(text: "HP 40", image: "hp.svg", svg: true).liveText(rich) == "HP 40", "drawn over an SVG")
        #expect(LabelInfo().liveText(nil) == "")
    }

    @Test func aClickThroughLabelIsNoButton() {
        // Desktop's click-through label takes no mouse event, so its click callback never runs
        #expect(read(LabelInfo(text: "Go", clickThrough: true, accessibleButton: true)) == LabelReading(name: "Go"))
        #expect(
            read(LabelInfo(text: "Go", clickThrough: true, accessibleButton: true, accessibleValue: .init(value: 1)))
                .button == false)
    }

    private func gauge(
        text: LabelInfo?, front: LabelInfo = LabelInfo(name: "hp_front"), back: LabelInfo = LabelInfo(name: "hp_back"),
        frontWidth: Int = 100, frontShown: Bool = true, textShown: Bool = true
    ) -> (Gauge, [String: LabelInfo]) {
        func part(_ name: String, width: Int = 100, shown: Bool = true) -> ScriptWindowInfo {
            ScriptWindowInfo(name: name, kind: WindowKind.label, geometry: Rect(x: 0, y: 0, width: width, height: 20), visible: shown, shown: shown)
        }
        let windows = [part("hp_back"), part("hp_front", width: frontWidth, shown: frontShown)] + (text == nil ? [] : [part("hp_text", shown: textShown)])
        let labels = [back, front] + (text.map { [$0] } ?? [])
        return (Gauge.of(windows)["hp_back"]!, Dictionary(uniqueKeysWithValues: labels.map { ($0.name, $0) }))
    }

    @Test func aGaugesLinksAreItsLabelsButAClickThroughOnes() {
        let (linked, labels) = gauge(
            text: LabelInfo(name: "hp_text", text: #"<a href="send:heal">HP</a> 40/100"#),
            back: LabelInfo(name: "hp_back", text: #"<a href="send:score">.</a>"#))
        #expect(linked.links(labels) == [LinkInLabel(label: "hp_text", RichText.Link("HP", "send:heal")), LinkInLabel(label: "hp_back", RichText.Link(".", "send:score"))])
        let (through, throughLabels) = gauge(text: LabelInfo(name: "hp_text", text: #"<a href="send:heal">HP</a>"#, clickThrough: true))
        #expect(through.links(throughLabels).isEmpty)
        #expect(gauge(text: nil).0.links(gauge(text: nil).1).isEmpty)
    }

    @Test func aGaugesClickLandsOnItsTopmostPartThatTakesClicks() {
        let (onText, labels) = gauge(text: LabelInfo(name: "hp_text", accessibleButton: true))
        #expect(onText.clicked(labels)?.name == "hp_text")
        let (covered, coveredLabels) = gauge(
            text: LabelInfo(name: "hp_text"), back: LabelInfo(name: "hp_back", accessibleButton: true))
        #expect(covered.clicked(coveredLabels) == nil, "the text label over it takes the click, and has no callback")
        let (through, throughLabels) = gauge(
            text: LabelInfo(name: "hp_text", clickThrough: true), front: LabelInfo(name: "hp_front", clickThrough: true),
            back: LabelInfo(name: "hp_back", accessibleButton: true))
        #expect(through.clicked(throughLabels)?.name == "hp_back")
        let (bare, bareLabels) = gauge(text: nil, back: LabelInfo(name: "hp_back", accessibleButton: true))
        #expect(bare.clicked(bareLabels)?.name == "hp_back", "whatever its value, which moves its front's edge")
        let (short, shortLabels) = gauge(text: nil, back: LabelInfo(name: "hp_back", accessibleButton: true), frontWidth: 20)
        #expect(short.clicked(shortLabels)?.name == "hp_back", "its front at 20% is not over its middle")
        let (hidden, hiddenLabels) = gauge(
            text: LabelInfo(name: "hp_text"), back: LabelInfo(name: "hp_back", accessibleButton: true), frontShown: false,
            textShown: false)
        #expect(hidden.clicked(hiddenLabels)?.name == "hp_back", "a hidden label takes no click")
    }

    @Test func aHiddenGaugeLabelsLinksAreNoActions() {
        let (hidden, labels) = gauge(text: LabelInfo(name: "hp_text", text: #"<a href="send:heal">HP</a>"#), textShown: false)
        #expect(hidden.links(labels).isEmpty)
    }
}
