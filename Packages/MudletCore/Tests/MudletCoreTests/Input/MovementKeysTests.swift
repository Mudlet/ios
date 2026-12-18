@testable import MudletCore
import Testing

// The movement pad's keys, swipes, list and when it shows: Android's MovementKeysTest
@Suite struct MovementKeysTests {
    private let keypad = KeyModifier.keypad.bit

    private func digit(_ character: Character) -> KeyBinding {
        KeyBinding(key: Int(character.unicodeScalars.first!.value), modifiers: keypad)
    }

    @Test func withNoBindingAKeySendsTheShortWordTheGenericMapperFollows() {
        let words = ["n", "ne", "e", "se", "s", "sw", "w", "nw", "u", "d", "in", "out"]
        #expect(MovementKey.allCases.map { $0.press([]) } == words.map { .command($0) })
    }

    @Test func aCompassKeyPressesTheProfilesBindingOnItsNumberPadKey() {
        let digits: [MovementKey: Character] = [
            .northwest: "7", .north: "8", .northeast: "9", .west: "4", .east: "6", .southwest: "1", .south: "2", .southeast: "3",
        ]
        let all = Set(digits.values.map(digit))
        for (key, character) in digits {
            #expect(key.press(all) == .binding(digit(character), text: String(character)), "\(key)")
        }
        #expect(MovementKey.north.press(all.subtracting([digit("8")])) == .command("n"), "only its own key's binding")
    }

    @Test func aBindingOnTheDigitOffTheNumberPadOrWithAKeyHeldIsNotTheNumberPadKeys() {
        let others: Set<KeyBinding> = [
            KeyBinding(key: 0x38, modifiers: 0),
            KeyBinding(key: 0x38, modifiers: keypad | KeyModifier.control.bit),
            // Up, which the number pad's 8 is with Num Lock off
            KeyBinding(key: 0x0100_0013, modifiers: keypad),
        ]
        #expect(MovementKey.north.press(others) == .command("n"))
    }

    @Test func upDownInAndOutHaveNoNumberPadKeyAndAlwaysSendTheirWord() {
        let everyDigit = Set("0123456789".map(digit))
        #expect(MovementKey.up.press(everyDigit) == .command("u"))
        #expect(MovementKey.down.press(everyDigit) == .command("d"))
        #expect(MovementKey.in.press(everyDigit) == .command("in"))
        #expect(MovementKey.out.press(everyDigit) == .command("out"))
    }

    private struct Place: Equatable {
        var column: Int
        var row: Int
    }

    private func place(_ key: MovementKey) -> Place {
        let rows = MovementPadLayout.rows
        let row = rows.firstIndex { $0.contains(key) }!
        return Place(column: rows[row].firstIndex(of: key)!, row: row)
    }

    @Test func thePadHoldsEachKeyOnceWithTheCompassAsOnAMap() {
        let keys = MovementPadLayout.rows.flatMap { $0 }.compactMap { $0 }
        #expect(Set(keys) == Set(MovementKey.allCases))
        #expect(keys.count == MovementKey.allCases.count, "each key once")
        #expect(Set(MovementPadLayout.rows.map(\.count)) == [5], "rows of one width")

        let north = place(.north), south = place(.south), west = place(.west), east = place(.east)
        #expect(north.row < south.row && north.column == south.column, "north over south, in one column")
        #expect(west.column < east.column && west.row == east.row, "west left of east, in one row")
        #expect(place(.northwest) == Place(column: west.column, row: north.row), "north-west over west, left of north")
        #expect(place(.northeast) == Place(column: east.column, row: north.row))
        #expect(place(.southwest) == Place(column: west.column, row: south.row))
        #expect(place(.southeast) == Place(column: east.column, row: south.row))
        #expect(east.column - north.column == 1 && north.column - west.column == 1 && south.row - west.row == 1 && west.row - north.row == 1, "the compass's keys are side by side")
        #expect(place(.up).column == place(.down).column && place(.up).row < place(.down).row, "up over down")
        #expect(place(.in).column == place(.out).column && place(.in).row < place(.out).row, "in over out")
    }

    @Test func theThumbPadsAgainKeyTakesTheMiddleGapOfThePad() {
        #expect(MovementPadLayout.rows[MovementPadLayout.middleRow][MovementPadLayout.middleColumn] == nil)
        let north = place(.north)
        #expect(Place(column: MovementPadLayout.middleColumn, row: MovementPadLayout.middleRow) == Place(column: north.column, row: north.row + 1), "under north, between west and east")
    }

    private func swipe(_ dx: Double, _ dy: Double, diagonals: Bool, least: Double = 24) -> MovementKey? {
        MovementPadLayout.swipe(dx: dx, dy: dy, least: least, diagonals: diagonals)
    }

