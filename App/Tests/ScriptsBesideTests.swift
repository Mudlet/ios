import MudletCore
import Testing

@testable import Mudlet

/// Which of the script library's open pages is the library's own and which is beside it, of the one path of both
@Suite struct ScriptsBesideTests {
    private let triggers = ScriptRoute.folder(.trigger, 0)
    private let combat = ScriptRoute.folder(.trigger, 1)
    private let hit = ScriptRoute.item(ScriptItemKey(.trigger, 2))
    private let heal = ScriptRoute.item(ScriptItemKey(.alias, 3))

    @Test func theFoldersAreTheLibrarysAndTheRestIsBesideIt() {
        #expect([ScriptRoute]().inLibrary.isEmpty && [ScriptRoute]().besideLibrary.isEmpty)
        let path = [triggers, combat, .errors, hit]
        #expect(path.inLibrary == [triggers, combat])
        #expect(path.besideLibrary == [.errors, hit])
    }

    @Test func aPageOpenedFromTheLibraryTakesThePlaceOfTheOneBesideIt() {
        var path = [triggers, .errors, hit]
        path.inLibrary.append(heal)
        #expect(path == [triggers, heal])
        path.besideLibrary = [.variables]
        #expect(path == [triggers, .variables])
    }

    @Test func goingIntoAFolderOrOutOfItKeepsWhatIsBesideIt() {
        var path = [triggers, hit]
        path.inLibrary.append(combat)
        #expect(path == [triggers, combat, hit])
        path.inLibrary = []
        #expect(path == [hit])
        path.besideLibrary = []
        #expect(path.isEmpty)
    }

    @Test func anotherDesignOpensTheItemAndNotALineOrAPartOfIt() {
        let key = ScriptItemKey(.trigger, 2)
        for last in [[hit], [.lua(key, line: 30)], [hit, .recipe(key, .then, line: 30)]] as [[ScriptRoute]] {
            var path = [triggers, .errors] + last
            path.leaveLine()
            #expect(path == [triggers, .errors, hit])
        }
        var path = [triggers, .errors]
        path.leaveLine()
        #expect(path == [triggers, .errors])
    }

    @Test func aFolderGoneTakesOnlyItsOwnFromBesideIt() {
        let combatKey = ScriptItemKey(.trigger, 1)
        var other = [triggers, combat, heal]
        other.leaveEach { $0 == combatKey }
        #expect(other == [triggers, heal])
        var its = [triggers, combat, hit]
        its.leaveEach { $0 == combatKey || $0 == ScriptItemKey(.trigger, 2) }
        #expect(its == [triggers])
    }
}
