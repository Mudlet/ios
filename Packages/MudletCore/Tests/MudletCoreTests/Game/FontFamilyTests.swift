import Testing
@testable import MudletCore

/// The device's font a family a script names is drawn in (fontFamily): consoles, labels, text boxes and buttons.
struct FontFamilyTests {
    @Test func mudletsConsoleFontsAndOtherMonospaceNamesAreMonospaceThoughTheySaySans() {
        for name in ["Bitstream Vera Sans Mono", "Ubuntu Mono", "Roboto Mono", "Droid Sans Mono", "Cutive Mono", "Courier New"] {
            #expect(fontFamily(name) == .monospace, "\(name)")
        }
    }

    @Test func aSerifNameIsSerifRobotosAndASlabSerifToo() {
        for name in ["Noto Serif", "Roboto Serif", "Roboto Slab", "Times New Roman"] { #expect(fontFamily(name) == .serif, "\(name)") }
    }

    @Test func robotoTheDevicesOwnUbuntuMudletsOwnAndASansNameAreSansSerif() {
        for name in ["Roboto", "Ubuntu", "Noto Sans", "Bitstream Vera Sans"] { #expect(fontFamily(name) == .sansSerif, "\(name)") }
    }

    @Test func scriptFontsAreCursive() {
        // Android's two, and one that only the word script points to
        for name in ["Dancing Script", "Coming Soon", "Segoe Script"] { #expect(fontFamily(name) == .cursive, "\(name)") }
    }

    @Test func aNameWithNoneOfTheWordsIsNoneOfThem() {
        for name in ["Carrois Gothic SC", "Frobnicate Pro", ""] { #expect(fontFamily(name) == nil, "\(name)") }
    }
}
