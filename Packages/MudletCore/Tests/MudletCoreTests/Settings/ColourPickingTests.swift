import MudletCore
import Testing

// The colour dialog's sums: hue, saturation and brightness to and from 0xRRGGBB, and its colours to tap
struct ColourPickingTests {
    private func hex(_ rgb: Int) -> String {
        let digits = String(rgb, radix: 16)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }

    private func near(_ a: Float, _ b: Float, _ tolerance: Float) -> Bool { abs(a - b) <= tolerance }

    @Test func theSixHuesAndTheGreysAreExact() {
        let primaries: [(Float, Int)] = [
            (0, 0xFF0000), (60, 0xFFFF00), (120, 0x00FF00), (180, 0x00FFFF), (240, 0x0000FF), (300, 0xFF00FF),
            (360, 0xFF0000),
        ]
        for (hue, rgb) in primaries {
            #expect(hex(Hsb(hue: hue, saturation: 1, brightness: 1).toRgb()) == hex(rgb), "hue \(hue)")
        }
        #expect(hex(Hsb(hue: 200, saturation: 0.7, brightness: 0).toRgb()) == hex(0x000000))
        #expect(hex(Hsb(hue: 200, saturation: 0, brightness: 1).toRgb()) == hex(0xFFFFFF))
        #expect(hex(Hsb(hue: 0, saturation: 1, brightness: 128 / 255).toRgb()) == hex(0x800000), "Mudlet's red")
    }

    @Test func everyColourComesBackFromItsHueSaturationAndBrightness() {
        var wrong: [String] = []
        for r in stride(from: 0, through: 255, by: 15) {
            for g in stride(from: 0, through: 255, by: 17) {
                for b in stride(from: 0, through: 255, by: 5) {
                    let rgb = r << 16 | g << 8 | b
                    if Hsb.of(rgb).toRgb() != rgb {
                        wrong.append(hex(rgb))
                    }
                }
            }
        }
        #expect(wrong == [])
    }

    @Test func aColoursHueSaturationAndBrightnessAreTheUsualOnes() {
        let green = Hsb.of(0x12AB34)
        #expect(near(green.hue, 133.3, 0.1))
        #expect(near(green.saturation, 0.895, 0.001))
        #expect(near(green.brightness, 0.671, 0.001))
        #expect(near(Hsb.of(0xFF0080).hue, 330, 0.5))
    }

    @Test func aGreyKeepsTheHueItHadAndBlackItsSaturationToo() {
        let before = Hsb(hue: 200, saturation: 0.6, brightness: 0.8)
        #expect(Hsb.of(0x808080, previous: before) == Hsb(hue: 200, saturation: 0, brightness: 128 / 255))
        #expect(Hsb.of(0x000000, previous: before) == Hsb(hue: 200, saturation: 0.6, brightness: 0))
        #expect(
            Hsb.of(0xFFFFFF) == Hsb(hue: 0, saturation: 0, brightness: 1), "with nothing before, a grey's hue is red's")
    }

    @Test func voiceOversStepsGoFivePercentToTheNextMultipleAndStopAtTheEnds() {
        let colour = Hsb(hue: 10, saturation: 0.53, brightness: 128 / 255)
        #expect(near(colour.stepSaturation(by: 1).saturation, 0.55, 0.0001))
        #expect(near(colour.stepSaturation(by: -1).saturation, 0.5, 0.0001))
        #expect(near(colour.stepBrightness(by: 1).brightness, 0.55, 0.0001))
        #expect(near(colour.stepBrightness(by: -1).brightness, 0.45, 0.0001))
        #expect(Hsb(hue: 10, saturation: 0.99, brightness: 0).stepSaturation(by: 1).saturation == 1)
        #expect(Hsb(hue: 10, saturation: 0.5, brightness: 0.01).stepBrightness(by: -1).brightness == 0)
        #expect(colour.stepBrightness(by: 1).hue == 10, "the hue stays")
    }

    @Test func aValueThatIsNoNumberGivesAColourRatherThanACrash() {
        // A drag across a bar laid out with no width divides by zero
        for hue in [Float.infinity, -.infinity, .nan] {
            #expect((0...0xFFFFFF).contains(Hsb(hue: hue, saturation: 1, brightness: 1).toRgb()), "\(hue)")
        }
        #expect((0...0xFFFFFF).contains(Hsb(hue: 10, saturation: .nan, brightness: .nan).toRgb()))
        #expect((0...0xFFFFFF).contains(Hsb(hue: 10, saturation: 1, brightness: .infinity).toRgb()))
        #expect(Hsb(hue: 10, saturation: .nan, brightness: 0.5).stepSaturation(by: 1).saturation.isFinite)
        #expect(Hsb(hue: 10, saturation: 0.5, brightness: .infinity).stepBrightness(by: -1).brightness == 1)
    }

    @Test func mudletsColourIsOfferedFirstUnlessItIsOneOfThePalettes() {
        let palette = [0x000000, 0x800000, 0xFFFFFF]
        #expect(ColourPicking.quickPicks(palette: palette, mudlets: 0x800000) == palette)
        #expect(ColourPicking.quickPicks(palette: palette, mudlets: 0x717100) == [0x717100] + palette)
    }

    @Test func theSelectedMarkIsBlackOnLightColoursAndWhiteOnDarkOnes() {
        for light in [0xFFFFFF, 0xFFFF00, 0x00FF00, 0x00FFFF, 0xC0C0C0, 0xD3D3D3] {
            #expect(ColourPicking.darkMarkReads(light), "\(hex(light))")
        }
        for dark in [0x000000, 0x800000, 0x000080, 0x0000FF, 0x404040, 0x800080] {
            #expect(!ColourPicking.darkMarkReads(dark), "\(hex(dark))")
        }
    }
}
