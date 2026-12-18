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

/// Mudlet's package repository for one profile, as desktop's Package Manager shows it (Android's
/// PackageRepositoryClient): the index kept in the profile's folder (indexFile), read each time the package manager
/// opens and downloaded when there is none to show, or on refresh; the icons, decoded by decode; and installs, each
/// downloaded into a folder of its own in downloads and handed to packages, which removes an installed package of the
/// same name first. Files and the network are used off the main actor, through read and fetch; each call that starts
/// such work returns its task, which the app need not wait for. Nothing of an answer is logged; log hears only why a
/// step failed.
@MainActor @Observable
public final class PackageRepositoryClient<Icon: Sendable> {
    private let indexFile: () -> URL?
    private let downloads: () -> URL
    private let packages: PackagesClient
    private let fetch: any RepositoryFetch
    private let decode: @Sendable (Data) -> Icon?
    private let read: @Sendable (URL) async throws -> Data?
    private let log: (String) -> Void

    /// The index's packages in desktop's order, by name; nil until one is read or downloaded
    public private(set) var index: [RepositoryPackage]?
    public private(set) var state = IndexState.unread
    /// Whether the index is being downloaded
    public private(set) var refreshing = false
    /// The packages being downloaded to install, by name
    public private(set) var downloading: [String] = []
    /// The icons downloaded so far, by package name
    public private(set) var icons: [String: Icon] = [:]

    // The file each package downloaded was handed to packages in, by name
    private var handed: [String: String] = [:]
    private var byName: [String: RepositoryPackage] = [:]
    @ObservationIgnored private var reading = false
    // How many downloaded indexes have been shown
    @ObservationIgnored private var refreshes = 0
    @ObservationIgnored private var iconsAsked = Set<String>()

    public init(
        indexFile: @escaping () -> URL?, downloads: @escaping () -> URL, packages: PackagesClient,
        fetch: any RepositoryFetch, decode: @escaping @Sendable (Data) -> Icon?,
        read: @escaping @Sendable (URL) async throws -> Data? = PackageRepository.read,
        log: @escaping (String) -> Void = { _ in }
    ) {
        self.indexFile = indexFile
        self.downloads = downloads
        self.packages = packages
        self.fetch = fetch
        self.decode = decode
        self.read = read
        self.log = log
    }

    /// Whether the package name is being downloaded, or installed from its download
    public func busy(_ name: String) -> Bool {
        downloading.contains(name) || handed[name].map { packages.installing.contains($0) } == true
    }

    /// Reads the index kept in the profile's folder, as desktop does each time its Package Manager opens, so that what
    /// mpkg downloaded since shows; downloads it if there is none or it cannot be read, and nothing is shown yet
    @discardableResult
    public func open() -> Task<Void, Never>? {
        if reading || refreshing { return nil }
        guard let file = indexFile() else {
            state = .unavailable
            return nil
        }
        reading = true
        if index == nil { state = .loading }
        let since = refreshes
        return Task {
            var kept: [RepositoryPackage]?
            do {
                if let bytes = try await read(file) {
                    kept = await offMain { PackageRepository.parse(String(decoding: bytes, as: UTF8.self)) }
                }
            } catch {
                log("could not read the kept index: \(Self.kind(error))")
            }
            reading = false
            // A refresh finished while it was read, with what replaced it
            if refreshes != since { return }
            if let kept {
                show(kept)
            } else if index == nil {
                // Not said: the views say the repository is not available, and Installed needs none of it
                await refresh(tell: false)?.value
            }
        }
    }

    /// Downloads the index into the profile's folder and shows it; on a failure the one shown stays, and packages tells
    /// of it when tell
    @discardableResult
    public func refresh(tell: Bool = true) -> Task<Void, Never>? {
        if refreshing { return nil }
        guard let file = indexFile() else {
            state = .unavailable
            return nil
        }
        refreshing = true
        if index == nil { state = .loading }
        return Task {
            var downloaded: [RepositoryPackage]?
            do {
                let bytes = try await fetch.get(
                    PackageRepository.indexUrl, timeoutMs: PackageRepository.indexTimeoutMs,
                    maxBytes: PackageRepository.maxIndexBytes)
                downloaded = await offMain { PackageRepository.parse(String(decoding: bytes, as: UTF8.self)) }
                if downloaded == nil {
                    log("the download is not a package index")
                } else {
                    await keep(file, bytes)
                }
            } catch {
                log("could not download the index: \(Self.kind(error))")
            }
            refreshing = false
            if let downloaded {
                refreshes += 1
                show(downloaded)
            } else {
                if index == nil { state = .unavailable }
                if tell { packages.tell(.indexFailed(cached: index != nil)) }
            }
        }
    }

