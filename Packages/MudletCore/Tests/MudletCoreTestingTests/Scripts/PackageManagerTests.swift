import MudletCore
import MudletCoreTesting
import Testing

// What the package manager keeps of the engine's packages, and what it asks of it: Android's PackagesClientTest
@MainActor @Suite struct PackageManagerTests {
    let engine = FakeEngine()
    let frontend = RecordingFrontend()
    let packages: PackageManager
    let finished: Finished

    @MainActor final class Finished {
        var paths: [String] = []
    }

    private let mapper = PackageInfo(
        name: "generic_mapper", title: "Generic Mapper", author: "Mudlet", version: "1.2", description: "Maps as you walk")

    init() {
        engine.frontend = frontend
        let finished = Finished()
        self.finished = finished
        packages = PackageManager(engine: engine) { finished.paths.append($0) }
        engine.packageStore.files["generic_mapper.mpackage"] = mapper
    }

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

    @Test func theListIsTheEnginesOnceAskedFor() {
        engine.packageStore.put(mapper)
        #expect(packages.packages == nil)
        packages.ask()
        #expect(packages.packages == [mapper])
        engine.packageStore.refusal = EngineRefusal("no profile running")
        packages.ask()
        #expect(packages.packages == [mapper], "what was listed stays")
        #expect(packages.notices == [.refused(.list, EngineRefusal("no profile running"))])
    }

    @Test func aChangeAsksAgainOnlyOnceTheListHasBeenShown() {
        engine.packageStore.put(mapper)
        packages.packagesChanged()
        #expect(packages.packages == nil, "nothing shown, nothing to ask")
        packages.ask()
        engine.packageStore.put(PackageInfo(name: "other"))
        packages.packagesChanged()
        #expect(packages.packages?.map(\.name) == ["generic_mapper", "other"])
    }

    @Test func anInstallIsShownUntilItsAnswerAndItsFileIsLetGoThen() {
        packages.ask()
        #expect(packages.install("/cache/packages/1/generic_mapper.mpackage"))
        #expect(packages.installing == ["/cache/packages/1/generic_mapper.mpackage"])
        #expect(finished.paths.isEmpty)

        packages.packageInstalled("/elsewhere/other.mpackage", result: .installed, error: "")
        #expect(packages.installing.count == 1, "another's install")
        #expect(packages.notices.isEmpty)

        deliver()
        #expect(packages.installing.isEmpty)
        #expect(finished.paths == ["/cache/packages/1/generic_mapper.mpackage"])
        #expect(packages.notices == [.installed(name: "generic_mapper", result: .installed, error: "")])
        #expect(packages.packages == [mapper], "listed again on packagesChanged")
        packages.shown(packages.notices[0])
        #expect(packages.notices.isEmpty)
    }

    @Test func aFailedInstallIsToldWithTheEnginesReason() {
        packages.install("/cache/packages/1/notes.txt")
        deliver()
        #expect(packages.notices == [.installed(name: "notes.txt", result: .failed, error: "notes.txt is not a package")])
        #expect(finished.paths == ["/cache/packages/1/notes.txt"])
    }

