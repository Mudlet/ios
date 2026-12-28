import Foundation
import MudletCore

/// A profile's packages as FakeEngine keeps them for the package manager: installed from a file and removed as
/// THeadlessSession does, as far as the package manager tells the difference. What a file holds is given by its name,
/// as the fake reads no package.
@MainActor
public final class FakePackages {
    /// The packages in the order installed
    public private(set) var installed: [PackageInfo] = []
    /// What a package file installs, by the file's name; one not here fails as not a package
    public var files: [String: PackageInfo] = [:]
    /// Why the engine refuses each package call, while set, as with no profile running
    public var refusal: EngineRefusal?

    public init() {}

    /// Adds a package as a profile would have it installed
    public func put(_ package: PackageInfo) {
        installed.append(package)
    }

    func list() throws(EngineRefusal) -> [PackageInfo] {
        if let refusal { throw refusal }
        return installed
    }

    func install(_ path: String, frontend: (any IFrontend)?) throws(EngineRefusal) {
        if let refusal { throw refusal }
        let name = URL(fileURLWithPath: path).lastPathComponent
        guard let package = files[name] else {
            frontend?.packageInstalled(path, result: .failed, error: "\(name) is not a package")
            return
        }
        if installed.contains(where: { $0.name == package.name }) {
            frontend?.packageInstalled(
                path, result: .alreadyInstalled,
                error: "The package \"\(path)\" was not installed, as \"\(package.name)\" is already installed.")
            return
        }
        installed.append(package)
        frontend?.packagesChanged()
        frontend?.packageInstalled(path, result: .installed, error: "")
    }

    func uninstall(_ name: String, frontend: (any IFrontend)?) throws(EngineRefusal) {
        if let refusal { throw refusal }
        guard installed.contains(where: { $0.name == name }) else { throw EngineRefusal("\(name) is not installed") }
        installed.removeAll { $0.name == name }
        frontend?.packagesChanged()
    }
}
