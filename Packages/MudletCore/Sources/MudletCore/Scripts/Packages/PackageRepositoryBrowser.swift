import Foundation
import Observation

/// Where a package of the repository stands against the profile's packages
public enum RepositoryState: Sendable, Hashable {
    /// Not installed, or a package of its name by another author is, which installing it replaces, as on desktop
    case available
    /// Installed, at the repository's version or a later one
    case installed
    /// Installed, and the repository has a newer version
    case update
}

/// How far the repository's index has come
public enum IndexState: Sendable, Hashable { case unread, loading, ready, unavailable }

/// Mudlet's package repository for one profile, as desktop's Package Manager shows it in its Explore and Updates views
/// (Android's PackageRepositoryClient): the index kept in the profile's folder, read each time the package manager
/// opens and downloaded when there is none to show, or on refresh; the icons, as decode makes them; and installs,
/// each downloaded into a folder of its own in downloads and handed to packages, which removes an installed package of
/// the same name first. Files and the network are used off the main thread; what they give comes back to it.
@MainActor @Observable
public final class PackageRepositoryBrowser<Icon: Sendable> {
    private let indexFile: URL?
    private let downloads: URL
    private let packages: PackageManager
    private let fetch: RepositoryFetch
    private let decode: @Sendable (Data) -> Icon?
    /// How the kept index is read, which the tests hold back to order it against a download
    @ObservationIgnored var readIndex: @Sendable (URL) async -> [RepositoryPackage]? = { file in
        await Task.detached { (try? Data(contentsOf: file)).flatMap(PackageRepository.parse) }.value
    }

    /// The index's packages in desktop's order, by name; nil until one is read or downloaded
    public private(set) var index: [RepositoryPackage]?
    public private(set) var state = IndexState.unread
    /// Whether the index is being downloaded
    public private(set) var refreshing = false
    /// The packages being downloaded to install, by name
    public private(set) var downloading: [String] = []
    /// The icons downloaded so far, by package name
    public private(set) var icons: [String: Icon] = [:]

    private var reading = false
    // How many downloaded indexes have been shown
    private var refreshes = 0
    // The file each package downloaded was handed to packages in, by name
    private var handed: [String: String] = [:]
    private var iconsAsked: Set<String> = []
    private var byName: [String: RepositoryPackage] = [:]

    /// profileFolder is where desktop and mpkg keep the profile's index, nil with no profile; downloads a folder the
    /// engine can read, in which each download gets a folder of its own. fetch is how the repository is reached, which
    /// tests replace so that they never reach it.
    public init(
        profileFolder: URL?, downloads: URL, packages: PackageManager, fetch: @escaping RepositoryFetch = PackageRepository.https,
        decode: @escaping @Sendable (Data) -> Icon?
    ) {
        indexFile = profileFolder.map { PackageRepository.indexFile(profileFolder: $0) }
        self.downloads = downloads
        self.packages = packages
        self.fetch = fetch
        self.decode = decode
    }

    /// Whether the package name is being downloaded, or installed from its download
    public func busy(_ name: String) -> Bool {
        downloading.contains(name) || handed[name].map(packages.installing.contains) == true
    }

    /// The index's package name, or nil
    public func entry(_ name: String) -> RepositoryPackage? { byName[name] }

    /// Reads the index kept in the profile's folder, as desktop does each time its Package Manager opens, so that what
    /// mpkg downloaded since shows; downloads it if there is none or it cannot be read, and nothing is shown yet
    public func open() async {
        if reading || refreshing { return }
        guard let indexFile else {
            state = .unavailable
            return
        }
        reading = true
        if index == nil { state = .loading }
        let since = refreshes
        let read = await readIndex(indexFile)
        reading = false
        // A refresh finished while it was read, with what replaced it
        if refreshes != since { return }
        if let read {
            show(read)
        } else if index == nil {
            // Not told: the views say the repository is not available, and Installed needs none of it
            await refresh(tell: false)
        }
    }

