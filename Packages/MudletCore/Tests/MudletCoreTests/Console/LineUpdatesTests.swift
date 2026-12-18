import Testing
@testable import MudletCore

/// Lines a script changes after they were shown
struct LineUpdatesTests {
    private struct Shown: Hashable {
        var lineId: Int64
        var text: String
        var deleted = false
    }

    private func apply(_ lines: inout [Shown], from: Int, _ updates: LineUpdated...) {
        LineUpdates.applyLineUpdates(&lines, from: from, updates: updates, lineIdOf: \.lineId) { line, update in
            update.deleted ? Shown(lineId: line.lineId, text: "", deleted: true) : Shown(lineId: line.lineId, text: update.text)
        }
    }

    private func edit(_ lineId: Int64, _ text: String) -> LineUpdated { LineUpdated(lineId: lineId, text: text) }

    private func delete(_ lineId: Int64) -> LineUpdated { LineUpdated(lineId: lineId, deleted: true) }

    @Test func anEditReplacesTheLineOfItsIdWhereItStands() {
        var lines = [Shown(lineId: 1, text: "alpha"), Shown(lineId: 2, text: "beta"), Shown(lineId: 3, text: "gamma")]
        apply(&lines, from: 0, edit(2, "BETA"))
        #expect(lines == [Shown(lineId: 1, text: "alpha"), Shown(lineId: 2, text: "BETA"), Shown(lineId: 3, text: "gamma")])
    }

    @Test func aDeletedLineKeepsItsPlaceSoTheLinesAfterItKeepTheirNumbers() {
        var lines = [Shown(lineId: 1, text: "alpha"), Shown(lineId: 2, text: "beta"), Shown(lineId: 3, text: "gamma")]
        apply(&lines, from: 0, delete(2))
        #expect(lines == [Shown(lineId: 1, text: "alpha"), Shown(lineId: 2, text: "", deleted: true), Shown(lineId: 3, text: "gamma")])
    }

    @Test func anEarlierEngineInstancesLinesAreNotTouchedThoughTheirIdsRepeat() {
        // Ids 1 to 3 of the old instance, a line of the app's own, then the new instance's own 1 and 2, and a 3 it
        // never showed
        var lines = [
            Shown(lineId: 1, text: "old one"), Shown(lineId: 2, text: "old two"), Shown(lineId: 3, text: "old three"),
            Shown(lineId: 0, text: "new engine"), Shown(lineId: 1, text: "new one"), Shown(lineId: 2, text: "new two"),
        ]
        apply(&lines, from: 4, edit(1, "NEW ONE"), delete(2), edit(3, "never shown"))
        #expect(lines == [
            Shown(lineId: 1, text: "old one"), Shown(lineId: 2, text: "old two"), Shown(lineId: 3, text: "old three"),
            Shown(lineId: 0, text: "new engine"), Shown(lineId: 1, text: "NEW ONE"), Shown(lineId: 2, text: "", deleted: true),
        ])
    }

    @Test func updatesApplyInOrderAndOneForALineNoLongerHeldChangesNothing() {
        var lines = [Shown(lineId: 7, text: "seven"), Shown(lineId: 0, text: "marker"), Shown(lineId: 8, text: "eight")]
        apply(&lines, from: 0, edit(5, "dropped long ago"), edit(8, "first"), edit(8, "second"), edit(0, "no id"))
        #expect(lines == [Shown(lineId: 7, text: "seven"), Shown(lineId: 0, text: "marker"), Shown(lineId: 8, text: "second")])
    }

    @Test func aStartPastTheEndLooksAtNoLine() {
        var lines = [Shown(lineId: 1, text: "one")]
        apply(&lines, from: 5, edit(1, "ONE"))
        #expect(lines == [Shown(lineId: 1, text: "one")])
    }

    @Test func aConsoleLineKeepsItsTimeAndIdAndADeletedOneIsNothing() {
        let red = [ColorRun(start: 0, length: 4, fg: 1)]
        var lines = [
            ConsoleLine(text: "You hit the rat.", time: 1000, lineId: 4),
            ConsoleLine(text: "HP: 10> ", isPrompt: true, time: 2000, lineId: 5),
        ]
        LineUpdates.applyLineUpdates(&lines, from: 0, updates: [
            LineUpdated(lineId: 4, text: "You MISS the rat.", runs: red),
            LineUpdated(lineId: 5, text: "ignored", runs: red, isPrompt: true, deleted: true),
        ])
        #expect(lines == [
            ConsoleLine(text: "You MISS the rat.", runs: red, time: 1000, lineId: 4),
            ConsoleLine(text: "", time: 2000, lineId: 5, deleted: true),
        ])
    }
}
