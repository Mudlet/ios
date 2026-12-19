/// What the player has done with each feature callout (`CalloutRules`), kept in a `SettingsStore` (`UserDefaults` in
/// the app) under Android's keys, `callout:<id>:dismissed` and `callout:<id>:shown`: the player's data.
public final class StoredCallouts: CalloutStore {
    private let store: any SettingsStore

    public init(store: any SettingsStore) {
        self.store = store
    }

    public func dismissed(_ id: String) -> Bool { store.object(forKey: Self.dismissedKey(id)) as? Bool ?? false }

    public func dismiss(_ id: String) { store.set(true, forKey: Self.dismissedKey(id)) }

    public func appearances(_ id: String) -> Int { store.object(forKey: Self.shownKey(id)) as? Int ?? 0 }

    public func setAppearances(_ id: String, _ count: Int) { store.set(count, forKey: Self.shownKey(id)) }

    /// Each of ids as never shown, and dismissed or not: a UI test's start
    public func reset(_ ids: some Sequence<String>, dismissed: Bool) {
        for id in ids {
            store.set(dismissed, forKey: Self.dismissedKey(id))
            store.set(nil, forKey: Self.shownKey(id))
        }
    }

    public static func dismissedKey(_ id: String) -> String { "callout:\(id):dismissed" }

    public static func shownKey(_ id: String) -> String { "callout:\(id):shown" }
}
