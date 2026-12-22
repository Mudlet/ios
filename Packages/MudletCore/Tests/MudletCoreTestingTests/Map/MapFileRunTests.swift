import Foundation
import MudletCore
import MudletCoreTesting
import Testing

/// A map file loaded or saved through the app's caches, against the fake engine's map
@MainActor
@Suite struct MapFileRunTests {
    let engine = FakeEngine(game: .demo)
    let session = FakeMapSession()
    let run: MapFileRun
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("map-file-run-\(UUID().uuidString)")
    var folder: URL { MapFileStaging.folder(caches: root) }

    init() {
        engine.map = session
        run = MapFileRun(engine: engine)
        session.fileHeard = { [run] in run.onMapFile($0) }
    }

    /// A file the player picked, outside the app's folder
    func picked(_ name: String, _ text: String) throws -> URL {
        let file = root.appendingPathComponent("picked").appendingPathComponent(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }

    func load(_ file: URL) {
        #expect(run.beginLoad())
        run.staged(MapFileRun.stage(file, folder: folder))
    }

    @Test func aPickedFileIsLoadedFromTheCachesAndThenDeleted() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        load(try picked("Achaea.dat", "binary map"))
        #expect(session.loadedFiles == [MapFileStaging.file(folder: folder, format: .dat).path])
        #expect(run.ended?.job == .load)
        #expect(run.ended?.outcome == .done)
        #expect(!run.busy)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func theAppGoesOnWhileTheEngineHasTheFile() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var asked: [String] = []
        session.holdsFiles = true
        engine.whenFree("early") { asked.append("early") }
        #expect(asked == ["early"], "at once, as the engine is free")
        load(try picked("map.json", "{\"areas\": []}"))
        #expect(run.engineBusy, "the call returned, and the engine is still at it")
        #expect(run.fraction == 0)
        #expect(run.ended == nil)
        #expect(!engine.isFree)
        for ask in ["size", "place", "size"] { engine.whenFree(ask) { [count = asked.count] in asked.append(ask + " \(count)") } }
        #expect(asked == ["early"])
        session.releaseFile()
        #expect(asked == ["early", "place 1", "size 1"], "in the order asked, the last of a key alone")
        #expect(run.ended?.outcome == .done)
        #expect(!run.busy)
        #expect(!run.engineBusy)
        #expect(engine.isFree)
    }

