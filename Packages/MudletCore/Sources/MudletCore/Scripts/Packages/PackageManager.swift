import Foundation
import Observation

/// The engine's package calls, for a refusal to say which was refused
public enum PackageRequest: Sendable, Hashable { case list, install, uninstall }

/// What the package manager has to tell the player, one at a time
public enum PackageNotice: Sendable, Hashable {
    /// The answer to installing a package: its name, or the one of that name already there, or the file's
    /// where it did not install, brought others with it or came as a map loaded.
    /// error says why, for all but .installed. earlier counts the same answers still to be shown, as a file tried again
    /// is answered again
    case installed(name: String, result: PackageInstallResult, error: String, earlier: Int = 0)
    /// The engine refused what was asked, for reason, in English
    case refused(PackageRequest, EngineRefusal)
    /// The repository's index could not be downloaded; cached when the one read before is still shown
    case indexFailed(cached: Bool)
    /// The package name could not be downloaded from the repository
    case downloadFailed(name: String)
    /// The index names no file for the package name
    case notInRepository(name: String)
}

/// The profile's packages as the package manager shows them (Android's PackagesClient): the list as the engine last
/// gave it, the installs it has not answered, and what to tell the player. The engine answers each call at once, on
/// the main thread, but for an install, which IFrontend.packageInstalled answers; the app's IFrontend passes that and
/// packagesChanged on.
@MainActor @Observable
public final class PackageManager {
    let engine: any IEngine
    private let finished: (String) -> Void

    /// The packages in the order installed, as the engine last listed them; nil until first asked for
    public private(set) var packages: [PackageInfo]?
    /// The files sent to be installed whose answer has not come, the oldest first
    public private(set) var installing: [String] = []
    /// The names of the packages installed as each of those files was sent, for the one it adds to be told by its name
    private var before: [String: Set<String>] = [:]
    /// What the screen is to tell the player, the oldest first; each is taken off once shown
    public private(set) var notices: [PackageNotice] = []

    /// finished is told of each file given to install once the engine is done with it, for a copy made for it to go
    public init(engine: any IEngine, finished: @escaping (String) -> Void = { _ in }) {
        self.engine = engine
        self.finished = finished
    }

    /// Lists the packages again
    public func ask() {
        do throws(EngineRefusal) {
            packages = try engine.packages()
        } catch {
            tell(.refused(.list, error))
        }
    }

    /// Installs the package file at path, which the engine must be able to read; false where the engine refused
    @discardableResult
    public func install(_ path: String) -> Bool {
        // Before the call, as the engine may answer within it
        installing.append(path)
        before[path] = names()
        do throws(EngineRefusal) {
            try engine.installPackage(path)
            return true
        } catch {
            if let at = installing.lastIndex(of: path) { installing.remove(at: at) }
            before[path] = nil
            finished(path)
            tell(.refused(.install, error))
            return false
        }
    }

    /// Installs the package at url as desktop does one dropped on it: Mudlet's own Lua installPackage() downloads it
    /// and tells the console how it went, and packagesChanged follows if it installed
    public func install(from url: String) {
        engine.runLua("installPackage(\(Self.luaString(url)))")
    }

    /// What the player typed as a package's web address, without the blanks and line breaks a paste brings, or nil
    /// unless it is an http or https one, as Android's UrlDialog asks. Mudlet's Lua installPackage() downloads only
    /// such an address that names a package file, and takes anything else for a file's path.
    public static func webAddress(_ text: String) -> String? {
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.hasPrefix("https://") || address.hasPrefix("http://") ? address : nil
    }

    /// Installs the package file at path in place of the installed package name, as desktop's Package Manager
    /// updates one from the repository: path is installed only once name is removed
    @discardableResult
    public func replace(_ name: String, with path: String) -> Bool {
        guard uninstall(name) else {
            finished(path)
            return false
        }
        return install(path)
    }

    /// Removes the package name, and lists the packages again; false where the engine refused
    @discardableResult
    public func uninstall(_ name: String) -> Bool {
        do throws(EngineRefusal) {
            try engine.uninstallPackage(name)
        } catch {
            tell(.refused(.uninstall, error))
            return false
        }
        ask()
        return true
    }

    /// Takes notice off notices, once the screen has shown it
    public func shown(_ notice: PackageNotice) {
        if let at = notices.firstIndex(of: notice) { notices.remove(at: at) }
    }

    /// Adds notice to notices, unless it equals the last: the screen shows the first notice until it is taken off, so
    /// one that equals the one before it would never show
    public func tell(_ notice: PackageNotice) {
        if notices.last != notice { notices.append(notice) }
    }

    /// IFrontend.packagesChanged: a script, an install or the profile's default packages changed them, asked for again
    /// once the list has been shown
    public func packagesChanged() {
        if packages != nil { ask() }
    }

    /// IFrontend.packageInstalled: the answer to an install, told if it was one of these
    public func packageInstalled(_ path: String, result: PackageInstallResult, error: String) {
        guard let at = installing.firstIndex(of: path) else { return }
        installing.remove(at: at)
        finished(path)
        let file = path.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? path
        let before = before.removeValue(forKey: path)
        // Mudlet's words name the file by its whole path, a folder of the app's own that tells the player nothing
        var reason = error.replacingOccurrences(of: path, with: file)
        // And open with what the notice says itself
        for said in ["could not be installed: ", "was installed, but not all of it works: "] {
            let said = "The package \"\(file)\" \(said)"
            if reason.hasPrefix(said) { reason.removeFirst(said.count) }
        }
        var name = file
        switch result {
        case .installed, .installedWithErrors:
            // Not while a map loads, which the call would wait for on the main thread
            guard let before, engine.isFree, let added = names()?.subtracting(before), added.count == 1 else { break }
            name = added.first ?? file
        case .alreadyInstalled:
            // The one to remove, which the file may be named unlike
            let said = "The package \"\(file)\" was not installed, as \""
            guard reason.hasPrefix(said) else { break }
            name = String(reason.dropFirst(said.count).prefix { $0 != "\"" })
        case .failed: break
        }
        func notice(_ earlier: Int) -> PackageNotice {
            .installed(name: name, result: result, error: reason, earlier: earlier)
        }
        var earlier = 0
        while notices.contains(notice(earlier)) { earlier += 1 }
        tell(notice(earlier))
    }

    private func names() -> Set<String>? { (try? engine.packages()).map { Set($0.map(\.name)) } }

    /// text as a Lua long string, its level past any closing bracket it holds
    public static func luaString(_ text: String) -> String {
        // Lua closes the string at the first ]=*] of its level in the bytes, the closing one's ] included: text's own
        // last ] would close [[ a]]] early
        let bytes = Array(text.utf8) + [UInt8(ascii: "]")]
        func closes(_ level: Int) -> Bool {
            let close = Array("]\(String(repeating: "=", count: level))]".utf8)
            guard bytes.count >= close.count else { return false }
            return (0...(bytes.count - close.count)).contains { bytes[$0..<($0 + close.count)].elementsEqual(close) }
        }
        var level = 0
        while closes(level) { level += 1 }
        let equals = String(repeating: "=", count: level)
        return "[\(equals)[\(text)]\(equals)]"
    }
}