    @Test func aSwipeWalksTheCompassWayNearestItsAngleWithNorthUp() {
        let ways: [(Double, Double, MovementKey)] = [
            (0, -100, .north), (100, -100, .northeast), (100, 0, .east), (100, 100, .southeast),
            (0, 100, .south), (-100, 100, .southwest), (-100, 0, .west), (-100, -100, .northwest),
        ]
        for (dx, dy, key) in ways {
            #expect(swipe(dx, dy, diagonals: true) == key, "(\(dx), \(dy))")
        }
        // tan 22.5 degrees is about 0.414: a swipe a little under it from east is east, a little over north-east
        #expect(swipe(100, -40, diagonals: true) == .east)
        #expect(swipe(100, -43, diagonals: true) == .northeast)
        #expect(swipe(-30, 100, diagonals: true) == .south, "just west of south")
        #expect(swipe(-100, 1, diagonals: true) == .west, "west the other side of the half turn")
    }

    @Test func withoutTheDiagonalsASwipeAtAnyAngleWalksTheNearestOfNorthEastSouthAndWest() {
        let ways: [(Double, Double, MovementKey)] = [
            (0, -100, .north), (100, 0, .east), (0, 100, .south), (-100, 0, .west),
            // Off the diagonals by a little either side: the straight way nearer
            (100, -90, .east), (90, -100, .north), (100, 90, .east), (90, 100, .south),
            (-100, 90, .west), (-90, 100, .south), (-100, -90, .west), (-90, -100, .north),
            // What walks north-east with them
            (100, -43, .east), (43, -100, .north),
        ]
        for (dx, dy, key) in ways {
            #expect(swipe(dx, dy, diagonals: false) == key, "(\(dx), \(dy))")
        }
        for dx in stride(from: -100, through: 100, by: 5) {
            for dy in stride(from: -100, through: 100, by: 5) {
                guard let way = swipe(Double(dx), Double(dy), diagonals: false) else { continue }
                #expect(!way.diagonal, "(\(dx), \(dy)) walks \(way)")
            }
        }
        #expect(swipe(16, -16, diagonals: false) == nil, "a tap still")
        #expect(swipe(100, -90, diagonals: true) == .northeast, "with them, as before")
    }

    @Test func aSwipeShorterThanTheLeastIsATap() {
        #expect(swipe(0, 0, diagonals: true) == nil)
        #expect(swipe(16, -16, diagonals: true) == nil)
        #expect(swipe(17, -17, diagonals: true) == .northeast)
        #expect(swipe(0, -24, diagonals: true) == .north)
    }

    @Test func theSwipePadsListHasEachWayOnceThoseNoSwipeGivesFirst() {
        let listed = MovementPadLayout.listed
        #expect(listed.count == MovementKey.allCases.count)
        #expect(Set(listed) == Set(MovementKey.allCases))
        #expect(Array(listed.prefix(4)) == [.up, .down, .in, .out])
    }

    @Test func withoutTheDiagonalsTheSwipePadsListHasTheOtherEightInTheSameOrder() {
        #expect(MovementPadLayout.listed(diagonals: true) == MovementPadLayout.listed)
        let diagonals: Set<MovementKey> = [.northeast, .southeast, .southwest, .northwest]
        #expect(MovementPadLayout.listed(diagonals: false) == MovementPadLayout.listed.filter { !diagonals.contains($0) })
    }

    @Test func aRoomsExitIsTheKeyOfItsDirectionAndASpecialExitHasNone() {
        let twelve = ["n", "ne", "e", "se", "s", "sw", "w", "nw", "up", "down", "in", "out"]
        #expect(twelve.map(MovementKey.ofExit) == MovementKey.allCases)
        for special in ["u", "d", "climb rope", "N", ""] {
            #expect(MovementKey.ofExit(special) == nil, "\(special)")
        }
    }

    @Test func thePadShowsOnAPhoneHeldUprightWithNoKeyboard() {
        func shown(enabled: Bool = true, hiddenInput: Bool = false, hardwareKeyboard: Bool = false, keyboardUp: Bool = false, width: Int = 360, height: Int = 640) -> Bool {
            MovementPadLayout.shown(enabled: enabled, hiddenInput: hiddenInput, hardwareKeyboard: hardwareKeyboard, keyboardUp: keyboardUp, width: width, height: height)
        }

        #expect(shown())
        #expect(shown(width: 320, height: 480), "the narrowest and lowest window it shows in")
        #expect(!shown(enabled: false), "turned off")
        #expect(!shown(hiddenInput: true), "a password is asked for")
        #expect(!shown(hardwareKeyboard: true), "a keyboard is attached")
        #expect(!shown(keyboardUp: true), "the on-screen keyboard is up")
        #expect(!shown(width: 319), "too narrow for its keys")
        #expect(!shown(width: 640, height: 360), "a phone on its side")
        #expect(!shown(height: 479))
    }

    @Test func thePadWithTheButtonThatHidesItFitsTheNarrowestWindowItShowsIn() {
        let keys = MovementPadLayout.rows[0].count * MovementPadLayout.keySide
        // The hide button, as wide as a key, and the row's padding of 8 a side
        #expect(keys + MovementPadLayout.keySide + 16 <= MovementPadLayout.minWidth)
    }
}
