import Foundation
import Observation

/// Loading the map from a file the player picked, saving it to one, or sharing it, as the map's file menu does: the
/// engine reads and writes only a whole path in the app's own folders, so a picked file is staged in first
/// (MapFileStaging) and a saved map is written there, then moved out where the player chooses or offered to other apps.
/// One runs at a time, and the menu waits while it
/// does (busy). Its progress shows as IFrontend.mapFile says it, and how it ended stays until dismissed or the next
/// (the app dismisses all but a failure itself, a few seconds on), read out once as it comes. The engine loads or saves it on its own thread, so the call returns at once and the app goes
/// on; but the engine answers nothing else until it is over (engineBusy). The profile's session holds one, on the main
/// thread.
@MainActor
@Observable
public final class MapFileRun {
    public enum Job: Sendable, Hashable {
        case load
        case save(MapFileStaging.Format)
        /// Saved in Mudlet's own format and offered to other apps
        case share
    }

    /// Why one failed, for the bar to say
    public enum Reason: Error, Sendable, Hashable {
        /// Mudlet's words
        case engine(String)
        /// The picked file was larger than this many MiB
        case tooLarge(mebibytes: Int)
        /// The system's words, as a file could not be read, written or moved
        case io(String)
        /// The engine was done without saying how it ended
        case unanswered
    }

    public enum Outcome: Sendable, Hashable {
        case done, cancelled
        case failed(Reason)
    }

    /// How one ended: seq tells one from the next, even the same outcome again
    public struct Ended: Sendable, Hashable {
        public let seq: Int
        public let job: Job
        public let outcome: Outcome

        public init(seq: Int, job: Job, outcome: Outcome) {
            self.seq = seq
            self.job = job
            self.outcome = outcome
        }
    }

    @ObservationIgnored private let engine: any IEngine
    /// Runs what it is given once the app shows that the engine is to have the file: what that interrupts, a finger's
    /// touch or a field's typing, asks the engine for its end while it still answers
    @ObservationIgnored private let onceShown: @MainActor (@escaping @MainActor () -> Void) -> Void
    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var end: MapFile?

    /// What runs, from the player's choice until it ends; nil while none does
    public private(set) var job: Job?
    /// The engine's progress, as its last IFrontend.mapFile said; nil until it says
    public private(set) var progress: MapFile?
    /// The map saved into the app's caches, for the player to choose where it goes (moved, moveFailed, moveCancelled)
    public private(set) var saved: URL?
    /// The map saved into the app's caches to be offered to other apps, until that is over (shareOver)
    public private(set) var shared: URL?
    /// How the last ended, until dismissed or the next begins
    public private(set) var ended: Ended?
    /// The player asked to stop it, which the engine does at its next step
    public private(set) var cancelAsked = false
    /// Whether the engine has the file, or is about to, and has not answered, while which the app shows it over
    /// everything
    public private(set) var engineBusy = false

    public init(
        engine: any IEngine, onceShown: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { $0() }
    ) {
        self.engine = engine
        self.onceShown = onceShown
    }

    public var busy: Bool { job != nil }

    /// Whether the engine can still stop it: a JSON map's, once its progress has begun
    public var cancelable: Bool {
        progress?.state == .running && progress?.cancelable == true && !cancelAsked
    }

    /// How far it has got, 0 to 1; nil while that is not known, as for a binary map, which shows no progress
    public var fraction: Double? {
        guard let progress, progress.state == .running, progress.maximum > 0, progress.value <= progress.maximum else {
            return nil
        }
        return Double(progress.value) / Double(progress.maximum)
    }

    /// Begins a load: false, doing nothing, while one runs. The picked file is then staged in, off the main thread
    /// (stage), and given to staged.
    public func beginLoad() -> Bool {
        begin(.load)
    }

    /// The picked file staged in, or why it could not be: the engine loads it, and it is deleted once loaded
    public func staged(_ result: Result<URL, Reason>) {
        guard job == .load else { return }
        switch result {
        case .failure(let reason):
            finish(.failed(reason))
        case .success(let file):
            runEngine(file)
        }
    }

    /// Has the engine save the map as format into folder, the caches' map-files folder; once saved, saved says where,
    /// for the player to choose where it goes. Nothing while one runs.
    public func save(_ format: MapFileStaging.Format, folder: URL) {
        guard begin(.save(format)) else { return }
        write(format, folder: folder)
    }

    /// Has the engine save the map in its own format into folder, as save; once saved, shared says where, for the app
    /// to offer it. Nothing while one runs.
    public func share(folder: URL) {
        guard begin(.share) else { return }
        write(.dat, folder: folder)
    }

