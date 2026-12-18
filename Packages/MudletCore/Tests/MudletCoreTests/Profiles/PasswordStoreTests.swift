import MudletCore
import Testing

// The profiles' passwords: kept by the profile's name whatever its case, the game's apart from its proxy's, and what
// cannot be read or kept says so
@Suite struct PasswordStoreTests {
    let items = MemorySecrets()
    let store: PasswordStore

    init() {
        store = PasswordStore(items: items)
    }

    @Test func aPasswordIsKeptByTheNameWhateverItsCase() {
        #expect(!store.has("Achaea"))
        #expect(store.set("Achaea", "s3cret"))
        #expect(store.has("ACHAEA"))
        #expect(store.password("achaea") == "s3cret")
        #expect(store.forget("aChAeA"))
        #expect(store.password("Achaea") == nil)
        #expect(store.forget("Achaea"))
    }

    @Test func theProxysIsApartFromTheGames() {
        store.set("Achaea", "game")
        store.set("Achaea", "proxy", .proxy)
        #expect(store.password("Achaea") == "game")
        #expect(store.password("Achaea", .proxy) == "proxy")
        store.forget("Achaea")
        #expect(store.password("Achaea", .proxy) == "proxy")
        #expect(store.all()?.sorted() == ["proxy"])
    }

    @Test func theAccountsAreAndroidsKeys() {
        // Stored names: a device's Keychain keeps them
        #expect(PasswordStore.account("My Game") == "my game")
        #expect(PasswordStore.account("My Game", .proxy) == "proxy:my game")
        store.set("Achaea", "a")
        store.set("Aardwolf", "b", .proxy)
        #expect(items.items == ["achaea": "a", "proxy:aardwolf": "b"])
    }

    @Test func whatCannotBeReadOrKeptSaysSo() {
        store.set("Achaea", "s3cret")
        items.failing = SecretItemsError(status: -25308)
        #expect(store.password("Achaea") == nil)
        #expect(!store.has("Achaea"))
        #expect(!store.set("Achaea", "new"))
        #expect(!store.forget("Achaea"))
        #expect(store.all() == nil)
        items.failing = nil
        #expect(store.password("Achaea") == "s3cret")
    }
}
