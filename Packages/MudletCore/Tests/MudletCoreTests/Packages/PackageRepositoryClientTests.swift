import Foundation
import Testing

@testable import MudletCore

// What the package manager makes of the repository, against a fetch and an engine caught here: never GitHub
@MainActor final class PackageRepositoryClientTests {
    final class Profile {
        var open = true
    }

    let dir: URL
    let downloads: URL
    let indexFile: URL
    let profile = Profile()
    let engine = PackageEngine()
    let packages: PackagesClient
    let fetch = CaughtFetch()
    let reads = HeldRead()
    let repository: PackageRepositoryClient<String>

    init() throws {
        dir = try temporaryDirectory("repository-client")
        downloads = dir.appendingPathComponent("downloads")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let indexFile = PackageRepository.indexFile(in: dir.appendingPathComponent("profile"))
        self.indexFile = indexFile
        packages = PackagesClient(engine: engine)
        repository = PackageRepositoryClient(
            indexFile: { [profile] in profile.open ? indexFile : nil },
            downloads: { [downloads] in downloads },
            packages: packages,
            fetch: fetch,
            decode: { bytes in
                let text = String(decoding: bytes, as: UTF8.self)
                return text.hasPrefix("PNG") ? text : nil
            },
            read: { [reads] in try await reads.read($0) })
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
    }

    func entry(_ name: String, _ version: String = "1.3", author: String = "Mudlet", file: String? = nil, icon: String = "") -> String {
        #"{"mpackage": "\#(name)", "title": "", "author": "\#(author)", "version": "\#(version)", "description": "", "filename": "\#(file ?? "\(name).mpackage")", "icon": "\#(icon)"}"#
    }

