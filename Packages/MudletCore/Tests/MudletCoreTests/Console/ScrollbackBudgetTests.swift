import Testing
@testable import MudletCore

/// The most lines a console keeps, from the device's memory
struct ScrollbackBudgetTests {
    private let gib: Int64 = 1 << 30

    @Test func aSixteenthOfTheDeviceHoldsFourGamesInWholeThousands() {
        // What Android reports for phones sold as 4, 8 and 12 GB: the kernel keeps some
        #expect(ScrollbackBudget.maxLines(totalMemBytes: 3_700_000_000, lowRamDevice: false) == 36_000)
        #expect(ScrollbackBudget.maxLines(totalMemBytes: 7_500_000_000, lowRamDevice: false) == 73_000)
        #expect(ScrollbackBudget.maxLines(totalMemBytes: 11_200_000_000, lowRamDevice: false) == 109_000)
        // Four games at their most hold a sixteenth of the device
        let lines = ScrollbackBudget.maxLines(totalMemBytes: 8 * gib, lowRamDevice: false)
        #expect(Int64(lines) * ScrollbackBudget.bytesPerLine * Int64(ScrollbackBudget.games) <= 8 * gib / 16)
    }

    @Test func aLowRamDeviceGivesHalf() {
        #expect(ScrollbackBudget.maxLines(totalMemBytes: 2 * gib, lowRamDevice: true) == 10_000)
        #expect(ScrollbackBudget.maxLines(totalMemBytes: 2 * gib, lowRamDevice: false) == 20_000)
    }

    @Test func neverBelowWhatTheScreenKeeps() {
        #expect(ScrollbackBudget.maxLines(totalMemBytes: 512 << 20, lowRamDevice: true) == ScrollbackBudget.least)
        #expect(ScrollbackBudget.maxLines(totalMemBytes: 0, lowRamDevice: false) == ScrollbackBudget.least)
        #expect(ScrollbackBudget.maxLines(totalMemBytes: -1, lowRamDevice: false) == ScrollbackBudget.least)
    }

    @Test func aHugeDeviceStaysAWholeNumber() {
        #expect(ScrollbackBudget.maxLines(totalMemBytes: .max, lowRamDevice: false) == 2_147_483_000)
    }
}
