import Observation

/// The values of `AppSetting`'s settings, kept in a `SettingsStore` (`UserDefaults.standard` in the app) and read and
/// changed on the main thread. Observable, so a view that reads one is redrawn when it changes; `$settings[setting]`
/// binds a control to one.
@MainActor
@Observable
public final class AppSettings {
    /// The games added in the app that have not had the app's values of `AppSetting.mudletSettings` yet, by name, as
    /// Android keeps them. A game the app did not add, such as one copied from desktop Mudlet, keeps its own.
    public static let gamesAwaitingDefaultsKey = "gamesAwaitingDefaults"

    @ObservationIgnored private let store: any SettingsStore
    private var values: [String: any Sendable]
    private var gamesAwaitingDefaults: Set<String>

    public init(store: any SettingsStore) {
        self.store = store
        gamesAwaitingDefaults = Set(store.object(forKey: Self.gamesAwaitingDefaultsKey) as? [String] ?? [])
        values = Dictionary(uniqueKeysWithValues: AppSetting.all.map { ($0.key, $0.readAny(store)) })
    }

    /// Reads the values again from the store, where the app's own controls, as the movement pad's, write some.
    public func refresh() {
        for setting in AppSetting.all { values[setting.key] = setting.readAny(store) }
    }

    public subscript<Value>(setting: Setting<Value>) -> Value {
        get { values[setting.key] as? Value ?? setting.defaultValue }
        set { set(setting, newValue) }
    }

    /// Changes and stores the value, normalised as the setting keeps it; nothing is stored when it is unchanged.
    public func set<Value>(_ setting: Setting<Value>, _ value: Value) {
        let normalised = setting.normalised(value)
        guard normalised != self[setting] else { return }
        values[setting.key] = normalised
        setting.write(normalised, to: store)
    }

    /// Back to what Mudlet starts a profile with.
    public func setToMudletDefault<Value>(_ setting: Setting<Value>) {
        set(setting, setting.mudletDefault)
    }

    /// Whether this setting's value here is other than what Mudlet starts a profile with.
    public func differsFromMudlets(_ setting: any AnySetting) -> Bool {
        values[setting.key].map(setting.differsFromMudlets) ?? false
    }

    /// This setting's value here, as Mudlet's `setConfig()` takes it.
    public func mudletValue(of setting: any AnySetting) -> Variant {
        values[setting.key].flatMap(setting.mudletVariant(of:)) ?? setting.mudletDefaultVariant
    }

    /// Whether the game `name` is to be given the app's values of `AppSetting.mudletSettings` as it loads.
    public func awaitsDefaults(_ name: String) -> Bool {
        gamesAwaitingDefaults.contains(name)
    }

    /// Marks the game `name` as to be given them, as when it is added, or not, once it has them or is deleted.
    public func setAwaitsDefaults(_ name: String, _ awaits: Bool) {
        guard gamesAwaitingDefaults.contains(name) != awaits else { return }
        if awaits {
            gamesAwaitingDefaults.insert(name)
        } else {
            gamesAwaitingDefaults.remove(name)
        }
        store.set(gamesAwaitingDefaults.sorted(), forKey: Self.gamesAwaitingDefaultsKey)
    }
}