    /// Downloads the index into the profile's folder and shows it; on a failure the one shown stays, and packages
    /// tells of it when tell
    public func refresh(tell: Bool = true) async {
        if refreshing { return }
        guard let indexFile else {
            state = .unavailable
            return
        }
        refreshing = true
        if index == nil { state = .loading }
        let fetch = self.fetch
        let downloaded = await Task.detached { () -> [RepositoryPackage]? in
            let request = RepositoryRequest(
                url: PackageRepository.indexURL, timeout: PackageRepository.indexTimeout,
                maxBytes: PackageRepository.maxIndexBytes)
            guard let data = try? await fetch(request), let parsed = PackageRepository.parse(data) else { return nil }
            // Shown even if it cannot be kept: what the player sees is then newer than what mpkg reads, never older
            try? PackageRepository.save(data, to: indexFile)
            return parsed
        }.value
        refreshing = false
        if let downloaded {
            refreshes += 1
            show(downloaded)
        } else {
            if index == nil { state = .unavailable }
            if tell { packages.tell(.indexFailed(cached: index != nil)) }
        }
    }

    private func show(_ list: [RepositoryPackage]) {
        // The last of a name, as desktop's lookup keeps it; listed once, as a name is a row's key
        byName = Dictionary(list.map { ($0.name, $0) }, uniquingKeysWith: { $1 })
        index = byName.values.sorted { PackageRepository.ordered($0.name, $1.name) }
        state = .ready
        // An icon that failed is tried again with the new index
        iconsAsked.formIntersection(icons.keys)
    }

    /// Where entry stands against installed, the profile's packages as the engine last listed them
    public func standing(_ entry: RepositoryPackage, installed: [PackageInfo]?) -> RepositoryState {
        guard let mine = installed?.first(where: { PackageRepository.matches($0, entry) }) else { return .available }
        return PackageRepository.hasUpdate(mine, entry) ? .update : .installed
    }

    /// The packages of installed the index has a newer version of: desktop's Updates view, in its order
    public func updates(_ installed: [PackageInfo]?) -> [PackageInfo] {
        (installed ?? [])
            .filter { mine in entry(mine.name).map { PackageRepository.hasUpdate(mine, $0) } == true }
            .sorted { PackageRepository.ordered($0.name, $1.name) }
    }

    /// Downloads the package name and installs it, as desktop's Install and Update do: an installed package of that
    /// name is removed first. A name the index has no file for is told, and the index downloaded again, as desktop
    /// does.
    public func install(_ name: String) async {
        if busy(name) { return }
        guard let entry = entry(name), let url = PackageRepository.fileURL(entry),
            let fileName = PackageRepository.fileName(entry)
        else {
            packages.tell(.notInRepository(name: name))
            await refresh()
            return
        }
        downloading.append(name)
        let folder = downloads.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = folder.appendingPathComponent(fileName)
        let fetch = self.fetch
        let saved = await Task.detached { () -> Bool in
            do {
                let data = try await fetch(
                    RepositoryRequest(
                        url: url, timeout: PackageRepository.packageTimeout, maxBytes: PackageRepository.maxPackageBytes))
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: file)
                return true
            } catch {
                try? FileManager.default.removeItem(at: folder)
                return false
            }
        }.value
        downloading.removeAll { $0 == name }
        guard saved else {
            packages.tell(.downloadFailed(name: name))
            return
        }
        handed[name] = file.path
        packages.engine.whenFree("install \(name)") { [packages] in
            if packages.packages?.contains(where: { $0.name == name }) == true {
                packages.replace(name, with: file.path)
            } else {
                packages.install(file.path)
            }
        }
    }

    /// Downloads the icon of the package name, once, when a row shows it
    public func iconShown(_ name: String) async {
        if icons[name] != nil || !iconsAsked.insert(name).inserted { return }
        guard let url = entry(name).flatMap(PackageRepository.iconURL) else { return }
        let fetch = self.fetch
        let decode = self.decode
        let icon = await Task.detached { () -> Icon? in
            let request = RepositoryRequest(
                url: url, timeout: PackageRepository.iconTimeout, maxBytes: PackageRepository.maxIconBytes)
            return (try? await fetch(request)).flatMap(decode)
        }.value
        if let icon { icons[name] = icon }
    }
}

extension PackageRepository {
    /// Removes the folder of its own a package downloaded to path was given in downloads, once the engine is done with
    /// it (PackageManager's finished); a file anywhere else is left alone
    public static func removeDownload(_ path: String, in downloads: URL) {
        let folder = URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL
        guard folder.deletingLastPathComponent().path == downloads.standardizedFileURL.path else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}
