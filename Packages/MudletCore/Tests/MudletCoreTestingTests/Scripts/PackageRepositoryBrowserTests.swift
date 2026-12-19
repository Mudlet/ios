import Foundation
import MudletCoreTesting
import Testing

@testable import MudletCore

// What the package manager makes of the repository, against a fetch and an engine faked here, never GitHub: Android's
// PackageRepositoryClientTest
@MainActor @Suite final class PackageRepositoryBrowserTests {
    /// Holds back what waits on it until go, for a test to order work that would otherwise race
    @MainActor final class Hold {
        var holding = false
        private(set) var waits = 0
        private var released: CheckedContinuation<Void, Never>?
        private var started: CheckedContinuation<Void, Never>?

        func wait() async {
            guard holding else { return }
            waits += 1
            started?.resume()
            started = nil
            await withCheckedContinuation { released = $0 }
        }

        func untilWaiting() async {
            if released != nil { return }
            await withCheckedContinuation { started = $0 }
        }

        func go() {
            holding = false
            released?.resume()
            released = nil
        }
    }

    /// The repository as these tests have it: the answer to each address, and the addresses asked, in order
    @MainActor final class Network {
        var answers: [URL: Data] = [:]
        private(set) var asked: [URL] = []
        let hold = Hold()

        func answer(_ request: RepositoryRequest) async throws -> Data {
            asked.append(request.url)
            await hold.wait()
            guard let data = answers[request.url] else { throw URLError(.notConnectedToInternet) }
            if data.count > request.maxBytes { throw RepositoryFetchError.tooLarge }
            return data
        }
    }

    let root = FileManager.default.temporaryDirectory.appendingPathComponent("PackageRepositoryBrowserTests-\(UUID())")
    let profile: URL
    let downloads: URL
    let indexFile: URL
    let engine = FakeEngine()
    let frontend = RecordingFrontend()
    let network = Network()
    let reads = Hold()
    let packages: PackageManager
    let repository: PackageRepositoryBrowser<String>

