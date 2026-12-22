import Testing

@testable import MudletCore

// The rows the script editor's other designs list: Android's TreeRowsTest (Workbench) and PageEntriesTest (One page)
@Suite struct ScriptDesignsTests {
    private func node(_ id: Int, _ parent: Int, folder: Bool = false) -> ScriptItemInfo {
        ScriptItemInfo(id: id, parent: parent, name: "n\(id)", folder: folder, enabled: true, active: true)
    }

    private struct Row: Equatable {
        let id: Int
        let depth: Int
        let children: Int
        init(_ id: Int, _ depth: Int, _ children: Int) {
            self.id = id
            self.depth = depth
            self.children = children
        }
    }

    // A folder (1) with an item (2) and a folder (3) in it, which has an item (4); a trigger (5) that another (6)
    // chains from
    private var items: [ScriptItemInfo] {
        [node(1, 0, folder: true), node(2, 1), node(3, 1, folder: true), node(4, 3), node(5, 0), node(6, 5)]
    }

    private func shown(_ rows: [TreeRow]) -> [Row] { rows.map { Row($0.item.id, $0.depth, $0.children) } }

    @Test func closedTheTopLevelShowsAloneWithWhatEachHolds() {
        #expect(shown(treeRows(items, open: [])) == [Row(1, 0, 2), Row(5, 0, 1)])
    }

    @Test func anOpenedFolderShowsWhatIsInItALevelDeeper() {
        #expect(shown(treeRows(items, open: [1])) == [Row(1, 0, 2), Row(2, 1, 0), Row(3, 1, 1), Row(5, 0, 1)])
    }

    @Test func aFolderOpenedInsideAClosedOneStaysHidden() {
        #expect(treeRows(items, open: [3]).map(\.item.id) == [1, 5])
    }

    @Test func anItemThatHoldsOthersOpensAsAFolderDoes() {
        #expect(shown(treeRows(items, open: [5])) == [Row(1, 0, 2), Row(5, 0, 1), Row(6, 1, 0)])
    }

    @Test func aLoopOfParentsListsEachItemOnceInTheTree() {
        let loop = [node(1, 0, folder: true), node(2, 1, folder: true), node(1, 2, folder: true)]
        #expect(treeRows(loop, open: [1, 2]).map(\.item.id) == [1, 2])
    }

    // At the top an item (1) that another (2) chains from, and a folder (3) with an item (4) and a folder (5) with an
    // item (6) in it
    private var triggers: [ScriptItemInfo] {
        [node(1, 0), node(2, 1), node(3, 0, folder: true), node(4, 3), node(5, 3, folder: true), node(6, 5)]
    }

    private func shown(_ entries: [PageEntry]) -> [String] {
        entries.map {
            switch $0 {
            case .heading(let heading):
                "h\(heading.folder?.id ?? 0):\(heading.path.map(\.id)):\(heading.count)"
                    + (heading.collapsed ? "-" : "")
            case .item(let item): "i\(item.item.id)@\(item.index)/\(item.count)+\(item.depth)"
            case .gone(let gone): "gone \(gone.name)"
            }
        }
    }

