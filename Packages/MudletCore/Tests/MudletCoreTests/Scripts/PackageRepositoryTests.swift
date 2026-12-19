import Foundation
import Testing

@testable import MudletCore

// The package repository's rules, each against what desktop's dlgPackageManager and Qt do: Android's
// PackageRepositoryTest
@Suite struct PackageRepositoryTests {
    private let mapper = RepositoryPackage(
        name: "generic_mapper", title: "Generic Mapper", author: "Mudlet", version: "1.3",
        description: "Maps as you walk", filename: "generic_mapper.mpackage", icon: "icons/generic mapper.png")

    private func installed(_ version: String, author: String = "Mudlet", name: String = "generic_mapper") -> PackageInfo {
        PackageInfo(name: name, title: "Generic Mapper", author: author, version: version)
    }

    private func with(_ change: (inout RepositoryPackage) -> Void) -> RepositoryPackage {
        var entry = mapper
        change(&entry)
        return entry
    }

    private func parse(_ text: String) -> [RepositoryPackage]? { PackageRepository.parse(Data(text.utf8)) }

    private func allowed(_ text: String) -> Bool { URL(string: text).map(PackageRepository.allowed) ?? false }

    @Test func anIndexIsAnObjectWithAPackagesArray() {
        let index = """
            {"packages": [
              {"mpackage": "generic_mapper", "title": "Generic Mapper", "author": "Mudlet", "version": "1.3",
               "description": "Maps as you walk", "filename": "generic_mapper.mpackage", "icon": "icons/generic mapper.png",
               "created": "2024-01-01", "dependencies": ""},
              {"title": "no name"},
              "not an object",
              {"mpackage": "bare", "version": 2}
            ]}
            """
        #expect(parse(index) == [mapper, RepositoryPackage(name: "bare", version: "2")])
        #expect(parse(#"{"packages": []}"#) == [])
    }

    @Test func aPageThatIsNotAnIndexIsNone() {
        #expect(parse("<html><body>Sign in</body></html>") == nil, "a captive portal's page")
        #expect(parse(#"{"message": "Not Found"}"#) == nil)
        #expect(parse(#"{"packages": "none"}"#) == nil)
        #expect(parse("[]") == nil)
        #expect(parse("") == nil)
    }

    @Test func versionsAreReadAsQVersionNumberReadsThem() {
        #expect(PackageRepository.versionNumber("1.2.3") == [1, 2, 3])
        #expect(PackageRepository.versionNumber("3.0.1-live") == [3, 0, 1])
        #expect(PackageRepository.versionNumber(" +2.x") == [2])
        #expect(PackageRepository.versionNumber("1.10.") == [1, 10])
        #expect(PackageRepository.versionNumber("v1.2") == [])
        #expect(PackageRepository.versionNumber("") == [])
        #expect(PackageRepository.versionNumber("1.2147483648") == [1], "over Int32.max ends it")
    }

    @Test func versionsCompareAsQVersionNumberComparesThem() {
        #expect(PackageRepository.newer("1.10", than: "1.2"))
        #expect(!PackageRepository.newer("1.2", than: "1.10"))
        #expect(PackageRepository.newer("1.2.1", than: "1.2"))
        #expect(!PackageRepository.newer("1.2", than: "1.2.0"), "a trailing 0 is still the longer")
        #expect(PackageRepository.newer("1.2.0", than: "1.2"))
        #expect(!PackageRepository.newer("1.2", than: "1.2"))
        #expect(!PackageRepository.newer("1.2", than: "1.2.1"))
        #expect(PackageRepository.newer("1.3", than: "1.2-beta"), "letters after the numbers count for nothing")
        #expect(!PackageRepository.newer("1.2-rc", than: "1.2-beta"))
        #expect(PackageRepository.compareVersions([], []) == 0)
        #expect(PackageRepository.compareVersions([1], [1, 0]) == -1)
        #expect(PackageRepository.compareVersions([1, 0], [1]) == 1)
    }

    @Test func anInstalledPackageIsTheRepositorysOnlyByTheSameAuthor() {
        #expect(PackageRepository.matches(installed("1.2"), mapper))
        #expect(!PackageRepository.matches(installed("1.2", author: "someone"), mapper), "anyone can make a package of that name")
        #expect(!PackageRepository.matches(installed("1.2", name: "other"), mapper))
        let noDetails = PackageInfo(name: "generic_mapper")
        #expect(!PackageRepository.matches(noDetails, with { $0.author = "" }), "no config.lua, no package info")
    }

