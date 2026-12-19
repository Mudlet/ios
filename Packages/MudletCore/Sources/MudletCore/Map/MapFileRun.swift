import Foundation
import Observation

/// Loading the map from a file the player picked, or saving it to one, as the map's file menu does: the engine reads
/// and writes only a whole path in the app's own folders, so a picked file is staged in first (MapFileStaging) and a
/// saved map is written there, then moved out where the player chooses. One runs at a time, and the menu waits while it
/// does (busy). Its progress shows as IFrontend.mapFile says it, and how it ended stays until dismissed or the next,
/// read out once as it comes. The fake engine says them from inside its call; the live one's reach the main thread
/// after its call returns, so one whose end has not come yet as the call returns waits for it (awaiting). The profile's session holds one, on the main thread.
@MainActor
@Observable
public final class MapFileRun {
    public enum Job: Sendable, Hashable {
        case load
        case save(MapFileStaging.Format)
    }

    /// Why one failed, for the bar to say
    public enum Reason: Error, Sendable, Hashable {
        /// Mudlet's words
        case engine(String)
        /// The picked file was larger than this many MiB
        case tooLarge(mebibytes: Int)
        /// The system's words, as a file could not be read, written or moved
        case io(String)
        /// The engine returned without saying how it ended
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
    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var end: MapFile?
    /// The call returned before its end came: what to do with the file once it does
    @ObservationIgnored private var awaiting: Awaiting?
    /// Whether this run's engine call has begun: a frame before it is an earlier run's, late
    @ObservationIgnored private var called = false

    private enum Awaiting {
        case load(URL)
        case save(URL)
    }

    /// What runs, from the player's choice until it ends; nil while none does
    public private(set) var job: Job?
    /// The engine's progress, as its last IFrontend.mapFile said; nil until it says
    public private(set) var progress: MapFile?
    /// The map saved into the app's caches, for the player to choose where it goes (moved, moveFailed, moveCancelled)
    public private(set) var saved: URL?
    /// How the last ended, until dismissed or the next begins
    public private(set) var ended: Ended?
    /// The player asked to stop it, which the engine reads at its next step
    public private(set) var cancelAsked = false

    public init(engine: any IEngine) {
        self.engine = engine
    }

    public var busy: Bool { job != nil }

    /// Whether its call returned and its end has yet to come, which an engine that stopped meanwhile never sends
    public var waiting: Bool { awaiting != nil }

    /// Gives up one whose end never came, as the player's next choice does, ending it unanswered
    public func giveUpWaiting() {
        guard let done = awaiting else { return }
        awaiting = nil
        complete(done, .failed(.unanswered))
    }

    /// Whether the engine can still stop it: a JSON map's, once its progress has begun, while its call runs; not once
    /// the call returned, as the live engine's progress comes then, with nothing left to stop
    public var cancelable: Bool {
        progress?.state == .running && progress?.cancelable == true && !cancelAsked && awaiting == nil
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
            let outcome = runEngine { () throws(EngineRefusal) in
                try engine.loadMapFile(file.path) { self.cancelAsked }
            }
            if let outcome { complete(.load(file), outcome) } else { awaiting = .load(file) }
        }
    }

    /// Has the engine save the map as format into folder, the caches' map-files folder; once saved, saved says where,
    /// for the player to choose where it goes. Nothing while one runs.
    public func save(_ format: MapFileStaging.Format, folder: URL) {
        guard begin(.save(format)) else { return }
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
        let outcome = runEngine { () throws(EngineRefusal) in
            try engine.saveMapFile(file.path) { self.cancelAsked }
        }
        if let outcome { complete(.save(file), outcome) } else { awaiting = .save(file) }
    }

    // The load's or save's end: a loaded file is deleted, a saved one waits for the player to choose where it goes
    private func complete(_ done: Awaiting, _ outcome: Outcome) {
        switch done {
        case .load(let file):
            try? FileManager.default.removeItem(at: file)
            finish(outcome)
        case .save(let file):
            if outcome == .done, FileManager.default.fileExists(atPath: file.path) {
                saved = file
            } else {
                try? FileManager.default.removeItem(at: file)
                finish(outcome == .done ? .failed(.unanswered) : outcome)
            }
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

    /// Asks the engine to stop it at its next step, while it can
    public func cancel() {
        if cancelable { cancelAsked = true }
    }

    /// The player read how it ended; a later end stays
    public func dismiss(_ shown: Ended) {
        if ended?.seq == shown.seq { ended = nil }
    }

    /// A new IFrontend.mapFile, from inside the engine's call or after it returned
    public func onMapFile(_ frame: MapFile) {
        guard let job, called, end == nil, saved == nil, frame.operation == Self.operation(job) else { return }
        if frame.state == .running {
            progress = frame
        } else if let done = awaiting {
            awaiting = nil
            complete(done, Self.outcome(of: frame))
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

    // How the engine's call went: its refusal, else the end it said from inside the call; nil while its end is to come
    private func runEngine(_ call: () throws(EngineRefusal) -> Void) -> Outcome? {
        called = true
        do {
            try call()
        } catch {
            return .failed(.engine(error.reason))
        }
        return end.map(Self.outcome(of:))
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
        self.job = nil
        progress = nil
        end = nil
        awaiting = nil
        called = false
        cancelAsked = false
    }
}
