/// The colours of the app's own screens, light and dark, each 0xRRGGBB by its Material 3 role, as Android's
/// `ui/theme/Color.kt` has them. The game's colours (the console, and the windows, labels and bars scripts draw) are not
/// among them.
///
/// Material 3's tonal spot schemes seeded with #D39F41, the sandstone of the arch in Mudlet's icon, as Material's
/// colour utilities make them (spec 2021). Change the seed by generating them anew, on Android first: hand-edited roles
/// lose the contrast the tones guarantee, which `MudletColourSchemeTests` checks.
public struct MudletColourScheme: Sendable, Hashable {
    public let primary: Int
    public let onPrimary: Int
    public let primaryContainer: Int
    public let onPrimaryContainer: Int
    public let inversePrimary: Int
    public let secondary: Int
    public let onSecondary: Int
    public let secondaryContainer: Int
    public let onSecondaryContainer: Int
    public let tertiary: Int
    public let onTertiary: Int
    public let tertiaryContainer: Int
    public let onTertiaryContainer: Int
    public let background: Int
    public let onBackground: Int
    public let surface: Int
    public let onSurface: Int
    public let surfaceVariant: Int
    public let onSurfaceVariant: Int
    public let inverseSurface: Int
    public let inverseOnSurface: Int
    public let error: Int
    public let onError: Int
    public let errorContainer: Int
    public let onErrorContainer: Int
    public let outline: Int
    public let outlineVariant: Int
    public let surfaceBright: Int
    public let surfaceContainer: Int
    public let surfaceContainerHigh: Int
    public let surfaceContainerHighest: Int
    public let surfaceContainerLow: Int
    public let surfaceContainerLowest: Int
    public let surfaceDim: Int

    /// Light, as the system is set by default.
    public static let light = MudletColourScheme(
        primary: 0x7C580D,
        onPrimary: 0xFFFFFF,
        primaryContainer: 0xFFDEAB,
        onPrimaryContainer: 0x5F4100,
        inversePrimary: 0xEFBF6D,
        secondary: 0x6E5C3F,
        onSecondary: 0xFFFFFF,
        secondaryContainer: 0xF8DFBB,
        onSecondaryContainer: 0x55442A,
        tertiary: 0x4E6543,
        onTertiary: 0xFFFFFF,
        tertiaryContainer: 0xD0EABF,
        onTertiaryContainer: 0x374D2D,
        background: 0xFFF8F3,
        onBackground: 0x201B13,
        surface: 0xFFF8F3,
        onSurface: 0x201B13,
        surfaceVariant: 0xEFE0CF,
        onSurfaceVariant: 0x4E4539,
        inverseSurface: 0x362F27,
        inverseOnSurface: 0xFBEFE2,
        error: 0xBA1A1A,
        onError: 0xFFFFFF,
        errorContainer: 0xFFDAD6,
        onErrorContainer: 0x93000A,
        outline: 0x807567,
        outlineVariant: 0xD2C5B4,
        surfaceBright: 0xFFF8F3,
        surfaceContainer: 0xF8ECDF,
        surfaceContainerHigh: 0xF2E6D9,
        surfaceContainerHighest: 0xECE1D4,
        surfaceContainerLow: 0xFEF2E5,
        surfaceContainerLowest: 0xFFFFFF,
        surfaceDim: 0xE3D8CC
    )

    /// Dark, as the system is set in Dark Mode.
    public static let dark = MudletColourScheme(
        primary: 0xEFBF6D,
        onPrimary: 0x422C00,
        primaryContainer: 0x5F4100,
        onPrimaryContainer: 0xFFDEAB,
        inversePrimary: 0x7C580D,
        secondary: 0xDBC3A1,
        onSecondary: 0x3C2E16,
        secondaryContainer: 0x55442A,
        onSecondaryContainer: 0xF8DFBB,
        tertiary: 0xB4CEA5,
        onTertiary: 0x213618,
        tertiaryContainer: 0x374D2D,
        onTertiaryContainer: 0xD0EABF,
        background: 0x17130B,
        onBackground: 0xECE1D4,
        surface: 0x17130B,
        onSurface: 0xECE1D4,
        surfaceVariant: 0x4E4539,
        onSurfaceVariant: 0xD2C5B4,
        inverseSurface: 0xECE1D4,
        inverseOnSurface: 0x362F27,
        error: 0xFFB4AB,
        onError: 0x690005,
        errorContainer: 0x93000A,
        onErrorContainer: 0xFFDAD6,
        outline: 0x9B8F80,
        outlineVariant: 0x4E4539,
        surfaceBright: 0x3F382F,
        surfaceContainer: 0x241F17,
        surfaceContainerHigh: 0x2F2921,
        surfaceContainerHighest: 0x3A342B,
        surfaceContainerLow: 0x201B13,
        surfaceContainerLowest: 0x120D07,
        surfaceDim: 0x17130B
    )

    /// The tint with iOS's Increase Contrast on: a tone of primary's hue darker in light and lighter in dark, which
    /// keeps WCAG AAA's 7:1 where primary keeps AA's 4.5:1.
    public var increasedContrastPrimary: Int { onPrimaryContainer }
}
