/// How the app's last run ended, for the notices it shows as it starts again: that iOS ended it while it was away with
/// games connected, which Android's `EngineStopped` explains, or that it crashed, which Android's `EngineCrash` offers
/// to report. The engine runs in the app's process, so the app's end is the engine's.
///
/// iOS tells an app nothing as it ends a suspended one, nor as the app crashes, so each run records where it is as it
/// goes (`appRun` in the store, with when the device started, `appRunBoot`: the player's data) and the next one reads
/// it: a run that never recorded its end ended where it last was. Away, that is iOS ending it, or the player closing it
/// from the app switcher once it was away, which iOS does the same way; in front, a crash, or iOS's watchdog stopping a
/// run that hung. A run from before the device last started ended with the device, which is no crash.
@MainActor
public final class AppRuns {
    /// How the last run ended.
    public enum Ending: Sendable, Hashable {
        /// It recorded its end, or there was none: the app's first run
        case clean
        /// Away from the screen, its games connected or not
        case endedAway(connected: Bool)
        /// In front
        case crashed

        /// What a problem report says of it, in English, as the issues it goes to are
        public var reported: String {
            switch self {
            case .clean: "ended normally, or none since the device started"
            case .endedAway(connected: false): "ended while away, no game connected"
            case .endedAway(connected: true): "ended while away, with games connected"
            case .crashed: "ended in front: a crash, or stopped for not responding"
            }
        }
    }

    /// What a run records, by its stored value
    enum Record: String {
        case front, away, awayConnected, ended
    }

    nonisolated public static let runKey = "appRun"
    nonisolated public static let bootKey = "appRunBoot"
    nonisolated public static let stoppedAnsweredKey = "engineStoppedAnswered"

    private let store: any SettingsStore
    private let bootedAt: Double

    /// bootedAt is when the device started, in seconds since 1970: `Date().timeIntervalSince1970 -
    /// ProcessInfo.processInfo.systemUptime` in the app.
    public init(store: any SettingsStore, bootedAt: Double) {
        self.store = store
        self.bootedAt = bootedAt
    }

    /// How the last run ended, read once as this one starts, in front.
    public func started() -> Ending {
        let last = (store.object(forKey: Self.runKey) as? String).flatMap(Record.init(rawValue:))
        let lastBoot = store.object(forKey: Self.bootKey) as? Double
        record(.front)
        // Two readings of the start differ by the time between them; a restart is minutes at the least
        if let lastBoot, abs(lastBoot - bootedAt) > 60 { return .clean }
        switch last {
        case nil, .ended: return .clean
        case .away: return .endedAway(connected: false)
        case .awayConnected: return .endedAway(connected: true)
        case .front: return .crashed
        }
    }

    /// The app came to the front, or went away with `connected` games connected.
    public func moved(front: Bool, connected: Int = 0) {
        record(front ? .front : connected > 0 ? .awayConnected : .away)
    }

    /// iOS told the app it ends.
    public func ending() {
        record(.ended)
    }

    /// Whether the player has answered the notice that iOS ended Mudlet, which then never shows again, as on Android.
    public var stoppedAnswered: Bool {
        // A launch argument (`-engineStoppedAnswered NO`) comes as a string
        get {
            switch store.object(forKey: Self.stoppedAnsweredKey) {
            case let answered as Bool: answered
            case let answered as String: ["YES", "true", "1"].contains(answered)
            default: false
            }
        }
        set { store.set(newValue, forKey: Self.stoppedAnsweredKey) }
    }

    /// The notice for ending, if any: the one about iOS ending Mudlet only where games were connected, which lost
    /// their connection, and until the player answers it; the offer to report a crash once for each crash.
    public func notice(after ending: Ending) -> LaunchNotice? {
        switch ending {
        case .clean, .endedAway(connected: false): return nil
        case .endedAway(connected: true): return stoppedAnswered ? nil : .endedAway
        case .crashed: return .crashed
        }
    }

    private func record(_ record: Record) {
        store.set(record.rawValue, forKey: Self.runKey)
        store.set(bootedAt, forKey: Self.bootKey)
    }
}

/// A notice the app shows as it starts, about how its last run ended.
public enum LaunchNotice: Sendable, Hashable {
    /// iOS ended Mudlet away from the screen, so its games lost their connection
    case endedAway
    /// Mudlet crashed: an offer to report it
    case crashed
}
