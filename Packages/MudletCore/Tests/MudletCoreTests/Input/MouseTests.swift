import Testing

@testable import MudletCore

// A mouse on the text: Android's MouseTest, without its map's wheel
@Suite struct MouseTests {
    private static let rows = 41

    /// The rows each of turns scrolls, one after the other on one wheel
    private func rows(_ turns: [(notches: Double, shift: Bool, control: Bool)]) -> [Int] {
        var wheel = ConsoleWheel()
        return turns.map { wheel.rows(notches: $0.notches, shift: $0.shift, control: $0.control, screenRows: Self.rows) }
    }

    @Test func aNotchScrollsTheConsoleThreeRowsAsDesktopsWheelDoes() {
        #expect(rows([(1, false, false), (-1, false, false), (2, false, false)]) == [3, -3, 6])
    }

    @Test func shiftScrollsARowANotchAndControlHalfTheScreen() {
        #expect(rows([(1, true, false)]) == [1])
        // Half of 41 rows, rounded as Qt rounds
        #expect(rows([(-1, false, true)]) == [-21])
        // Shift slows the scroll even with Control held, as on desktop
        #expect(rows([(1, true, true)]) == [1])
    }

    @Test func aSmoothWheelsSmallTurnsAddUpToTheRowsOfANotch() {
        let turned = rows(Array(repeating: (0.1, false, false), count: 10) + Array(repeating: (-0.1, false, false), count: 10))
        let tenths = turned[..<10].reduce(0, +)
        let upAgain = turned[10...].reduce(0, +)
        #expect(tenths == 3, "ten tenths of a notch, as desktop keeps what a turn leaves")
        #expect(upAgain == -3)
    }

    @Test func aRightClickOnALinkRevealsASpoilerFirstThenOpensAMenuAndOffALinkTheLines() {
        #expect(RightClick(onLink: false, link: nil) == .lineMenu)
        #expect(RightClick(onLink: true, link: ConsoleLink(menu: true)) == .linkMenu)
        // Revealed before anything else, even a disabled one, as desktop's console does
        #expect(RightClick(onLink: true, link: ConsoleLink(menu: true, spoiler: true, disabled: true)) == .reveal)
        #expect(RightClick(onLink: true, link: ConsoleLink(menu: true, spoiler: true, revealed: true)) == .linkMenu)
    }

    @Test func aRightClickOnALinkWithoutAMenuOrDisabledOrNotYetAnsweredDoesNothing() {
        // Desktop's console shows neither the link's menu nor its own there
        #expect(RightClick(onLink: true, link: ConsoleLink(menu: false)) == .nothing)
        #expect(RightClick(onLink: true, link: ConsoleLink(menu: true, disabled: true)) == .nothing)
        #expect(RightClick(onLink: true, link: nil) == .nothing)
    }
}
