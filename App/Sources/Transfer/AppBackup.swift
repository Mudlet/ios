import Foundation
import MudletCore
import os

/// What the app does so iOS's backups and a new phone take of its data what Android's do (`BackupScope`,
/// `docs/architecture.md`, "Backup and moving to a new phone").
enum AppBackup {
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "backup")

    /// At each start, before the engine starts and anything reads this device's own settings: forgets what a
    /// restore or a new phone brought of this device's state, then marks what no backup is to take
    static func atStart() {
        do {
            try BackupScope.forgetIfRestored(dataFolder: AppFiles.engineData, defaults: .standard)
        } catch {
            log.error(
                "could not forget this device's state after a restore: \(Self.kind(error), privacy: .public) \(String(describing: error), privacy: .private)"
            )
        }
        markExcluded()
    }

    /// Marks again what no backup is to take, as a save that replaces a file loses its mark
    static func markExcluded() {
        do {
            try BackupScope.markExcluded(dataFolder: AppFiles.engineData, suggestionsFolder: AppFiles.suggestions)
        } catch {
            log.error(
                "could not keep a file out of backups: \(Self.kind(error), privacy: .public) \(String(describing: error), privacy: .private)"
            )
        }
    }

    // The error's kind alone in the clear: its text names the file, and with it a profile's name, the player's own
    private static func kind(_ error: any Error) -> String {
        let cocoa = error as NSError
        return "\(cocoa.domain) \(cocoa.code)"
    }
}
