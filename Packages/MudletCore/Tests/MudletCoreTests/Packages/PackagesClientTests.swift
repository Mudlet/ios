import Testing

@testable import MudletCore

// What the package manager keeps of the engine's packages, and what it asks of it, against an engine caught here
@MainActor @Suite struct PackagesClientTests {
    let mapper = PackageInfo(
        name: "generic_mapper", title: "Generic Mapper", author: "Mudlet", version: "1.2", description: "Maps as you walk")
    let engine: PackageEngine
    let packages: PackagesClient
    let finished: Finished

    final class Finished {
        var paths: [String] = []
    }

    init() {
        engine = PackageEngine(installed: [mapper])
        let finished = Finished()
        self.finished = finished
        packages = PackagesClient(engine: engine) { finished.paths.append($0) }
    }

    @Test func theListIsKeptAsTheEngineLastGaveIt() {
        #expect(packages.packages == nil)
        #expect(packages.ask())
        #expect(packages.packages == [mapper])
        engine.refusing["packages"] = "no profile running"
        #expect(!packages.ask())
        #expect(packages.packages == [mapper], "what was shown stays")
        #expect(packages.notices == [.refused(request: "packages", reason: "no profile running")])
    }

    @Test func aChangeAsksAgainOnlyOnceTheListHasBeenShown() {
        packages.onChanged()
        #expect(engine.calls.isEmpty, "nothing shown, nothing to ask")
        packages.ask()
        engine.installed = []
        packages.onChanged()
        #expect(engine.calls == ["packages", "packages"])
        #expect(packages.packages == [])
    }

    @Test func anInstallIsShownUntilItsAnswerAndItsFileIsLetGoThen() {
        #expect(packages.install("/cache/packages/generic_mapper.mpackage"))
        #expect(engine.calls == ["installPackage /cache/packages/generic_mapper.mpackage"])
        #expect(packages.installing == ["/cache/packages/generic_mapper.mpackage"])
        #expect(finished.paths.isEmpty)

        packages.onInstalled("/elsewhere/other.mpackage", result: .installed, error: "")
        #expect(packages.installing.count == 1, "a script's install")
        #expect(packages.notices.isEmpty)

        packages.onInstalled("/cache/packages/generic_mapper.mpackage", result: .failed, error: "not a package")
        #expect(packages.installing.isEmpty)
        #expect(finished.paths == ["/cache/packages/generic_mapper.mpackage"])
        #expect(packages.notices == [.installed(file: "generic_mapper.mpackage", result: .failed, error: "not a package")])
        packages.shown(packages.notices[0])
        #expect(packages.notices.isEmpty)
    }

    @Test func anInstallAnsweredWithinItsCallIsNotLeftWaiting() {
        engine.answer = { packages.onInstalled($0, result: .installed, error: "") }
        #expect(packages.install("/a.mpackage"))
        #expect(packages.installing.isEmpty)
        #expect(finished.paths == ["/a.mpackage"])
        #expect(packages.notices == [.installed(file: "a.mpackage", result: .installed, error: "")])
    }

    @Test func aRefusedInstallIsToldAndItsFileLetGoAtOnce() {
        packages.install("/a.mpackage")
        engine.refusing["installPackage"] = "no profile running"
        #expect(!packages.install("/b.mpackage"))
        #expect(packages.installing == ["/a.mpackage"])
        #expect(finished.paths == ["/b.mpackage"])
        #expect(packages.notices == [.refused(request: "installPackage", reason: "no profile running")])
        #expect(!packages.install("/c.mpackage"))
        #expect(packages.notices.count == 1, "told once")
    }

    @Test func aRemovalListsThePackagesWithoutIt() {
        packages.ask()
        #expect(packages.uninstall("generic_mapper"))
        #expect(engine.calls == ["packages", "uninstallPackage generic_mapper", "packages"])
        #expect(packages.packages == [])
    }

    @Test func aRefusedRemovalIsToldAndTheListStays() {
        packages.ask()
        engine.refusing["uninstallPackage"] = "generic_mapper is not installed"
        #expect(!packages.uninstall("generic_mapper"))
        #expect(packages.notices == [.refused(request: "uninstallPackage", reason: "generic_mapper is not installed")])
        #expect(packages.packages == [mapper])
    }

    @Test func aReplacementInstallsOnlyOnceThePackageItReplacesIsGone() {
        packages.ask()
        #expect(packages.replace("generic_mapper", path: "/cache/packages/1/generic_mapper.mpackage"))
        #expect(
            engine.calls == [
                "packages", "uninstallPackage generic_mapper", "packages",
                "installPackage /cache/packages/1/generic_mapper.mpackage",
            ])
        #expect(packages.packages == [])
        #expect(packages.installing == ["/cache/packages/1/generic_mapper.mpackage"])
        #expect(finished.paths.isEmpty)

        packages.onInstalled("/cache/packages/1/generic_mapper.mpackage", result: .installed, error: "")
        #expect(packages.installing.isEmpty)
        #expect(finished.paths == ["/cache/packages/1/generic_mapper.mpackage"])
    }

    @Test func aRefusedReplacementIsToldAndItsFileLetGo() {
        packages.ask()
        engine.refusing["uninstallPackage"] = "generic_mapper is not installed"
        #expect(!packages.replace("generic_mapper", path: "/new.mpackage"))
        #expect(!engine.calls.contains { $0.hasPrefix("installPackage") }, "not installed over what is still there")
        #expect(packages.installing.isEmpty)
        #expect(finished.paths == ["/new.mpackage"])
        #expect(packages.notices == [.refused(request: "uninstallPackage", reason: "generic_mapper is not installed")])
    }

    @Test func aUrlIsInstalledThroughMudletsOwnInstallPackage() {
        packages.installFrom("https://example.org/a]]b.mpackage")
        #expect(engine.luaRun == ["installPackage([=[https://example.org/a]]b.mpackage]=])"])
        #expect(packages.notices.isEmpty, "the console tells how it went")
    }

    @Test func aLongStringOutlastsEveryClosingBracketInIt() {
        #expect(PackagesClient.luaString("x") == "[[x]]")
        #expect(PackagesClient.luaString("a]]b]=]c") == "[==[a]]b]=]c]==]")
    }
}