    init() throws {
        profile = root.appendingPathComponent("profile")
        downloads = root.appendingPathComponent("downloads")
        indexFile = profile.appendingPathComponent(PackageRepository.indexFileName)
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        engine.frontend = frontend
        let downloads = downloads
        packages = PackageManager(engine: engine) { PackageRepository.removeDownload($0, in: downloads) }
        repository = Self.browser(profile, downloads, packages, network)
        let read = repository.readIndex
        let reads = reads
        // After the read, so that what it read can be older than what a download then keeps
        repository.readIndex = { file in
            let index = await read(file)
            await reads.wait()
            return index
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private static func browser(_ profile: URL?, _ downloads: URL, _ packages: PackageManager, _ network: Network) -> PackageRepositoryBrowser<String> {
        PackageRepositoryBrowser(
            profileFolder: profile, downloads: downloads, packages: packages,
            fetch: { try await network.answer($0) },
            decode: { data in String(decoding: data, as: UTF8.self).hasPrefix("PNG") ? String(decoding: data, as: UTF8.self) : nil })
    }

    private func entry(_ name: String, version: String = "1.3", author: String = "Mudlet", file: String? = nil, icon: String = "") -> String {
        #"{"mpackage": "\#(name)", "title": "", "author": "\#(author)", "version": "\#(version)", "description": "", "filename": "\#(file ?? name + ".mpackage")", "icon": "\#(icon)"}"#
    }

    private func index(_ entries: String...) -> String { #"{"packages": [\#(entries.joined(separator: ", "))]}"# }

    private func keep(_ text: String) throws { try Data(text.utf8).write(to: indexFile) }

    private func kept() throws -> String { String(decoding: try Data(contentsOf: indexFile), as: UTF8.self) }

    private func mine(_ name: String, _ version: String, author: String = "Mudlet") -> PackageInfo {
        PackageInfo(name: name, title: name, author: author, version: version)
    }

    private var names: [String]? { repository.index?.map(\.name) }

    // Passes on what the engine told its frontend, as the app's IFrontend does
    private func deliver() {
        for event in frontend.events {
            switch event {
            case .packagesChanged: packages.packagesChanged()
            case .packageInstalled(let path, let result, let error): packages.packageInstalled(path, result: result, error: error)
            default: break
            }
        }
        frontend.removeAll()
    }

    @Test func theKeptIndexIsReadWithoutADownload() async throws {
        try keep(index(entry("zmud"), entry("Beta"), entry("alpha")))
        await repository.open()
        #expect(repository.state == .ready)
        #expect(names == ["alpha", "Beta", "zmud"], "in desktop's order")
        #expect(network.asked.isEmpty)
    }

    @Test func whatMpkgKeptSinceIsReadOnTheNextOpen() async throws {
        try keep(index(entry("old")))
        reads.holding = true
        let opening = Task { await repository.open() }
        await reads.untilWaiting()
        #expect(repository.state == .loading)
        await repository.open()
        #expect(reads.waits == 1, "read once at a time")
        reads.go()
        await opening.value

        try keep(index(entry("old"), entry("new")))
        await repository.open()
        #expect(names == ["new", "old"])
        #expect(network.asked.isEmpty)

        try FileManager.default.removeItem(at: indexFile)
        await repository.open()
        #expect(names == ["new", "old"], "the one shown stays")
        #expect(network.asked.isEmpty, "and is not downloaded unasked")
    }

    @Test func aNameTheIndexGivesTwiceIsItsLast() async throws {
        try keep(index(entry("generic_mapper", version: "1.0"), entry("other"), entry("generic_mapper", version: "2.0")))
        await repository.open()
        #expect(repository.index?.map { [$0.name, $0.version] } == [["generic_mapper", "2.0"], ["other", "1.3"]])
        #expect(repository.entry("generic_mapper")?.version == "2.0")
    }

    @Test func withNoKeptIndexItIsDownloadedAndKeptForMpkg() async throws {
        let text = index(entry("generic_mapper"))
        network.answers[PackageRepository.indexURL] = Data(text.utf8)
        await repository.open()
        #expect(network.asked == [PackageRepository.indexURL])
        #expect(names == ["generic_mapper"])
        #expect(try kept() == text, "the very bytes downloaded")
        #expect(!repository.refreshing)
    }

    @Test func anUnreadableKeptIndexIsDownloadedAgain() async throws {
        try keep("{ cut short")
        network.answers[PackageRepository.indexURL] = Data(index(entry("generic_mapper")).utf8)
        await repository.open()
        #expect(names == ["generic_mapper"])
    }

    @Test func aPageThatIsNotAnIndexNeitherReplacesTheKeptOneNorIsShown() async throws {
        let text = index(entry("generic_mapper"))
        try keep(text)
        await repository.open()
        network.answers[PackageRepository.indexURL] = Data("<html>Sign in to the Wi-Fi</html>".utf8)
        network.hold.holding = true
        let refreshing = Task { await repository.refresh() }
        await network.hold.untilWaiting()
        #expect(repository.refreshing)
        network.hold.go()
        await refreshing.value
        #expect(try kept() == text)
        #expect(names == ["generic_mapper"])
        #expect(repository.state == .ready)
        #expect(packages.notices == [.indexFailed(cached: true)])
    }

    @Test func offlineWithNothingKeptTheRepositoryIsUnavailable() async throws {
        await repository.open()
        #expect(repository.index == nil)
        #expect(repository.state == .unavailable)
        #expect(!FileManager.default.fileExists(atPath: indexFile.path))
        #expect(packages.notices.isEmpty, "the views say so, unasked")

        await repository.open()
        #expect(network.asked == [PackageRepository.indexURL, PackageRepository.indexURL], "tried again on the next open")
        #expect(packages.notices.isEmpty)

        await repository.refresh()
        #expect(packages.notices == [.indexFailed(cached: false)], "a Refresh is answered")

        network.answers[PackageRepository.indexURL] = Data(index(entry("generic_mapper")).utf8)
        await repository.refresh()
        #expect(repository.state == .ready)
    }

    @Test func aRefreshThatFinishesFirstIsNotUndoneByTheOlderRead() async throws {
        try keep(index(entry("old")))
        network.answers[PackageRepository.indexURL] = Data(index(entry("new")).utf8)
        reads.holding = true
        let opening = Task { await repository.open() }
        // The read has read the old file before the download replaces it, but its answer comes last
        await reads.untilWaiting()
        await repository.refresh()
        reads.go()
        await opening.value
        #expect(names == ["new"])
        #expect(try kept() == index(entry("new")))
    }

    @Test func withNoProfileThereIsNothingToReadOrKeep() async {
        let repository = Self.browser(nil, downloads, packages, network)
        await repository.open()
        await repository.refresh()
        #expect(network.asked.isEmpty)
        #expect(repository.state == .unavailable)
    }

    @Test func eachPackageStandsAsDesktopShowsIt() async throws {
        try keep(
            index(
                entry("generic_mapper", version: "1.3"), entry("current", version: "2.0"), entry("theirs", version: "5"),
                entry("fresh")))
        await repository.open()
        let installed = [mine("generic_mapper", "1.2"), mine("current", "2.0"), mine("theirs", "1", author: "someone")]
        #expect(repository.standing(repository.entry("generic_mapper")!, installed: installed) == .update)
        #expect(repository.standing(repository.entry("current")!, installed: installed) == .installed)
        #expect(repository.standing(repository.entry("theirs")!, installed: installed) == .available, "another author's, of the same name")
        #expect(repository.standing(repository.entry("fresh")!, installed: installed) == .available)
        #expect(repository.standing(repository.entry("fresh")!, installed: nil) == .available)
        #expect(repository.updates(installed) == [mine("generic_mapper", "1.2")])
        #expect(repository.updates(nil) == [])
    }

    @Test func anInstallDownloadsIntoAFolderOfItsOwnAndHandsTheFileToTheEngine() async throws {
        try keep(index(entry("generic_mapper")))
        await repository.open()
        let url = PackageRepository.fileURL(repository.entry("generic_mapper")!)!
        network.answers[url] = Data("PK package".utf8)
        engine.packageStore.files["generic_mapper.mpackage"] = mine("generic_mapper", "1.3")
        packages.ask()

        network.hold.holding = true
        let installing = Task { await repository.install("generic_mapper") }
        await network.hold.untilWaiting()
        #expect(repository.downloading == ["generic_mapper"])
        await repository.install("generic_mapper")
        network.hold.go()
        await installing.value
        #expect(network.asked == [url], "downloaded once")
        #expect(repository.downloading.isEmpty)
        #expect(engine.packageStore.installed == [mine("generic_mapper", "1.3")])
        let path = try #require(packages.installing.first)
        let file = URL(fileURLWithPath: path)
        #expect(file.lastPathComponent == "generic_mapper.mpackage")
        #expect(file.deletingLastPathComponent().deletingLastPathComponent().path == downloads.path)
        #expect(try Data(contentsOf: file) == Data("PK package".utf8))

        #expect(repository.busy("generic_mapper"), "busy until the engine answers")
        await repository.install("generic_mapper")
        #expect(network.asked == [url], "not downloaded again while it installs")
        deliver()
        #expect(!repository.busy("generic_mapper"))
        #expect(packages.notices == [.installed(file: "generic_mapper.mpackage", result: .installed, error: "")])
        #expect(try FileManager.default.contentsOfDirectory(atPath: downloads.path).isEmpty, "its folder goes then")
    }

    @Test func anUpdateRemovesTheInstalledPackageFirst() async throws {
        try keep(index(entry("generic_mapper", version: "1.3")))
        await repository.open()
        network.answers[PackageRepository.fileURL(repository.entry("generic_mapper")!)!] = Data("PK package".utf8)
        engine.packageStore.put(mine("generic_mapper", "1.2"))
        engine.packageStore.files["generic_mapper.mpackage"] = mine("generic_mapper", "1.3")
        packages.ask()

        await repository.install("generic_mapper")
        deliver()
        #expect(engine.packageStore.installed == [mine("generic_mapper", "1.3")])
        #expect(packages.notices == [.installed(file: "generic_mapper.mpackage", result: .installed, error: "")])
        #expect(packages.packages == [mine("generic_mapper", "1.3")])
    }

    @Test func aFailedDownloadIsToldAndLeavesNothingBehind() async throws {
        try keep(index(entry("generic_mapper")))
        await repository.open()
        packages.ask()
        await repository.install("generic_mapper")
        #expect(packages.installing.isEmpty)
        #expect(repository.downloading.isEmpty)
        #expect(packages.notices == [.downloadFailed(name: "generic_mapper")])
        #expect(try FileManager.default.contentsOfDirectory(atPath: downloads.path).isEmpty)
    }

    @Test func aPickedFileIsCopiedIntoAFolderOfItsOwnAndAFailedCopyLeavesNoFolder() throws {
        let picked = root.appendingPathComponent("picked/notes.xml")
        try FileManager.default.createDirectory(at: picked.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("<xml/>".utf8).write(to: picked)
        let copy = try PackageRepository.copyIn(picked, to: downloads)
        #expect(copy.lastPathComponent == "notes.xml")
        #expect(copy.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == downloads.standardizedFileURL.path)
        #expect(try Data(contentsOf: copy) == Data("<xml/>".utf8))
        try FileManager.default.removeItem(at: copy.deletingLastPathComponent())

        #expect(throws: (any Error).self) {
            try PackageRepository.copyIn(root.appendingPathComponent("picked/gone.mpackage"), to: downloads)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: downloads.path).isEmpty)
    }

    @Test func aPackageWithNoFileIsNotInTheRepositoryAndTheIndexIsDownloadedAgain() async throws {
        try keep(index(entry("generic_mapper", file: "")))
        await repository.open()
        network.answers[PackageRepository.indexURL] = Data(index(entry("generic_mapper")).utf8)
        await repository.install("generic_mapper")
        #expect(packages.notices == [.notInRepository(name: "generic_mapper")])
        #expect(network.asked == [PackageRepository.indexURL])
        #expect(repository.entry("generic_mapper")?.filename == "generic_mapper.mpackage")
        #expect(packages.installing.isEmpty)
    }

    @Test func anIconIsDownloadedOnceAndAFailedOneTriedAgainWithANewIndex() async throws {
        try keep(index(entry("a", icon: "icons/a.png"), entry("b", icon: "icons/b.png"), entry("c")))
        await repository.open()
        let a = PackageRepository.iconURL(repository.entry("a")!)!
        let b = PackageRepository.iconURL(repository.entry("b")!)!
        network.answers[a] = Data("PNG a".utf8)
        network.answers[b] = Data("not an image".utf8)
        for name in ["a", "a", "b", "c"] { await repository.iconShown(name) }
        #expect(network.asked == [a, b])
        #expect(repository.icons == ["a": "PNG a"])
        await repository.iconShown("a")
        await repository.iconShown("b")
        #expect(network.asked == [a, b], "not asked again")

        network.answers[PackageRepository.indexURL] = try Data(contentsOf: indexFile)
        network.answers[b] = Data("PNG b".utf8)
        await repository.refresh()
        await repository.iconShown("a")
        await repository.iconShown("b")
        #expect(repository.icons == ["a": "PNG a", "b": "PNG b"])
    }
}