    private func write(_ format: MapFileStaging.Format, folder: URL) {
        let file = MapFileStaging.file(folder: folder, format: format)
        do {
            let files = FileManager.default
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            for old in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                try files.removeItem(at: old)
            }
        } catch {
            finish(.failed(.io(error.localizedDescription)))
            return
        }
        runEngine(file)
    }

    // Has the engine load or save file, then ends the run as it says: by its refusal, or by the end that came before
    // its answer
    private func runEngine(_ file: URL) {
        engineBusy = true
        onceShown { [self] in give(file) }
    }

    private func give(_ file: URL) {
        let answered: @MainActor (EngineRefusal?) -> Void = { [weak self] refusal in
            guard let self else { return }
            let ended = end.map(Self.outcome(of:)) ?? .failed(.unanswered)
            complete(file, refusal.map { .failed(.engine($0.reason)) } ?? ended)
        }
        do {
            if job == .load {
                try engine.loadMapFile(file.path, answered: answered)
            } else {
                try engine.saveMapFile(file.path, answered: answered)
            }
        } catch {
            complete(file, .failed(.engine(error.reason)))
        }
    }

    // A loaded file is deleted, a saved one waits for the player to choose where it goes, or to share it
    private func complete(_ file: URL, _ outcome: Outcome) {
        engineBusy = false
        let saves = job != .load && outcome == .done
        if saves, FileManager.default.fileExists(atPath: file.path) {
            if job == .share { shared = file } else { saved = file }
            return
        }
        try? FileManager.default.removeItem(at: file)
        if saves {
            finish(.failed(.unanswered))
        } else {
            finish(outcome)
        }
    }

    /// The saved map went where the player chose
    public func moved() {
        guard saved != nil else { return }
        saved = nil
        finish(.done)
    }

    /// The saved map could not go where the player chose, for the system's reason
    public func moveFailed(_ reason: String) {
        guard let file = saved else { return }
        try? FileManager.default.removeItem(at: file)
        saved = nil
        finish(.failed(.io(reason)))
    }

    /// The player chose nowhere for the saved map
    public func moveCancelled() {
        guard let file = saved else { return }
        try? FileManager.default.removeItem(at: file)
        saved = nil
        finish(.cancelled)
    }

    /// The offer to other apps is over, taken or not, which they say themselves: nothing more is said here. The file
    /// stays until the next, as an app that took it may still be reading it.
    public func shareOver() {
        guard shared != nil else { return }
        shared = nil
        clear()
    }

    /// Asks the engine to stop it at its next step, while it can
    public func cancel() {
        guard cancelable else { return }
        cancelAsked = true
        engine.cancelMapFile()
    }

    /// The player read how it ended; a later end stays
    public func dismiss(_ shown: Ended) {
        if ended?.seq == shown.seq { ended = nil }
    }

    /// A new IFrontend.mapFile; its end is acted on as the engine's answer follows it
    public func onMapFile(_ frame: MapFile) {
        guard let job, engineBusy, frame.operation == Self.operation(job) else { return }
        if frame.state == .running {
            progress = frame
        } else {
            end = frame
        }
    }

    /// Copies picked, a file the player picked, into folder under the app's own name (MapFileStaging), refusing one
    /// over max bytes; off the main thread, as a map can be large
    public nonisolated static func stage(_ picked: URL, folder: URL, max: Int = MapFileStaging.maxBytes) -> Result<URL, Reason> {
        guard let input = InputStream(url: picked) else { return .failure(.io(picked.lastPathComponent)) }
        do {
            return .success(try MapFileStaging.stageIn(input, name: picked.lastPathComponent, folder: folder, max: max))
        } catch {
            switch error {
            case .tooLarge(let max): return .failure(.tooLarge(mebibytes: max / (1024 * 1024)))
            case .io(let why): return .failure(.io(why))
            }
        }
    }

    private static func operation(_ job: Job) -> MapFile.Operation {
        if case .load = job { .load } else { .save }
    }

    private func begin(_ next: Job) -> Bool {
        guard job == nil else { return false }
        job = next
        progress = nil
        ended = nil
        end = nil
        cancelAsked = false
        return true
    }

    private static func outcome(of end: MapFile) -> Outcome {
        switch end.state {
        case .done: .done
        case .cancelled: .cancelled
        case .failed: .failed(.engine(end.error))
        case .running: .failed(.unanswered)
        }
    }

    private func finish(_ outcome: Outcome) {
        guard let job else { return }
        seq += 1
        ended = Ended(seq: seq, job: job, outcome: outcome)
        clear()
    }

    private func clear() {
        job = nil
        progress = nil
        end = nil
        cancelAsked = false
    }
}