    func index(_ entries: String...) -> String { #"{"packages": ["# + entries.joined(separator: ", ") + "]}" }

    func mine(_ name: String, _ version: String, author: String = "Mudlet") -> PackageInfo {
        PackageInfo(name: name, title: name, author: author, version: version)
    }

    func keep(_ text: String) throws { try PackageRepository.save(indexFile, Data(text.utf8)) }

    func kept() throws -> String { String(decoding: try Data(contentsOf: indexFile), as: UTF8.self) }

    func names() -> [String]? { repository.index?.map(\.name) }

    func listed(_ list: [PackageInfo]) {
        engine.installed = list
        packages.ask()
    }

    /// The paths sent to installPackage
    func installs() -> [String] {
        engine.calls.compactMap { $0.hasPrefix("installPackage ") ? String($0.dropFirst("installPackage ".count)) : nil }
    }

    @Test func theKeptIndexIsReadWithoutADownload() async throws {
        try keep(index(entry("zmud"), entry("Beta"), entry("alpha")))
        let opening = repository.open()
        #expect(repository.state == .loading)
        await opening?.value
        #expect(repository.state == .ready)
        #expect(names() == ["alpha", "Beta", "zmud"], "in desktop's order")
        #expect(fetch.asked.isEmpty)
    }

    @Test func whatMpkgKeptSinceIsReadOnTheNextOpen() async throws {
        try keep(index(entry("old")))
        let opening = repository.open()
        #expect(repository.open() == nil, "read once at a time")
        await opening?.value
        try keep(index(entry("old"), entry("new")))
        await repository.open()?.value
        #expect(names() == ["new", "old"])
        #expect(fetch.asked.isEmpty)

        try FileManager.default.removeItem(at: indexFile)
        await repository.open()?.value
        #expect(names() == ["new", "old"], "the one shown stays")
        #expect(fetch.asked.isEmpty, "and is not downloaded unasked")
    }

    @Test func aNameTheIndexGivesTwiceIsItsLast() async throws {
        try keep(index(entry("generic_mapper", "1.0"), entry("other"), entry("generic_mapper", "2.0")))
        await repository.open()?.value
        #expect(repository.index?.map { "\($0.name) \($0.version)" } == ["generic_mapper 2.0", "other 1.3"])
        #expect(repository.entry("generic_mapper")?.version == "2.0")
    }

    @Test func withNoKeptIndexItIsDownloadedAndKeptForMpkg() async throws {
        let text = index(entry("generic_mapper"))
        fetch.answers[PackageRepository.indexUrl] = Data(text.utf8)
        await repository.open()?.value
        #expect(fetch.asked == [PackageRepository.indexUrl])
        #expect(names() == ["generic_mapper"])
        #expect(try kept() == text, "the very bytes downloaded")
        #expect(!repository.refreshing)
    }

    @Test func anUnreadableKeptIndexIsDownloadedAgain() async throws {
        try keep("{ cut short")
        fetch.answers[PackageRepository.indexUrl] = Data(index(entry("generic_mapper")).utf8)
        await repository.open()?.value
        #expect(names() == ["generic_mapper"])
    }

    @Test func aPageThatIsNotAnIndexNeitherReplacesTheKeptOneNorIsShown() async throws {
        let text = index(entry("generic_mapper"))
        try keep(text)
        await repository.open()?.value
        fetch.answers[PackageRepository.indexUrl] = Data("<html>Sign in to the Wi-Fi</html>".utf8)
        let refreshing = repository.refresh()
        #expect(repository.refreshing)
        await refreshing?.value
        #expect(try kept() == text)
        #expect(names() == ["generic_mapper"])
        #expect(repository.state == .ready)
        #expect(packages.notices == [.indexFailed(cached: true)])
    }

    @Test func offlineWithNothingKeptTheRepositoryIsUnavailable() async throws {
        await repository.open()?.value
        #expect(repository.index == nil)
        #expect(repository.state == .unavailable)
        #expect(!FileManager.default.fileExists(atPath: indexFile.path))
        #expect(packages.notices.isEmpty, "the views say so, unasked")

        await repository.open()?.value
        #expect(fetch.asked == [PackageRepository.indexUrl, PackageRepository.indexUrl], "tried again on the next open")
        #expect(packages.notices.isEmpty)

        await repository.refresh()?.value
        #expect(packages.notices == [.indexFailed(cached: false)], "a Refresh is answered")

        fetch.answers[PackageRepository.indexUrl] = Data(index(entry("generic_mapper")).utf8)
        await repository.refresh()?.value
        #expect(repository.state == .ready)
    }

    @Test func aRefreshThatFinishesFirstIsNotUndoneByTheOlderRead() async throws {
        try keep(index(entry("old")))
        fetch.answers[PackageRepository.indexUrl] = Data(index(entry("new")).utf8)
        // The read reads the old file before the download replaces it, but its answer reaches the main actor last
        reads.held = true
        fetch.held = true
        let opening = repository.open()
        let refreshing = repository.refresh()
        for _ in 0..<5000 where !reads.waits { try await Task.sleep(for: .milliseconds(1)) }
        #expect(reads.waits)
        fetch.release()
        await refreshing?.value
        reads.release()
        await opening?.value
        #expect(names() == ["new"])
        #expect(try kept() == index(entry("new")))
    }

    @Test func withNoProfileThereIsNothingToReadOrKeep() {
        profile.open = false
        #expect(repository.open() == nil)
        #expect(repository.refresh() == nil)
        #expect(repository.state == .unavailable)
    }

    @Test func eachPackageStandsAsDesktopShowsIt() async throws {
        try keep(index(entry("generic_mapper", "1.3"), entry("current", "2.0"), entry("theirs", "5"), entry("fresh")))
        await repository.open()?.value
        let installed = [mine("generic_mapper", "1.2"), mine("current", "2.0"), mine("theirs", "1", author: "someone")]
        #expect(repository.standing(repository.entry("generic_mapper")!, installed) == .update)
        #expect(repository.standing(repository.entry("current")!, installed) == .installed)
        #expect(repository.standing(repository.entry("theirs")!, installed) == .available, "another author's, of the same name")
        #expect(repository.standing(repository.entry("fresh")!, installed) == .available)
        #expect(repository.standing(repository.entry("fresh")!, nil) == .available)
        #expect(repository.updates(installed) == [mine("generic_mapper", "1.2")])
        #expect(repository.updates(nil) == [])
    }

    @Test func anInstallDownloadsIntoAFolderOfItsOwnAndHandsTheFileToTheEngine() async throws {
        try keep(index(entry("generic_mapper")))
        await repository.open()?.value
        let url = PackageRepository.fileUrl(repository.entry("generic_mapper")!)!
        fetch.answers[url] = Data("PK package".utf8)
        listed([])

        fetch.held = true
        let installing = repository.install("generic_mapper")
        #expect(repository.downloading == ["generic_mapper"])
        #expect(repository.install("generic_mapper") == nil)
        fetch.release()
        await installing?.value
        #expect(fetch.asked == [url], "downloaded once")
        #expect(repository.downloading.isEmpty)
        let path = try #require(installs().last)
        let file = URL(fileURLWithPath: path)
        #expect(file.lastPathComponent == "generic_mapper.mpackage")
        #expect(file.deletingLastPathComponent().deletingLastPathComponent().path == downloads.path)
        #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self) == "PK package")

        #expect(repository.busy("generic_mapper"), "busy until the engine answers")
        #expect(repository.install("generic_mapper") == nil, "not downloaded again while it installs")
        packages.onInstalled(path, result: .installed, error: "")
        #expect(!repository.busy("generic_mapper"))
    }

    @Test func anUpdateRemovesTheInstalledPackageFirst() async throws {
        try keep(index(entry("generic_mapper", "1.3")))
        await repository.open()?.value
        fetch.answers[PackageRepository.fileUrl(repository.entry("generic_mapper")!)!] = Data("PK package".utf8)
        listed([mine("generic_mapper", "1.2")])

        await repository.install("generic_mapper")?.value
        let path = try #require(installs().last)
        #expect(Array(engine.calls.suffix(3)) == ["uninstallPackage generic_mapper", "packages", "installPackage \(path)"])
        #expect(FileManager.default.fileExists(atPath: path))
    }

    @Test func aFailedDownloadIsToldAndLeavesNothingBehind() async throws {
        try keep(index(entry("generic_mapper")))
        await repository.open()?.value
        listed([])
        await repository.install("generic_mapper")?.value
        #expect(installs().isEmpty)
        #expect(repository.downloading.isEmpty)
        #expect(packages.notices == [.downloadFailed(name: "generic_mapper")])
        #expect(try FileManager.default.contentsOfDirectory(atPath: downloads.path) == [])
    }

    @Test func aPackageWithNoFileIsNotInTheRepositoryAndTheIndexIsDownloadedAgain() async throws {
        try keep(index(entry("generic_mapper", file: "")))
        await repository.open()?.value
        fetch.answers[PackageRepository.indexUrl] = Data(index(entry("generic_mapper")).utf8)
        let installing = repository.install("generic_mapper")
        #expect(packages.notices == [.notInRepository(name: "generic_mapper")])
        #expect(repository.refreshing)
        await installing?.value
        #expect(repository.entry("generic_mapper")?.filename == "generic_mapper.mpackage")
        #expect(installs().isEmpty)
    }

    @Test func anIconIsDownloadedOnceAndAFailedOneTriedAgainWithANewIndex() async throws {
        try keep(index(entry("a", icon: "icons/a.png"), entry("b", icon: "icons/b.png"), entry("c")))
        await repository.open()?.value
        let a = PackageRepository.iconUrl(repository.entry("a")!)!
        let b = PackageRepository.iconUrl(repository.entry("b")!)!
        fetch.answers[a] = Data("PNG a".utf8)
        fetch.answers[b] = Data("not an image".utf8)
        for task in ["a", "a", "b", "c"].map({ repository.iconShown($0) }) { await task?.value }
        #expect(fetch.asked == [a, b])
        #expect(repository.icons == ["a": "PNG a"])
        #expect(repository.iconShown("a") == nil)
        #expect(repository.iconShown("b") == nil, "not asked again")

        fetch.answers[PackageRepository.indexUrl] = try Data(contentsOf: indexFile)
        fetch.answers[b] = Data("PNG b".utf8)
        await repository.refresh()?.value
        await repository.iconShown("a")?.value
        await repository.iconShown("b")?.value
        #expect(repository.icons == ["a": "PNG a", "b": "PNG b"])
    }
}
