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

    @Test func aPasswordIsKeptByTheNameWhateverItsCase() throws {
        #expect(try !store.has("Achaea"))
        #expect(store.set("Achaea", "s3cret"))
        #expect(try store.has("ACHAEA"))
        #expect(try store.password("achaea") == "s3cret")
        #expect(store.forget("aChAeA"))
        #expect(try store.password("Achaea") == nil)
        #expect(store.forget("Achaea"))
    }

    @Test func anEmptyPasswordIsNone() throws {
        store.set("Achaea", "s3cret")
        #expect(store.set("Achaea", ""))
        #expect(try !store.has("Achaea"))
        #expect(store.all() == [])
    }

    @Test func forgetAllLeavesNone() throws {
        store.set("Achaea", "a")
        store.set("Aardwolf", "b", .proxy)
        #expect(store.forgetAll())
        #expect(items.items.isEmpty)
    }

    @Test func theProxysIsApartFromTheGames() throws {
        store.set("Achaea", "game")
        store.set("Achaea", "proxy", .proxy)
        #expect(try store.password("Achaea") == "game")
        #expect(try store.password("Achaea", .proxy) == "proxy")
        store.forget("Achaea")
        #expect(try store.password("Achaea", .proxy) == "proxy")
        #expect(store.all()?.sorted() == ["proxy"])
    }

    @Test func theAccountsAreAndroidsKeys() {
        // Stored names: a device's Keychain keeps them
        #expect(PasswordStore.account("My Game") == "my game")
        #expect(PasswordStore.account("My Game", .proxy) == "proxy:my game")
        #expect(PasswordStore.account(RemotePlay.storedAs, .remote) == "remote:pc")
        store.set("Achaea", "a")
        store.set("Aardwolf", "b", .proxy)
        #expect(items.items == ["achaea": "a", "proxy:aardwolf": "b"])
    }

    @Test func whatCannotBeReadOrKeptSaysSo() throws {
        store.set("Achaea", "s3cret")
        let locked = SecretItemsError(status: -25308)
        items.failing = locked
        #expect(throws: locked) { try store.password("Achaea") }
        #expect(throws: locked) { try store.has("Achaea") }
        #expect(!store.set("Achaea", "new"))
        #expect(!store.forget("Achaea"))
        #expect(!store.forgetAll())
        #expect(store.all() == nil)
        items.failing = nil
        #expect(try store.password("Achaea") == "s3cret")
    }

    #if canImport(Security)
        // The real Keychain, under a service of the test's own. A test bundle with no host app may have no Keychain
        // (errSecMissingEntitlement), which says nothing of the code
        @Test func theKeychainKeepsReplacesListsAndRemoves() throws {
            let keychain = KeychainSecrets(service: "org.mudlet.mudlet.tests.\(UInt32.random(in: 0...UInt32.max))")
            do {
                try keychain.setSecret("one", for: "achaea")
            } catch let error as SecretItemsError where error.status == -34018 {
                return
            }
            defer { try? keychain.removeSecret("achaea") }
            try keychain.setSecret("two", for: "achaea")
            #expect(try keychain.secret("achaea") == "two")
            #expect(try keychain.accounts() == ["achaea"])
            try keychain.removeSecret("achaea")
            try keychain.removeSecret("achaea")
            #expect(try keychain.secret("achaea") == nil)
            #expect(try keychain.accounts() == [])
        }
    #endif
}