    @Test func theEngineIsFreeUntilTheAppShowsThatItIsToHaveTheFile() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var shown: (@MainActor () -> Void)?
        let run = MapFileRun(engine: engine) { shown = $0 }
        session.holdsFiles = true
        #expect(run.beginLoad())
        run.staged(MapFileRun.stage(try picked("Achaea.dat", "binary map"), folder: folder))
        #expect(run.engineBusy)
        #expect(engine.isFree)
        let give = try #require(shown)
        give()
        #expect(!engine.isFree)
        session.releaseFile()
        #expect(!run.engineBusy)
    }

    @Test func whatIsAskedAWhileAfterThePlayerDidWaitsForTheFile() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        // At once where the engine has no file
        await engine.untilFree()
        session.holdsFiles = true
        load(try picked("Achaea.dat", "binary map"))
        #expect(!engine.isFree)
        var waited = false
        let search = Task {
            await engine.untilFree()
            waited = true
        }
        await Task.yield()
        #expect(!waited)
        session.releaseFile()
        await search.value
        #expect(waited)
        #expect(engine.isFree)
    }

    @Test func oneIsStoppedWhileTheEngineHasIt() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        session.holdsFiles = true
        load(try picked("map.json", "{\"areas\": []}"))
        #expect(run.cancelable)
        run.cancel()
        #expect(!run.cancelable)
        session.releaseFile()
        #expect(run.ended?.outcome == .cancelled)
        #expect(session.loadedFiles.isEmpty)
    }

    @Test func aFrameBeforeTheEngineHasTheFileIsAnothersAndIgnored() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try picked("Achaea.dat", "binary map")
        #expect(run.beginLoad())
        run.onMapFile(MapFile(operation: .load, state: .failed, error: "old"))
        run.staged(MapFileRun.stage(file, folder: folder))
        #expect(run.ended?.outcome == .done)
    }

    @Test func oneTheEngineSaysNoEndOfEndsUnanswered() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        session.fileHeard = { _ in }
        load(try picked("Achaea.dat", "binary map"))
        #expect(run.ended?.outcome == .failed(.unanswered))
        #expect(!run.busy)
    }

    @Test func aSecondAsksNothingWhileOneRuns() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(run.beginLoad())
        #expect(!run.beginLoad())
        run.save(.dat, folder: folder)
        #expect(session.savedFiles.isEmpty)
        #expect(run.job == .load)
    }

    @Test func theEnginesFailureAndRefusalEndItWithTheirWords() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        load(try picked("empty.dat", ""))
        #expect(run.ended?.outcome == .failed(.engine("the file is empty")))
        #expect(run.beginLoad())
        run.staged(.success(folder.appendingPathComponent("gone.dat")))
        #expect(run.ended?.outcome == .failed(.engine("no file at \(folder.appendingPathComponent("gone.dat").path)")))
    }

    @Test func aFileTooLargeOrUnreadableEndsItWithoutTheEngine() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(run.beginLoad())
        run.staged(.failure(.tooLarge(mebibytes: 256)))
        #expect(run.ended?.outcome == .failed(.tooLarge(mebibytes: 256)))
        #expect(session.loadedFiles.isEmpty)
        #expect(MapFileRun.stage(root.appendingPathComponent("nowhere.dat"), folder: folder).isFailure)
        let huge = try picked("huge.dat", String(repeating: "x", count: 1024 * 1024 + 1))
        #expect(MapFileRun.stage(huge, folder: folder, max: 1024 * 1024) == .failure(.tooLarge(mebibytes: 1)))
    }

    @Test func aJSONMapsProgressShowsAndCanBeStopped() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var seen: [Double?] = []
        var stopped = false
        session.fileHeard = { [run] frame in
            run.onMapFile(frame)
            seen.append(run.fraction)
            if run.cancelable, run.progress?.value == 1, !stopped {
                stopped = true
                run.cancel()
                #expect(!run.cancelable)
            }
        }
        load(try picked("map", "{\"areas\": []}"))
        // Typed apart, as an array literal of optionals inside #expect takes Xcode's type checker too long
        let third = 1.0 / 3
        let expected: [Double?] = [0, third, third]
        #expect(seen == expected)
        #expect(run.ended?.outcome == .cancelled)
        #expect(session.loadedFiles.isEmpty)
        #expect(run.progress == nil)
        #expect(!run.cancelAsked)
    }

    @Test func aSavedMapWaitsInTheCachesForWhereThePlayerChooses() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        run.save(.json, folder: folder)
        let saved = try #require(run.saved)
        #expect(saved == MapFileStaging.file(folder: folder, format: .json))
        #expect(FileManager.default.fileExists(atPath: saved.path))
        #expect(run.busy)
        #expect(run.ended == nil)
        try FileManager.default.removeItem(at: saved)
        run.moved()
        #expect(run.ended?.job == .save(.json))
        #expect(run.ended?.outcome == .done)
        #expect(!run.busy)
    }

    @Test func aSaveWithNowhereChosenOrThatCannotGoThereIsDeleted() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        run.save(.dat, folder: folder)
        let first = try #require(run.saved)
        run.moveCancelled()
        #expect(run.ended?.outcome == .cancelled)
        #expect(!FileManager.default.fileExists(atPath: first.path))

        run.save(.dat, folder: folder)
        let second = try #require(run.saved)
        run.moveFailed("no space")
        #expect(run.ended?.outcome == .failed(.io("no space")))
        #expect(!FileManager.default.fileExists(atPath: second.path))
    }

    @Test func aSharedMapIsSavedInMudletsFormatAndOfferedAndItsEndSaysNothing() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        run.share(folder: folder)
        let shared = try #require(run.shared)
        #expect(shared == MapFileStaging.file(folder: folder, format: .dat))
        #expect(session.savedFiles == [shared.path])
        #expect(run.saved == nil, "no place to choose for it")
        #expect(run.busy)
        run.shareOver()
        #expect(run.shared == nil)
        #expect(!run.busy)
        #expect(run.ended == nil)
        #expect(FileManager.default.fileExists(atPath: shared.path), "the app it went to may still read it")

        run.save(.json, folder: folder)
        #expect(!FileManager.default.fileExists(atPath: shared.path), "gone with the next map file")
    }

    @Test func aMapThatCannotBeSavedIsNotShared() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        session.map = FakeMap()
        run.share(folder: folder)
        #expect(run.shared == nil)
        #expect(run.ended?.job == .share)
        #expect(run.ended?.outcome == .failed(.engine("the map has no rooms")))
        #expect(!run.busy)
    }

    @Test func aRefusedSaveLeavesNothingToMove() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        session.map = FakeMap()
        run.save(.dat, folder: folder)
        #expect(run.saved == nil)
        #expect(run.ended?.outcome == .failed(.engine("the map has no rooms")))
    }

    @Test func anEndingStaysUntilDismissedOrTheNextBegins() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(run.beginLoad())
        run.staged(.failure(.io("unreadable")))
        let first = try #require(run.ended)
        #expect(run.beginLoad())
        #expect(run.ended == nil)
        run.staged(.failure(.io("unreadable")))
        let second = try #require(run.ended)
        #expect(second.seq != first.seq)
        run.dismiss(first)
        #expect(run.ended == second)
        run.dismiss(second)
        #expect(run.ended == nil)
    }

    @Test func onlyThisOperationsFramesCountAndOnlyAStoppableOneIsStopped() {
        #expect(run.beginLoad())
        // Nothing to stop until the engine says it can be
        run.cancel()
        #expect(!run.cancelAsked)
        run.onMapFile(MapFile(operation: .save, state: .running, value: 1, maximum: 2, cancelable: true))
        #expect(run.progress == nil)
    }
}

extension Result {
    fileprivate var isFailure: Bool {
        if case .failure = self { true } else { false }
    }
}
