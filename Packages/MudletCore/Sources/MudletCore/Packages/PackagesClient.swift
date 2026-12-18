import Observation

/// What the package manager has to tell the player, one at a time
public enum PackageNotice: Sendable, Hashable {
    /// The answer to installing the file named file: error says why, for all but .installed
    case installed(file: String, result: PackageInstallResult, error: String)
    /// The engine refused request (as IEngine names it: packages, installPackage, uninstallPackage) for reason, in
    /// English
    case refused(request: String, reason: String)
    /// The repository's index could not be downloaded; cached when the one downloaded before is still shown
    case indexFailed(cached: Bool)
    /// The package name could not be downloaded from the repository
    case downloadFailed(name: String)
    /// The index names no file for the package name
    case notInRepository(name: String)
}

/// The profile's packages as the package manager shows them (Android's PackagesClient): the list as the engine last
/// gave it, the installs it has not answered, and what to tell the player. finished is told of each install's file
/// once the engine is done with it. The engine answers each call at once, on the main thread; an install's answer
/// comes through IFrontend.packageInstalled, for onInstalled.
@MainActor @Observable
public final class PackagesClient {
    private let engine: any IEngine
    private let finished: (String) -> Void

    /// The packages in the order installed, as the engine last listed them; nil until it first does
    public private(set) var packages: [PackageInfo]?
    /// The files sent to be installed whose answer has not come
    public private(set) var installing: [String] = []
    /// What the screen is to tell the player, the oldest first; each is taken off once shown
    public private(set) var notices: [PackageNotice] = []

    public init(engine: any IEngine, finished: @escaping (String) -> Void = { _ in }) {
        self.engine = engine
        self.finished = finished
    }

    /// Lists the packages again; false when the engine refused
    @discardableResult
    public func ask() -> Bool {
        do throws(EngineRefusal) {
            packages = try engine.packages()
            return true
        } catch {
            tell(.refused(request: "packages", reason: error.reason))
            return false
        }
    }

    /// Installs the package file at path, which the engine must be able to read; false when the engine refused
    @discardableResult
    public func install(_ path: String) -> Bool {
        // Before the call, as its answer can come within it
        installing.append(path)
        do throws(EngineRefusal) {
            try engine.installPackage(path)
            return true
        } catch {
            if let at = installing.lastIndex(of: path) { installing.remove(at: at) }
            tell(.refused(request: "installPackage", reason: error.reason))
            finished(path)
            return false
        }
    }

    /// Installs the package at url as desktop does one dropped on it: Mudlet's own Lua installPackage() downloads it
    /// and tells the console how it went, and packagesChanged follows if it installed
    public func installFrom(_ url: String) {
        engine.runLua("installPackage(\(Self.luaString(url)))")
    }

    /// Installs the package file at path in place of the installed package name, as desktop's Package Manager updates
    /// one from the repository: name is removed first, and path installed only once the engine has removed it
    @discardableResult
    public func replace(_ name: String, path: String) -> Bool {
        guard uninstall(name) else {
            finished(path)
            return false
        }
        return install(path)
    }

    /// Removes the package name, and lists them again; false when the engine refused
    @discardableResult
    public func uninstall(_ name: String) -> Bool {
        do throws(EngineRefusal) {
            try engine.uninstallPackage(name)
        } catch {
            tell(.refused(request: "uninstallPackage", reason: error.reason))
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

    /// IFrontend.packagesChanged: a script, an install or the profile's default packages changed them, asked again
    /// once the list has been shown
    public func onChanged() {
        if packages != nil { ask() }
    }

    /// IFrontend.packageInstalled, the answer to an install
    public func onInstalled(_ path: String, result: PackageInstallResult, error: String) {
        guard let at = installing.firstIndex(of: path) else { return }
        installing.remove(at: at)
        finished(path)
        let file = path.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? path
        tell(.installed(file: file, result: result, error: error))
    }

    /// text as a Lua long string, its level past any closing bracket it holds
    public static func luaString(_ text: String) -> String {
        var level = ""
        while text.contains("]\(level)]") { level += "=" }
        return "[\(level)[\(text)]\(level)]"
    }
}
