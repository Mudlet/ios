import Foundation
import Observation

/// The games of "More games" the player hid, by name, kept in `UserDefaults` as `hiddenGames` (an array of strings,
/// Android's name for the same list), which is the player's data.
@MainActor
@Observable
final class HiddenGames {
    static let key = "hiddenGames"

    private let defaults: UserDefaults
    private(set) var names: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        names = Set(defaults.stringArray(forKey: Self.key) ?? [])
    }

    func hide(_ name: String) {
        store(names.union([name]))
    }

    func show(_ games: Set<String>) {
        store(names.subtracting(games))
    }

    private func store(_ hidden: Set<String>) {
        guard hidden != names else { return }
        names = hidden
        defaults.set(hidden.sorted(), forKey: Self.key)
    }
}
