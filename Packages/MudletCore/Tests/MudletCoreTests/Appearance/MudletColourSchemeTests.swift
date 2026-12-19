import MudletCore
import Testing

// WCAG 2.2 AA in both schemes: 4.5:1 for text (1.4.3) and 3:1 for controls' edges (1.4.11), for each colour the app
// draws on another
@Suite struct MudletColourSchemeTests {
    static let schemes: [(String, MudletColourScheme)] = [("light", .light), ("dark", .dark)]

    static var surfaces: [KeyPath<MudletColourScheme, Int>] {
        [
            \.background, \.surface, \.surfaceBright, \.surfaceDim, \.surfaceContainerLowest, \.surfaceContainerLow,
            \.surfaceContainer, \.surfaceContainerHigh, \.surfaceContainerHighest, \.surfaceVariant,
        ]
    }

    @Test(arguments: schemes)
    func textOnEverySurfaceReads(name: String, scheme: MudletColourScheme) {
        for text in [\MudletColourScheme.onSurface, \.onSurfaceVariant, \.primary, \.secondary, \.tertiary, \.error] {
            for surface in Self.surfaces {
                let ratio = MapBehindText.contrast(scheme[keyPath: text], scheme[keyPath: surface])
                #expect(ratio >= 4.5, "\(name): \(text) on \(surface) is \(ratio):1")
            }
        }
    }

    @Test(arguments: schemes)
    func eachOnColourReadsOnItsRole(name: String, scheme: MudletColourScheme) {
        let pairs: [(KeyPath<MudletColourScheme, Int>, KeyPath<MudletColourScheme, Int>)] = [
            (\.onPrimary, \.primary), (\.onPrimaryContainer, \.primaryContainer),
            (\.onSecondary, \.secondary), (\.onSecondaryContainer, \.secondaryContainer),
            (\.onTertiary, \.tertiary), (\.onTertiaryContainer, \.tertiaryContainer),
            (\.onError, \.error), (\.onErrorContainer, \.errorContainer),
            (\.onBackground, \.background), (\.inverseOnSurface, \.inverseSurface),
            (\.inversePrimary, \.inverseSurface),
        ]
        for (text, under) in pairs {
            let ratio = MapBehindText.contrast(scheme[keyPath: text], scheme[keyPath: under])
            #expect(ratio >= 4.5, "\(name): \(text) on \(under) is \(ratio):1")
        }
    }

    // Not on surfaceVariant, which is itself a fill Material marks a control with, not one it outlines controls on
    @Test(arguments: schemes)
    func outlinesShowOnEverySurface(name: String, scheme: MudletColourScheme) {
        for surface in Self.surfaces where surface != \.surfaceVariant {
            let ratio = MapBehindText.contrast(scheme.outline, scheme[keyPath: surface])
            #expect(ratio >= 3, "\(name): outline on \(surface) is \(ratio):1")
        }
    }

    // The app's tint is the primary colour, which iOS also draws on its own backgrounds: systemBackground,
    // systemGroupedBackground and the secondary ones lists and sheets use, as UIKit's light and dark values have them
    @Test func theTintReadsOnTheSystemsBackgrounds() {
        for background in [0xFFFFFF, 0xF2F2F7] {
            #expect(MapBehindText.contrast(MudletColourScheme.light.primary, background) >= 4.5)
        }
        for background in [0x000000, 0x1C1C1E, 0x2C2C2E] {
            #expect(MapBehindText.contrast(MudletColourScheme.dark.primary, background) >= 4.5)
        }
    }

    @Test func theIncreasedContrastTintReachesAAAOnTheSystemsBackgrounds() {
        for background in [0xFFFFFF, 0xF2F2F7] {
            #expect(MapBehindText.contrast(MudletColourScheme.light.increasedContrastPrimary, background) >= 7)
        }
        for background in [0x000000, 0x1C1C1E, 0x2C2C2E] {
            #expect(MapBehindText.contrast(MudletColourScheme.dark.increasedContrastPrimary, background) >= 7)
        }
    }

    // Android's, so the app is the same colour on both
    @Test func theSeedsTonesAreAndroids() {
        #expect(MudletColourScheme.light.primary == 0x7C580D)
        #expect(MudletColourScheme.dark.primary == 0xEFBF6D)
        #expect(MudletColourScheme.light.background == 0xFFF8F3)
        #expect(MudletColourScheme.dark.background == 0x17130B)
    }
}
