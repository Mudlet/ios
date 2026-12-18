import Testing
@testable import MudletSuggest

struct SuggesterRegistryTests {
    @Test func eachProfileLearnsAlone() {
        let registry = SuggesterRegistry()
        let achaea = registry.forProfile("Achaea")
        let discworld = registry.forProfile("Discworld")
        #expect(achaea === registry.forProfile("Achaea"))
        #expect(achaea !== discworld)

        achaea.recordSent("kill rat")
        achaea.recordSent("loot")
        achaea.observeLine("A goblin is here.")
        discworld.recordSent("kill rat")

        #expect(achaea.suggest("").items.map(\.text).sorted() == ["kill rat", "loot"])
        #expect(discworld.suggest("lo").items.isEmpty)
        #expect(discworld.suggest("kill gob").items.isEmpty)
    }

    @Test func aRemovedProfileStartsAfresh() {
        let registry = SuggesterRegistry()
        registry.forProfile("a").recordSent("look")
        registry.remove("a")
        #expect(registry.forProfile("a").suggest("lo").items.isEmpty)
    }
}