    @Test func anUpdateIsANewerVersionOfTheSamePackage() {
        #expect(PackageRepository.hasUpdate(installed("1.2"), mapper))
        #expect(!PackageRepository.hasUpdate(installed("1.3"), mapper))
        #expect(!PackageRepository.hasUpdate(installed("1.4"), mapper))
        #expect(!PackageRepository.hasUpdate(installed("1.2", author: "someone"), mapper))
        #expect(!PackageRepository.hasUpdate(installed(""), mapper), "no version, no update")
        #expect(!PackageRepository.hasUpdate(installed("1.2"), with { $0.version = "" }))
    }

    @Test func filesAndIconsDownloadFromTheRepositoryAsDesktopAsksForThem() {
        let files = "https://github.com/Mudlet/mudlet-package-repository/raw/refs/heads/main/packages/"
        #expect(PackageRepository.fileURL(mapper)?.absoluteString == files + "generic_mapper.mpackage")
        let odd = with { $0.filename = "../x/a b+cé.mpackage" }
        #expect(PackageRepository.fileURL(odd)?.absoluteString == files + "a%20b%2Bc%C3%A9.mpackage", "only the file's name, encoded")
        #expect(PackageRepository.fileName(odd) == "a b+cé.mpackage")
        #expect(PackageRepository.fileURL(with { $0.filename = "" }) == nil)
        #expect(PackageRepository.fileURL(with { $0.filename = "packages/.." }) == nil)
        #expect(
            PackageRepository.iconURL(mapper)?.absoluteString
                == "https://github.com/Mudlet/mudlet-package-repository/raw/refs/heads/main/icons/generic%20mapper.png")
        #expect(PackageRepository.iconURL(with { $0.icon = "" }) == nil)
        #expect(PackageRepository.encode("AZaz09-._~/?#%") == "AZaz09-._~%2F%3F%23%25")
    }

    @Test func onlyHttpsToTheRepositorysHostsIsAllowed() {
        #expect(PackageRepository.allowed(PackageRepository.indexURL))
        #expect(PackageRepository.allowed(PackageRepository.fileURL(mapper)!))
        #expect(allowed("https://GitHub.com:443/x"))
        #expect(!allowed("http://raw.githubusercontent.com/x"))
        #expect(!allowed("https://example.org/x"))
        #expect(!allowed("https://github.com.example.org/x"))
        #expect(!allowed("https://user@github.com/x"))
        #expect(!allowed("https://github.com:8443/x"))
        #expect(!allowed("not a url"))
    }

    @Test func theAppsFetchRefusesAnythingElseBeforeReachingTheNetwork() async {
        let request = RepositoryRequest(url: URL(string: "http://github.com/x")!, timeout: 1, maxBytes: 1)
        await #expect(throws: RepositoryFetchError.notAllowed) { try await PackageRepository.https(request) }
    }

    @Test func theSearchFindsAnyFieldWhateverItsCase() {
        #expect(PackageRepository.found("", name: "a", title: "", description: "", author: ""))
        #expect(PackageRepository.found("MAP", name: "generic_mapper", title: "", description: "", author: ""))
        #expect(PackageRepository.found("walk", name: "x", title: "", description: "Maps as you walk", author: ""))
        #expect(PackageRepository.found("mud", name: "x", title: "", description: "", author: "Mudlet"))
        #expect(PackageRepository.found("generic m", name: "x", title: "Generic Mapper", description: "", author: ""))
        #expect(
            !PackageRepository.found(
                "combat", name: "generic_mapper", title: "Generic Mapper", description: "Maps as you walk", author: "Mudlet"))
        // A match that starts inside one that failed
        #expect(PackageRepository.found("aab", name: "aaab", title: "", description: "", author: ""))
        #expect(PackageRepository.found("ABAC", name: "ababac", title: "", description: "", author: ""))
        #expect(!PackageRepository.found("abac", name: "ababa", title: "", description: "", author: ""))
    }

    // An index of n packages, each with a title, description and author as long as the repository's
    private func index(_ n: Int) -> [RepositoryPackage] {
        (0..<n).map { i in
            let k = i * 7919 % n
            return RepositoryPackage(
                name: "package\(k)", title: "Package number \(k)", author: "Author \(k % 97)", version: "1.\(k)",
                description: "Does a thing for the game, number \(k), with triggers, aliases and a mapper of its rooms")
        }
    }

    @Test func searchingAndSortingTakeAsLongAsThePackagesAreMany() {
        // What the views do of the index, at each letter typed into the search
        let growth = timesAsLong(index(1024), index(8 * 1024)) { packages in
            for text in ["m", "mapper", "Package 12", "zzz"] {
                _ = packages.filter { package in
                    PackageRepository.found(
                        text, name: package.name, title: package.title, description: package.description,
                        author: package.author)
                }
            }
            _ = packages.sorted { PackageRepository.ordered($0.name, $1.name) }
        }
        #expect(growth < 24, "\(growth) times")
    }

    @Test func aLongSearchTakesAsLongAsItIsLong() {
        // A match tried afresh from each of a field's units would take the field's length times the search's
        func found(_ n: Int, _ last: String) -> Bool {
            PackageRepository.found(
                String(repeating: "a", count: n) + "b", name: "", title: "",
                description: String(repeating: "A", count: 2 * n) + last, author: "")
        }
        let growth = timesAsLong(512, 8 * 512) { _ = found($0, "") }
        #expect(growth < 24, "\(growth) times")
        #expect(!found(4096, ""))
        #expect(found(4096, "B"))
    }

    @Test func theOrderIsByNameWhateverItsCaseThenUpperCaseFirst() {
        #expect(["gamma", "beta", "alpha", "Beta"].sorted(by: PackageRepository.ordered) == ["alpha", "Beta", "beta", "gamma"])
    }

    @Test func caseIsMatchedOneCharacterAtATimeAsAndroidMatchesIt() {
        // Kotlin's ignoreCase maps each UTF-16 unit alone: İ is i, and ß is not ss
        #expect(PackageRepository.ordered("İa", "ib"))
        #expect(!PackageRepository.ordered("ib", "İa"))
        #expect(PackageRepository.found("istanbul", name: "İstanbul", title: "", description: "", author: ""))
        #expect(PackageRepository.found("ᾼ", name: "ᾳ", title: "", description: "", author: ""))
        #expect(!PackageRepository.found("ss", name: "straße", title: "", description: "", author: ""))
        #expect(PackageRepository.found("STRASSE", name: "STRASSE", title: "", description: "", author: ""))
    }

    @Test func aDownloadOverItsLimitFails() throws {
        var answer = CappedData(maxBytes: 10)
        try answer.append(Data(count: 6))
        try answer.append(Data(count: 4))
        #expect(answer.data.count == 10)
        #expect(throws: RepositoryFetchError.tooLarge) { try answer.append(Data(count: 1)) }
        #expect(answer.data.count == 10)
    }

    @Test func theIndexIsKeptWholeInTheProfilesFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PackageRepositoryTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let profile = folder.appendingPathComponent("Achaea")
        let file = PackageRepository.indexFile(profileFolder: profile)
        #expect(file == profile.appendingPathComponent("mpkg.packages.json"))
        try PackageRepository.save(Data("old".utf8), to: file)
        try PackageRepository.save(Data("new".utf8), to: file)
        #expect(try Data(contentsOf: file) == Data("new".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: profile.path) == ["mpkg.packages.json"], "nothing left beside it")
    }

    @Test func aDownloadsFolderGoesOnceTheEngineIsDoneWithItsFile() throws {
        let downloads = FileManager.default.temporaryDirectory.appendingPathComponent("PackageRepositoryTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: downloads) }
        let own = downloads.appendingPathComponent("1")
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        let file = own.appendingPathComponent("a.mpackage")
        try Data("PK".utf8).write(to: file)
        PackageRepository.removeDownload(downloads.appendingPathComponent("a.mpackage").path, in: downloads)
        PackageRepository.removeDownload("/elsewhere/1/a.mpackage", in: downloads)
        #expect(FileManager.default.fileExists(atPath: file.path), "not one of its downloads")
        PackageRepository.removeDownload(file.path, in: downloads)
        #expect(!FileManager.default.fileExists(atPath: own.path))
        #expect(FileManager.default.fileExists(atPath: downloads.path))
    }
}