    // Shown even if it cannot be kept: what the player sees is then newer than what mpkg reads, never older
    private func keep(_ file: URL, _ bytes: Data) async {
        do {
            try await offMain { try PackageRepository.save(file, bytes) }
        } catch {
            log("could not keep the index: \(Self.kind(error))")
        }
    }

    private func show(_ list: [RepositoryPackage]) {
        // The last of a name, as desktop's lookup keeps it; listed once, as a name is a row's key
        var byName: [String: RepositoryPackage] = [:]
        for entry in list { byName[entry.name] = entry }
        self.byName = byName
        index = byName.values.sorted { PackageRepository.order($0.name, $1.name) }
        state = .ready
        // An icon that failed is tried again with the new index
        iconsAsked.formIntersection(icons.keys)
    }

    /// The index's package name, or nil
    public func entry(_ name: String) -> RepositoryPackage? { byName[name] }

    /// Where entry stands against installed, the profile's packages as the engine last listed them
    public func standing(_ entry: RepositoryPackage, _ installed: [PackageInfo]?) -> RepositoryState {
        guard let mine = installed?.first(where: { PackageRepository.matches($0, entry) }) else { return .available }
        return PackageRepository.hasUpdate(mine, entry) ? .update : .installed
    }

    /// The packages of installed the index has a newer version of: desktop's Updates view, in its order
    public func updates(_ installed: [PackageInfo]?) -> [PackageInfo] {
        (installed ?? []).filter { mine in entry(mine.name).map { PackageRepository.hasUpdate(mine, $0) } == true }
            .sorted { PackageRepository.order($0.name, $1.name) }
    }

    /// Downloads the package name and installs it, as desktop's Install and Update do: an installed package of that
    /// name is removed first. A name the index has no file for is said, and the index downloaded again, as desktop
    /// does.
    @discardableResult
    public func install(_ name: String) -> Task<Void, Never>? {
        if busy(name) { return nil }
        guard let entry = entry(name), let url = PackageRepository.fileUrl(entry),
            let fileName = PackageRepository.fileName(entry)
        else {
            packages.tell(.notInRepository(name: name))
            return refresh()
        }
        downloading.append(name)
        let folder = downloads().appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent(fileName)
        return Task {
            var saved = false
            do {
                let bytes = try await fetch.get(
                    url, timeoutMs: PackageRepository.packageTimeoutMs, maxBytes: PackageRepository.maxPackageBytes)
                try await offMain {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try bytes.write(to: file)
                }
                saved = true
            } catch {
                log("could not download a package: \(Self.kind(error))")
                await offMain { try? FileManager.default.removeItem(at: folder) }
            }
            if let at = downloading.firstIndex(of: name) { downloading.remove(at: at) }
            guard saved else {
                packages.tell(.downloadFailed(name: name))
                return
            }
            handed[name] = file.path
            if packages.packages?.contains(where: { $0.name == name }) == true {
                packages.replace(name, path: file.path)
            } else {
                packages.install(file.path)
            }
        }
    }

    /// Downloads the icon of the package name, once, when a row shows it
    @discardableResult
    public func iconShown(_ name: String) -> Task<Void, Never>? {
        if icons[name] != nil || !iconsAsked.insert(name).inserted { return nil }
        guard let url = entry(name).flatMap(PackageRepository.iconUrl) else { return nil }
        let decode = decode
        return Task {
            do {
                let bytes = try await fetch.get(
                    url, timeoutMs: PackageRepository.iconTimeoutMs, maxBytes: PackageRepository.maxIconBytes)
                if let icon = await offMain({ decode(bytes) }) { icons[name] = icon }
            } catch {
                log("could not download an icon: \(Self.kind(error))")
            }
        }
    }

    private static func kind(_ error: any Error) -> String { String(describing: type(of: error)) }
}

// A nonisolated async function runs on the global concurrent executor, not on the main actor that awaits it
private func offMain<T: Sendable>(_ work: @Sendable () throws -> T) async rethrows -> T {
    try work()
}
