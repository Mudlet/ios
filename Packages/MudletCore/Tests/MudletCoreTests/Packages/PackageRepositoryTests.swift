import Foundation
import Testing

@testable import MudletCore

// The package repository's rules, each against what desktop's dlgPackageManager and Qt do
final class PackageRepositoryTests {
    let dir: URL

    init() throws {
        dir = try temporaryDirectory("repository")
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
    }

    let mapper = RepositoryPackage(
        name: "generic_mapper", title: "Generic Mapper", author: "Mudlet", version: "1.3", description: "Maps as you walk",
        filename: "generic_mapper.mpackage", icon: "icons/generic mapper.png")

    func installed(_ version: String, author: String = "Mudlet", name: String = "generic_mapper") -> PackageInfo {
        PackageInfo(name: name, title: "Generic Mapper", author: author, version: version)
    }

    func with(_ change: (inout RepositoryPackage) -> Void) -> RepositoryPackage {
        var entry = mapper
        change(&entry)
        return entry
    }

    @Test func anIndexIsAnObjectWithAPackagesArray() {
        let index = """
            {"packages": [
              {"mpackage": "generic_mapper", "title": "Generic Mapper", "author": "Mudlet", "version": "1.3",
               "description": "Maps as you walk", "filename": "generic_mapper.mpackage", "icon": "icons/generic mapper.png",
               "created": "2024-01-01", "dependencies": ""},
              {"title": "no name"},
              "not an object",
              {"mpackage": "bare"}
            ]}
            """
        #expect(PackageRepository.parse(index) == [mapper, RepositoryPackage(name: "bare")])
        #expect(PackageRepository.parse(#"{"packages": []}"#) == [])
    }

    @Test func aPageThatIsNotAnIndexIsNone() {
        #expect(PackageRepository.parse("<html><body>Sign in</body></html>") == nil, "a captive portal's page")
        #expect(PackageRepository.parse(#"{"message": "Not Found"}"#) == nil)
        #expect(PackageRepository.parse(#"{"packages": "none"}"#) == nil)
        #expect(PackageRepository.parse("[]") == nil)
        #expect(PackageRepository.parse("") == nil)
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
        #expect(PackageRepository.newer("1.2", "1.10"))
        #expect(!PackageRepository.newer("1.10", "1.2"))
        #expect(PackageRepository.newer("1.2", "1.2.1"))
        #expect(!PackageRepository.newer("1.2.0", "1.2"), "a trailing 0 is still the longer")
        #expect(PackageRepository.newer("1.2", "1.2.0"))
        #expect(!PackageRepository.newer("1.2", "1.2"))
        #expect(!PackageRepository.newer("1.2.1", "1.2"))
        #expect(PackageRepository.newer("1.2-beta", "1.3"), "letters after the numbers count for nothing")
        #expect(!PackageRepository.newer("1.2-beta", "1.2-rc"))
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
        #expect(
            PackageRepository.fileUrl(mapper)
                == "https://github.com/Mudlet/mudlet-package-repository/raw/refs/heads/main/packages/generic_mapper.mpackage")
        #expect(
            PackageRepository.fileUrl(with { $0.filename = "../x/a b+cé.mpackage" })
                == "https://github.com/Mudlet/mudlet-package-repository/raw/refs/heads/main/packages/a%20b%2Bc%C3%A9.mpackage",
            "only the file's name, encoded")
        #expect(PackageRepository.fileName(with { $0.filename = "../x/a b+cé.mpackage" }) == "a b+cé.mpackage")
        #expect(PackageRepository.fileUrl(with { $0.filename = "" }) == nil)
        #expect(PackageRepository.fileUrl(with { $0.filename = "packages/.." }) == nil)
        #expect(
            PackageRepository.iconUrl(mapper)
                == "https://github.com/Mudlet/mudlet-package-repository/raw/refs/heads/main/icons/generic%20mapper.png")
        #expect(PackageRepository.iconUrl(with { $0.icon = "" }) == nil)
        #expect(PackageRepository.encode("AZaz09-._~/?#%") == "AZaz09-._~%2F%3F%23%25")
    }

    @Test func onlyHttpsToTheRepositorysHostsIsAllowed() {
        #expect(PackageRepository.allowed(PackageRepository.indexUrl))
        #expect(PackageRepository.allowed(PackageRepository.fileUrl(mapper)!))
        #expect(PackageRepository.allowed("https://GitHub.com:443/x"))
        #expect(!PackageRepository.allowed("http://raw.githubusercontent.com/x"))
        #expect(!PackageRepository.allowed("https://example.org/x"))
        #expect(!PackageRepository.allowed("https://github.com.example.org/x"))
        #expect(!PackageRepository.allowed("https://user@github.com/x"))
        #expect(!PackageRepository.allowed("https://github.com:8443/x"))
        #expect(!PackageRepository.allowed("not a url"))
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
    }

    @Test func theOrderIsByNameWhateverItsCaseThenUpperCaseFirst() {
        #expect(["gamma", "beta", "alpha", "Beta"].sorted(by: PackageRepository.order) == ["alpha", "Beta", "beta", "gamma"])
    }

    @Test func aDownloadOverItsLimitFails() async throws {
        #expect(try await PackageRepository.copyAtMost(bytes(10), maxBytes: 10).count == 10)
        await #expect(throws: RepositoryFetchError.self) {
            try await PackageRepository.copyAtMost(self.bytes(11), maxBytes: 10)
        }
    }

    private func bytes(_ count: Int) -> AsyncStream<UInt8> {
        AsyncStream { stream in
            for _ in 0..<count { stream.yield(0) }
            stream.finish()
        }
    }

    @Test func theIndexIsKeptWholeInTheProfilesFolder() throws {
        let file = PackageRepository.indexFile(in: dir.appendingPathComponent("Achaea"))
        #expect(file.lastPathComponent == "mpkg.packages.json")
        try PackageRepository.save(file, Data("old".utf8))
        try PackageRepository.save(file, Data("new".utf8))
        #expect(try Data(contentsOf: file) == Data("new".utf8))
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == ["mpkg.packages.json"],
            "nothing left beside it")
    }
}

// Java's Character.toLowerCase(char) gives İ (U+0130) as i, the first of its full mapping "i̇"
@Test func aDottedCapitalIMatchesAndSortsAsAnI() {
    #expect(PackageRepository.found("istanbul", name: "İstanbul", title: "", description: "", author: ""))
    #expect(PackageRepository.order("İa", "ib"))
}