    @Test func eachFolderIsAHeadingWithTheItemsInItAndWhatTheyHold() {
        #expect(
            shown(pageEntries([.trigger: triggers], kinds: [.trigger], collapsed: []))
                == ["h0:[]:2", "i1@0/2+0", "i2@1/2+1", "h3:[3]:1", "i4@0/1+0", "h5:[3, 5]:1", "i6@0/1+0"])
    }

    @Test func aCollapsedFolderHidesItsItemsAndTheFoldersInIt() {
        #expect(
            shown(pageEntries([.trigger: triggers], kinds: [.trigger], collapsed: [ScriptItemKey(.trigger, 3)]))
                == ["h0:[]:2", "i1@0/2+0", "i2@1/2+1", "h3:[3]:1-"])
    }

    @Test func aFolderInsideAnItemIsAHeadingAfterTheItems() {
        let timers = [node(1, 0), node(2, 1, folder: true), node(3, 2), node(4, 0)]
        #expect(
            shown(pageEntries([.timer: timers], kinds: [.timer], collapsed: []))
                == ["h0:[]:2", "i1@0/2+0", "i4@1/2+0", "h2:[2]:1", "i3@0/1+0"])
    }

    @Test func onlyTheKindsAskedForAndListedShow() {
        let lists: [ScriptItemKind: [ScriptItemInfo]] = [.trigger: triggers, .alias: [node(1, 0)]]
        #expect(pageEntries(lists, kinds: [.alias, .script], collapsed: []).map(\.kind) == [.alias, .alias])
    }

    @Test func aLoopOfParentsListsEachItemOnceOnThePage() {
        let loop = [node(1, 0, folder: true), node(2, 1), node(3, 2), node(2, 3)]
        #expect(
            shown(pageEntries([.trigger: loop], kinds: [.trigger], collapsed: []))
                == ["h0:[]:0", "h1:[1]:2", "i2@0/2+0", "i3@1/2+1"])
    }

    @Test func anItemThatHoldsNothingOpensToNothing() {
        #expect(shown(treeRows(items, open: [2, 4])) == shown(treeRows(items, open: [])))
    }

    @Test func eachLevelOpenedIsSetInOneMore() {
        #expect(
            shown(treeRows(items, open: [1, 3]))
                == [Row(1, 0, 2), Row(2, 1, 0), Row(3, 1, 1), Row(4, 2, 0), Row(5, 0, 1)])
    }

    @Test func aChainOfItemsIsSetInALevelAtEachLink() {
        let chain = [node(1, 0), node(2, 1), node(7, 2)]
        #expect(
            shown(pageEntries([.trigger: chain], kinds: [.trigger], collapsed: []))
                == ["h0:[]:3", "i1@0/3+0", "i2@1/3+1", "i7@2/3+2"])
    }

    @Test func kindsComeInTheOrderAskedFor() {
        let lists: [ScriptItemKind: [ScriptItemInfo]] = [.trigger: [node(1, 0)], .alias: [node(2, 0)]]
        #expect(
            pageEntries(lists, kinds: [.alias, .trigger], collapsed: []).map(\.kind)
                == [.alias, .alias, .trigger, .trigger])
    }

    @Test func aCollapsedTopLevelHidesTheWholeKind() {
        #expect(
            shown(pageEntries([.trigger: triggers], kinds: [.trigger], collapsed: [ScriptItemKey(.trigger, 0)]))
                == ["h0:[]:2-"])
    }

    @Test func aCollapsedFolderOfAnotherKindHidesNothing() {
        #expect(
            pageEntries([.trigger: triggers], kinds: [.trigger], collapsed: [ScriptItemKey(.alias, 3)])
                == pageEntries([.trigger: triggers], kinds: [.trigger], collapsed: []))
    }

    @Test func entriesOfTheSameIdInTwoKindsHaveTheirOwnIds() {
        let lists: [ScriptItemKind: [ScriptItemInfo]] = [.trigger: [node(1, 0)], .alias: [node(1, 0)]]
        let entries = pageEntries(lists, kinds: [.trigger, .alias], collapsed: [])
        #expect(Set(entries.map(\.id)).count == 4)
    }

    private func shown(_ sections: [PageSection]) -> [String] {
        sections.map {
            switch $0 {
            case .rows(let entries): entries.map { "\($0.key.id)" }.joined(separator: " ")
            case .unfolded(let key): "unfolded \(key.id)"
            }
        }
    }

    @Test func eachHeadingHasASectionAndTheItemUnfoldedOneInItsRowsPlace() {
        let entries = pageEntries([.trigger: triggers], kinds: [.trigger], collapsed: [])
        #expect(shown(pageSections(entries, unfolded: nil)) == ["0 1 2", "3 4", "5 6"])
        #expect(
            shown(pageSections(entries, unfolded: ScriptItemKey(.trigger, 1)))
                == ["0", "unfolded 1", "2", "3 4", "5 6"])
        #expect(
            shown(pageSections(entries, unfolded: ScriptItemKey(.trigger, 4))) == ["0 1 2", "3", "unfolded 4", "5 6"])
        #expect(shown(pageSections(entries, unfolded: ScriptItemKey(.alias, 1))) == ["0 1 2", "3 4", "5 6"])
    }

    @Test func aFolderUnfoldedKeepsItsHeading() {
        let entries = pageEntries([.trigger: triggers], kinds: [.trigger], collapsed: [])
        let sections = pageSections(entries, unfolded: ScriptItemKey(.trigger, 3))
        #expect(shown(sections) == ["0 1 2", "3", "unfolded 3", "4", "5 6"])
        #expect(Set(sections.map(\.id)).count == sections.count)
    }

    @Test func theTopLevelsHeadingIsNeverUnfolded() {
        let entries = pageEntries([.trigger: triggers], kinds: [.trigger], collapsed: [])
        #expect(shown(pageSections(entries, unfolded: ScriptItemKey(.trigger, 0))) == ["0 1 2", "3 4", "5 6"])
    }

    @Test func aHeadingIsEmptyOnlyWithNoFolderInItEither() {
        let items = [node(1, 0, folder: true), node(2, 1, folder: true)]
        let empty = pageEntries([.trigger: items], kinds: [.trigger], collapsed: []).map {
            if case .heading(let heading) = $0 { heading.empty } else { false }
        }
        #expect(empty == [false, false, true])
    }
}
