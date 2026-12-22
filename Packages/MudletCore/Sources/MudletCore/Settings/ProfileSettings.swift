import Observation

/// One open game's own values of `AppSetting.mudletSettings`, which Mudlet keeps with its profile, as Android's
/// `ProfileSession` reads and changes them. The engine answers each call at once, so a change shows what Mudlet then
/// holds, not a guess put right later.
@MainActor
@Observable
public final class ProfileSettings {
    public let name: String
    @ObservationIgnored private let engine: any IEngine
    @ObservationIgnored private let app: AppSettings
    private var values: [String: Variant] = [:]

    /// Whether the engine answers at once now, for `refreshIfAnswered()`: a call into it waits for a profile it loads
    @ObservationIgnored public var answersAtOnce: () -> Bool = { true }

    /// Whether the game is connected now, which `GameSession` keeps up to date from the engine's status. As it ends,
    /// what waited for the next connection no longer does: Mudlet reads it as the game connects again.
    public var isConnected = false {
        didSet {
            if !isConnected { settingAwaitsConnection = false }
        }
    }

    /// A setting Mudlet reads only as the game connects was changed while it was connected: the screen says it waits
    /// for the next connection, then calls `settingAwaitsConnectionShown()`, or the connection ends.
    public private(set) var settingAwaitsConnection = false

    public init(name: String, engine: any IEngine, app: AppSettings) {
        self.name = name
        self.engine = engine
        self.app = app
    }

    /// As the profile loads: a game added in the app is first given the app's values that are not what Mudlet starts a
    /// profile with (those the player changed, and the app's own defaults where they differ), then all are read. For
    /// the rest the game keeps Mudlet's, some of which Mudlet picks for the game. Returns the keys it did not take,
    /// with why, which it is not offered again, as on Android.
    @discardableResult
    public func loaded() throws(EngineRefusal) -> [String: String] {
        var refused: [String: String] = [:]
        if app.awaitsDefaults(name) {
            let own = AppSetting.mudletSettings.filter(app.differsFromMudlets)
            if !own.isEmpty {
                refused = try engine.setSettings(
                    Dictionary(uniqueKeysWithValues: own.map { ($0.key, app.mudletValue(of: $0)) }))
            }
            app.setAwaitsDefaults(name, false)
        }
        try refresh()
        return refused
    }

    /// Reads this game's settings again, as a script may have changed them.
    public func refresh() throws(EngineRefusal) {
        values = try engine.settings(AppSetting.mudletSettings.map(\.key))
    }

    /// Reads them again as they are about to be shown, unless that would hold the screen up or Mudlet refuses: those read
    /// last stay.
    public func refreshIfAnswered() {
        if answersAtOnce() { try? refresh() }
    }

    /// This game's value of `setting`, one of `AppSetting.mudletSettings`, as Mudlet last gave it; until then, or for
    /// one Mudlet does not know, the app's.
    public func value<Value>(_ setting: Setting<Value>) -> Value {
        values[setting.key].flatMap(setting.value(fromMudlet:)) ?? app[setting]
    }

    /// Changes this game's `setting` to `value`; throws Mudlet's reason when it does not take it.
    public func change<Value>(_ setting: Setting<Value>, to value: Value) throws(EngineRefusal) {
        try give([setting.key: setting.mudletValue(setting.normalised(value))])
    }

    /// Puts this game's `settings` back to what Mudlet starts a profile with, in one call.
    public func reset(_ settings: [any AnySetting]) throws(EngineRefusal) {
        try give(Dictionary(uniqueKeysWithValues: settings.map { ($0.key, $0.mudletDefaultVariant) }))
    }

    /// Desktop Mudlet's "Clear stored media": empties this game's media cache and says so in its main console, in
    /// these messages (`MediaCache`).
    public func clearStoredMedia(cleared: String, failed: (_ reason: String) -> String) throws(EngineRefusal) {
        guard engine.runLua(MediaCache.clearLua(cleared: cleared, failed: failed)) else {
            throw EngineRefusal("the engine has stopped")
        }
    }

    public func settingAwaitsConnectionShown() {
        settingAwaitsConnection = false
    }

    private func give(_ given: [String: Variant]) throws(EngineRefusal) {
        // What the engine holds before, not what was last read, as a script may have changed it since
        let before = try engine.settings(Array(given.keys))
        let refused = try engine.setSettings(given)
        let after = try engine.settings(Array(given.keys))
        values.merge(after) { $1 }
        let changed = given.keys.filter { refused[$0] == nil && after[$0] != before[$0] }
        if isConnected && changed.contains(where: AppSetting.readAsItConnects.contains) {
            settingAwaitsConnection = true
        }
        if !refused.isEmpty {
            throw EngineRefusal(
                refused.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "; "))
        }
    }
}

extension AppSettings {
    /// Changes `setting`, one of `AppSetting.mudletSettings`, for the games to come and for each game open now;
    /// returns what each open game that did not take it said, by its name.
    public func setForEveryGame<Value>(
        _ setting: Setting<Value>, _ value: Value, open games: [ProfileSettings]
    ) -> [String: EngineRefusal] {
        set(setting, value)
        var refused: [String: EngineRefusal] = [:]
        for game in games {
            do {
                try game.change(setting, to: value)
            } catch {
                refused[game.name] = error
            }
        }
        return refused
    }
}