    // As the engine words it (libmudlet, for a file that is no archive)
    @Test func theReasonNamesTheFileOnceAndNoFolderOfTheApps() {
        let path = "/var/mobile/Containers/Data/Library/Caches/packages/1/broken.mpackage"
        packages.install(path)
        packages.packageInstalled(
            path, result: .failed, error: "The package \"\(path)\" could not be installed: could not unzip package")
        packages.install(path)
        packages.packageInstalled(path, result: .installedWithErrors,
            error: "The package \"\(path)\" was installed, but not all of it works: line 3")
        #expect(
            packages.notices == [
                .installed(name: "broken.mpackage", result: .failed, error: "could not unzip package"),
                .installed(name: "broken.mpackage", result: .installedWithErrors, error: "line 3"),
            ])
    }

    @Test func aFileTriedAgainIsAnsweredAgain() {
        for folder in 1...2 {
            packages.install("/cache/packages/\(folder)/notes.txt")
            deliver()
        }
        #expect(packages.notices.count == 2)
        packages.shown(packages.notices[0])
        #expect(packages.notices.count == 1)
    }

    @Test func aFailureIsNotToldByAnothersName() {
        packages.install("/cache/packages/1/notes.txt")
        engine.packageStore.put(PackageInfo(name: "other"))
        deliver()
        #expect(packages.notices == [.installed(name: "notes.txt", result: .failed, error: "notes.txt is not a package")])
    }

    @Test func thePackageAlreadyThereIsToldByItsOwnName() throws {
        engine.packageStore.files["Mapper-1.3.mpackage"] = mapper
        engine.packageStore.put(mapper)
        packages.install("/cache/packages/1/Mapper-1.3.mpackage")
        deliver()
        guard case .installed("generic_mapper", .alreadyInstalled, _, _) = try #require(packages.notices.first) else {
            Issue.record("told as \(packages.notices)")
            return
        }
    }

    @Test func anInstallThatBringsOthersWithItIsToldByItsFile() {
        packages.install("/cache/packages/1/generic_mapper.mpackage")
        engine.packageStore.put(PackageInfo(name: "library"))
        deliver()
        #expect(packages.notices == [.installed(name: "generic_mapper.mpackage", result: .installed, error: "")])
    }

    @Test func aRefusedInstallIsToldAndItsFileLetGoAtOnce() {
        engine.packageStore.refusal = EngineRefusal("no profile running")
        #expect(!packages.install("/a.mpackage"))
        #expect(packages.installing.isEmpty)
        #expect(finished.paths == ["/a.mpackage"])
        #expect(packages.notices == [.refused(.install, EngineRefusal("no profile running"))])
        packages.install("/a.mpackage")
        #expect(packages.notices.count == 1, "told once")
    }

    @Test func aRemovalIsAnsweredByTheListWithoutIt() {
        engine.packageStore.put(mapper)
        packages.ask()
        #expect(packages.uninstall("generic_mapper"))
        #expect(packages.packages == [])
    }

    @Test func aRefusedRemovalIsTold() {
        #expect(!packages.uninstall("generic_mapper"))
        #expect(packages.notices == [.refused(.uninstall, EngineRefusal("generic_mapper is not installed"))])
    }

    @Test func aReplacementInstallsOnlyOnceThePackageItReplacesIsGone() {
        engine.packageStore.put(PackageInfo(name: "generic_mapper", author: "Mudlet", version: "1.0"))
        packages.ask()
        #expect(packages.replace("generic_mapper", with: "/cache/packages/1/generic_mapper.mpackage"))
        #expect(engine.packageStore.installed == [mapper], "not refused as already installed")
        #expect(packages.installing == ["/cache/packages/1/generic_mapper.mpackage"])
        deliver()
        #expect(packages.notices == [.installed(name: "generic_mapper", result: .installed, error: "")])
        #expect(packages.packages == [mapper])
    }

    @Test func aRefusedReplacementIsToldAndItsFileLetGo() {
        #expect(!packages.replace("generic_mapper", with: "/new/generic_mapper.mpackage"))
        #expect(engine.packageStore.installed.isEmpty, "not installed over what could not be removed")
        #expect(packages.installing.isEmpty)
        #expect(finished.paths == ["/new/generic_mapper.mpackage"])
        #expect(packages.notices == [.refused(.uninstall, EngineRefusal("generic_mapper is not installed"))])
    }

    @Test func aUrlIsInstalledThroughMudletsOwnInstallPackage() {
        packages.install(from: "https://example.org/a]]b.mpackage")
        #expect(engine.luaRun == ["installPackage([=[https://example.org/a]]b.mpackage]=])"])
        #expect(packages.notices.isEmpty, "the console tells how it went")
    }

    @Test func aWebAddressIsAnHttpOneTrimmedOfBlanksAndLineBreaks() {
        #expect(PackageManager.webAddress(" https://example.org/a.mpackage\n") == "https://example.org/a.mpackage")
        #expect(PackageManager.webAddress("\thttp://example.org/a.zip\r\n") == "http://example.org/a.zip")
        #expect(PackageManager.webAddress("") == nil)
        #expect(PackageManager.webAddress(" \n") == nil)
        #expect(PackageManager.webAddress("example.org/a.mpackage") == nil, "installPackage() would take it for a file")
        #expect(PackageManager.webAddress("ftp://example.org/a.mpackage") == nil)
        #expect(PackageManager.webAddress("HTTPS://example.org/a.mpackage") == nil, "Mudlet's Lua asks for it in lower case")
    }

    @Test func aLongStringOutlastsEveryClosingBracketInIt() {
        #expect(PackageManager.luaString("x") == "[[x]]")
        #expect(PackageManager.luaString("a]]b]=]c") == "[==[a]]b]=]c]==]")
        #expect(PackageManager.luaString("https://[::1]") == "[=[https://[::1]]=]", "Lua would close [[ at the first ]]")
        #expect(PackageManager.luaString("a]]b]=") == "[==[a]]b]=]==]", "a level up from ]] would close at its ]=]")
        #expect(PackageManager.luaString("a]]\u{301}") == "[=[a]]\u{301}]=]", "a mark after it changes no byte of ]]")
    }
}
