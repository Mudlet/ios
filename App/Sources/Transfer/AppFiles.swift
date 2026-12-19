import Foundation
import MudletCore
import os

/// Where the app finds the engine's files, and where its own passing files go.
enum AppFiles {
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Transfers")

    /// The engine's data folder: Qt's AppDataLocation, Application Support with the organization's and the
    /// application's names after it, which the engine sets to Mudlet and Mudlet (Engine/host/MudletEngine.cpp)
    static var engineData: URL {
        URL.applicationSupportDirectory.appending(path: "Mudlet", directoryHint: .isDirectory)
            .appending(path: "Mudlet", directoryHint: .isDirectory)
    }

    /// The command suggestions' and pinned commands' own folder, which holds nothing else (`SuggestFile`)
    static var suggestions: URL { CommandSuggestions.folder }

    /// Where each window's transfers stage what they write
    static var staging: URL { URL.cachesDirectory.appending(path: "transfers", directoryHint: .isDirectory) }

    /// The engine's profiles, with a folder of staging named scratch for one window's transfers
    static func profileFiles(scratch: String) -> ProfileFiles {
        ProfileFiles(dataFolder: engineData, scratch: staging.appending(path: scratch, directoryHint: .isDirectory))
    }

    /// Removes what earlier launches' windows staged and left: once a launch, before any window stages
    static func clearStaging() {
        try? FileManager.default.removeItem(at: staging)
    }

    /// Takes a file another app opened with Mudlet out of Documents/Inbox, where iOS copies it and which would go into
    /// the player's backups, into the window's scratch folder, removing the one adopted there before, and returns
    /// where it now is. A file not in the inbox stays where it is. Only while no import reads the one adopted before.
    static func adopt(_ opened: URL, into scratch: URL) -> URL {
        guard inInbox(opened) else { return opened }
        let folder = scratch.appending(path: "profile-opened", directoryHint: .isDirectory)
        let files = FileManager.default
        try? files.removeItem(at: folder)
        let adopted = folder.appending(path: opened.lastPathComponent)
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try files.moveItem(at: opened, to: adopted)
            return adopted
        } catch {
            log.error("An opened file stays in the inbox: \(error.localizedDescription, privacy: .public)")
            return opened
        }
    }

    /// Whether the file is one iOS copied into Documents/Inbox
    static func inInbox(_ url: URL) -> Bool {
        // iOS gives the inbox's path under /private/var, where the app's own folders are named under /var
        let inbox = URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)
            .resolvingSymlinksInPath().path
        return url.resolvingSymlinksInPath().path.hasPrefix(inbox + "/")
    }

    /// Removes a file iOS copied into Documents/Inbox, which the player's backups would keep; any other is not the
    /// app's to remove
    static func removeFromInbox(_ url: URL) {
        if inInbox(url) { try? FileManager.default.removeItem(at: url) }
    }
}
