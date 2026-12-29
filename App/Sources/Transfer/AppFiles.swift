import Foundation
import MudletCore
import os

/// Where the app finds the engine's files, and where its own passing files go.
enum AppFiles {
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Transfers")

    /// The engine's data folder: Qt's AppDataLocation, Application Support with the organization's and the
    /// application's names after it, which the engine sets to Mudlet and Mudlet (Engine/host/MudletEngine.cpp)
    static var engineData: URL {
        if UserDefaults.standard.bool(forKey: "walkFolder") {
            return FileManager.default.temporaryDirectory.appending(path: "UITestEngine", directoryHint: .isDirectory)
        }
        return URL.applicationSupportDirectory.appending(path: "Mudlet", directoryHint: .isDirectory)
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

    /// Where a profile's .zip dropped on the start screen is copied, a folder for each drop: the drop's own file is
    /// gone once the drop has read it, and the import reads it again once the player confirms
    static var dropped: URL { staging.appending(path: "dropped", directoryHint: .isDirectory) }

    /// Copies a dropped file into a folder of its own under `dropped`
    static func copyDropped(_ file: URL) throws -> URL {
        let folder = dropped.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: file.lastPathComponent)
        try FileManager.default.copyItem(at: file, to: copy)
        return copy
    }

    /// Whether the file is a copy the app holds of another app's: iOS's in Documents/Inbox, or a drop's
    static func isCopy(_ url: URL) -> Bool {
        inInbox(url) || isDropped(url)
    }

    private static func isDropped(_ url: URL) -> Bool {
        dropFolder(url) != nil
    }

    /// The folder of the drop the file is a copy of: one directly in `dropped`, resolved, so it is the one checked that
    /// goes
    private static func dropFolder(_ url: URL) -> URL? {
        let folder = url.resolvingSymlinksInPath().deletingLastPathComponent()
        let inDropped = folder.deletingLastPathComponent().path == dropped.resolvingSymlinksInPath().path
        return inDropped ? folder : nil
    }

    /// Removes a copy the app holds of another app's file (`isCopy`), a drop's with its folder; any other file is not
    /// the app's to remove
    static func removeCopy(_ url: URL) {
        if inInbox(url) {
            try? FileManager.default.removeItem(at: url)
        } else if let folder = dropFolder(url) {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
